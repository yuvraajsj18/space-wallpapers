use crate::cache::WallpaperCache;
use crate::catalog::{CatalogWallpaper, WallpaperCatalog};
use crate::favorites::{self, FavoriteView, FavoriteWallpaper, FavoritesLibrary};
use crate::hubble::{HubbleClient, HubbleError, MAX_CATALOG_PAGES};
use crate::models::{
    AppSettings, AppStateSnapshot, ChangeFrequency, DisplayScope, HubbleImage, PersistedState,
};
use crate::taste::{
    self, TasteFeatures, TasteProfile, TasteSignalKind, MINIMUM_ONBOARDING_PICKS,
};
use crate::wallpaper::{NativeWallpaperApplier, WallpaperApplier, WallpaperError};
use serde::Serialize;
use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::PathBuf;
use std::sync::Arc;
use std::time::{SystemTime, UNIX_EPOCH};
use tokio::sync::Mutex;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TasteRecommendationsSnapshot {
    pub starter_deck: Vec<CatalogWallpaper>,
    pub picked_for_you: Vec<CatalogWallpaper>,
    pub because_you_liked_title: Option<String>,
    pub because_you_liked: Vec<CatalogWallpaper>,
    pub explore_new: Vec<CatalogWallpaper>,
    pub match_by_id: HashMap<String, u8>,
}

pub fn now_epoch_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

pub struct StoreInner {
    pub settings: AppSettings,
    pub current_image: Option<HubbleImage>,
    pub current_file_path: Option<PathBuf>,
    pub current_content_hash: Option<String>,
    pub preview_data_url: Option<String>,
    pub is_loading: bool,
    pub error_message: Option<String>,
    pub next_change_epoch_secs: Option<u64>,
    pub next_page_number: u32,
    pub pages_checked_without_unseen: u32,
    pub catalog_pool: Vec<HubbleImage>,
    pub recent_image_ids: Vec<String>,
    pub recent_content_hashes: Vec<String>,
    pub recent_primary_categories: Vec<String>,
    /// Saved wallpapers, newest first.
    pub favorites: Vec<FavoriteWallpaper>,
    pub last_download_path: Option<PathBuf>,
    pub taste_profile: TasteProfile,
    pub cached_catalog: Option<WallpaperCatalog>,
    pub current_applied_at_secs: Option<u64>,
    pub current_positive_recorded: bool,
}

pub struct WallpaperStore {
    inner: Mutex<StoreInner>,
    state_file: PathBuf,
    cache: WallpaperCache,
    favorites: FavoritesLibrary,
    downloads_dir: PathBuf,
    client: HubbleClient,
    applier: Arc<dyn WallpaperApplier>,
}

impl WallpaperStore {
    pub fn new() -> Self {
        let state_file = dirs::config_dir()
            .unwrap_or_else(std::env::temp_dir)
            .join("SpaceWallpapers")
            .join("state.json");
        let cache = WallpaperCache::new(WallpaperCache::default_directory());
        Self::with_options(
            state_file,
            cache,
            FavoritesLibrary::new(FavoritesLibrary::default_directory()),
            favorites::default_downloads_directory(),
            HubbleClient::new(),
            Arc::new(NativeWallpaperApplier),
        )
    }

    pub fn with_dependencies(
        state_file: PathBuf,
        cache: WallpaperCache,
        client: HubbleClient,
        applier: Arc<dyn WallpaperApplier>,
    ) -> Self {
        let base = state_file
            .parent()
            .map(|p| p.to_path_buf())
            .unwrap_or_else(std::env::temp_dir);
        Self::with_options(
            state_file,
            cache,
            FavoritesLibrary::new(base.join("Favorites")),
            base.join("Downloads"),
            client,
            applier,
        )
    }

    pub fn with_options(
        state_file: PathBuf,
        cache: WallpaperCache,
        favorites: FavoritesLibrary,
        downloads_dir: PathBuf,
        client: HubbleClient,
        applier: Arc<dyn WallpaperApplier>,
    ) -> Self {
        let persisted: PersistedState = fs::read_to_string(&state_file)
            .ok()
            .and_then(|s| serde_json::from_str(&s).ok())
            .unwrap_or_default();

        let (current_image, current_file_path, current_content_hash, preview_data_url) =
            match persisted.current_file_path {
                Some(path) if path.exists() => {
                    let preview = WallpaperCache::make_preview_data_url(&path);
                    (
                        persisted.current_image,
                        Some(path),
                        persisted.current_content_hash,
                        preview,
                    )
                }
                _ => (None, None, None, None),
            };

        let next_page = if (1..=MAX_CATALOG_PAGES).contains(&persisted.next_page_number) {
            persisted.next_page_number
        } else {
            1
        };

        let loaded_favorites = favorites.load();
        let mut taste_profile = persisted.taste_profile;
        if !taste_profile.has_completed_onboarding && loaded_favorites.len() >= MINIMUM_ONBOARDING_PICKS {
            taste_profile.has_completed_onboarding = true;
            for fav in loaded_favorites.iter().take(20) {
                taste_profile.record(
                    &fav.image.id,
                    TasteSignalKind::FavoriteAdded,
                    TasteFeatures::from_image(&fav.image, None),
                    fav.saved_at_epoch_secs,
                );
            }
        }

        let inner = StoreInner {
            settings: persisted.settings,
            current_image,
            current_file_path,
            current_content_hash,
            preview_data_url,
            is_loading: false,
            error_message: None,
            next_change_epoch_secs: persisted.next_change_epoch_secs,
            next_page_number: next_page,
            pages_checked_without_unseen: 0,
            catalog_pool: Vec::new(),
            recent_image_ids: persisted.recent_image_ids,
            recent_content_hashes: persisted.recent_content_hashes,
            recent_primary_categories: persisted.recent_primary_categories,
            favorites: loaded_favorites,
            last_download_path: None,
            taste_profile,
            cached_catalog: None,
            current_applied_at_secs: None,
            current_positive_recorded: false,
        };

        Self {
            inner: Mutex::new(inner),
            state_file,
            cache,
            favorites,
            downloads_dir,
            client,
            applier,
        }
    }

    pub async fn snapshot(&self) -> AppStateSnapshot {
        let guard = self.inner.lock().await;
        Self::snapshot_from(&guard)
    }

    pub async fn current_file_path(&self) -> Option<PathBuf> {
        self.inner.lock().await.current_file_path.clone()
    }

    pub async fn should_auto_fetch_now(&self) -> bool {
        let guard = self.inner.lock().await;
        if guard.is_loading || guard.settings.is_paused {
            return false;
        }
        let Some(_) = guard.settings.frequency.interval_secs() else {
            return false;
        };
        if guard.current_image.is_none() || guard.current_file_path.is_none() {
            return true;
        }
        match guard.next_change_epoch_secs {
            Some(ts) => ts <= now_epoch_secs(),
            None => false,
        }
    }

    pub async fn update_frequency(&self, freq: ChangeFrequency) -> AppStateSnapshot {
        let mut guard = self.inner.lock().await;
        guard.settings.frequency = freq;
        if freq != ChangeFrequency::Manual && guard.settings.is_paused {
            guard.settings.is_paused = false;
        }
        guard.next_change_epoch_secs = if guard.settings.is_paused {
            None
        } else {
            freq.interval_secs().map(|s| now_epoch_secs() + s)
        };
        self.persist_locked(&guard);
        Self::snapshot_from(&guard)
    }

    pub async fn update_display_scope(&self, scope: DisplayScope) -> AppStateSnapshot {
        let file_to_reapply = {
            let mut guard = self.inner.lock().await;
            guard.settings.display_scope = scope;
            self.persist_locked(&guard);
            guard.current_file_path.clone()
        };

        if let Some(path) = file_to_reapply {
            if path.exists() {
                if let Err(e) = self.applier.apply(&path, scope) {
                    let mut guard = self.inner.lock().await;
                    guard.error_message = Some(e.to_string());
                    return Self::snapshot_from(&guard);
                }
            }
        }

        let mut guard = self.inner.lock().await;
        guard.error_message = None;
        Self::snapshot_from(&guard)
    }

    pub async fn toggle_paused(&self) -> AppStateSnapshot {
        let mut guard = self.inner.lock().await;
        if guard.settings.frequency == ChangeFrequency::Manual {
            return Self::snapshot_from(&guard);
        }
        guard.settings.is_paused = !guard.settings.is_paused;
        guard.next_change_epoch_secs = if guard.settings.is_paused {
            None
        } else {
            guard
                .settings
                .frequency
                .interval_secs()
                .map(|s| now_epoch_secs() + s)
        };
        self.persist_locked(&guard);
        Self::snapshot_from(&guard)
    }

    pub async fn set_catalog(&self, catalog: WallpaperCatalog) -> AppStateSnapshot {
        let mut guard = self.inner.lock().await;
        if let Some(current) = guard.current_image.clone() {
            if let Some(hit) = catalog
                .wallpapers
                .iter()
                .find(|w| w.id.eq_ignore_ascii_case(&current.id))
            {
                let enriched = current.enriched_from(hit);
                if enriched != current {
                    guard.current_image = Some(enriched);
                    self.persist_locked(&guard);
                }
            }
        }
        guard.cached_catalog = Some(catalog);
        Self::snapshot_from(&guard)
    }

    pub async fn complete_taste_onboarding(
        &self,
        selected: Vec<CatalogWallpaper>,
    ) -> AppStateSnapshot {
        let first_pick = selected.first().cloned();
        {
            let mut guard = self.inner.lock().await;
            guard
                .taste_profile
                .complete_onboarding(&selected, now_epoch_secs());
            guard.catalog_pool.clear();
            self.persist_locked(&guard);
        }
        if let Some(first) = first_pick {
            let id = first.id.clone();
            let img = first.to_hubble_image();
            self.apply_wallpaper_by_id_internal(&id, Some(img), false).await
        } else {
            self.snapshot().await
        }
    }

    pub async fn skip_taste_onboarding(&self) -> AppStateSnapshot {
        let mut guard = self.inner.lock().await;
        guard.taste_profile.skip_onboarding();
        self.persist_locked(&guard);
        Self::snapshot_from(&guard)
    }

    pub async fn reopen_taste_onboarding(&self) -> AppStateSnapshot {
        let mut guard = self.inner.lock().await;
        guard.taste_profile.has_completed_onboarding = false;
        self.persist_locked(&guard);
        Self::snapshot_from(&guard)
    }

    pub async fn taste_recommendations(&self) -> TasteRecommendationsSnapshot {
        let guard = self.inner.lock().await;
        let now = now_epoch_secs();
        let starter_deck = taste::build_starter_deck(guard.cached_catalog.as_ref());
        let browse_pool: Vec<CatalogWallpaper> = match &guard.cached_catalog {
            Some(c) if !c.wallpapers.is_empty() => c.wallpapers.clone(),
            _ => starter_deck.clone(),
        };

        let mut excluded = HashSet::new();
        if let Some(curr) = &guard.current_image {
            excluded.insert(curr.id.clone());
        }

        let picked_for_you = guard
            .taste_profile
            .recommended_row(&browse_pool, &excluded, 12, now);

        let (because_you_liked_title, because_you_liked) =
            if let Some(top_cat) = guard.taste_profile.top_preferred_category(now) {
                let matching: Vec<CatalogWallpaper> = browse_pool
                    .iter()
                    .filter(|w| {
                        !excluded.contains(&w.id)
                            && w.categories.iter().any(|c| c.eq_ignore_ascii_case(&top_cat))
                    })
                    .take(12)
                    .cloned()
                    .collect();
                if matching.is_empty() {
                    (None, Vec::new())
                } else {
                    let display = matching[0]
                        .categories
                        .iter()
                        .find(|c| c.eq_ignore_ascii_case(&top_cat))
                        .cloned()
                        .unwrap_or(top_cat);
                    (Some(display), matching)
                }
            } else {
                (None, Vec::new())
            };

        let explore_new = guard
            .taste_profile
            .exploration_row(&browse_pool, &excluded, 12, now);

        let mut match_by_id = HashMap::new();
        for item in picked_for_you
            .iter()
            .chain(because_you_liked.iter())
            .chain(explore_new.iter())
        {
            if let Some(pct) = guard
                .taste_profile
                .match_percentage(&TasteFeatures::from_catalog(item), now)
            {
                match_by_id.insert(item.id.clone(), pct);
            }
        }

        TasteRecommendationsSnapshot {
            starter_deck,
            picked_for_you,
            because_you_liked_title,
            because_you_liked,
            explore_new,
            match_by_id,
        }
    }

    pub async fn apply_next_wallpaper(&self, is_automatic: bool) -> AppStateSnapshot {
        {
            let mut guard = self.inner.lock().await;
            if guard.is_loading {
                return Self::snapshot_from(&guard);
            }
            Self::record_dwell_or_skip_locked(&mut guard, is_automatic);
            guard.is_loading = true;
            guard.error_message = None;
        }

        let result = self.fetch_and_apply_inner().await;

        let mut guard = self.inner.lock().await;
        guard.is_loading = false;

        match result {
            Ok((image, saved_path, content_hash, preview)) => {
                let enriched = Self::enrich_image_locked(&guard, image);
                guard.current_image = Some(enriched.clone());
                guard.current_file_path = Some(saved_path.clone());
                guard.current_content_hash = Some(content_hash.clone());
                guard.preview_data_url = preview;
                guard.error_message = None;
                guard.current_applied_at_secs = Some(now_epoch_secs());
                guard.current_positive_recorded = false;
                Self::record_bounded(&mut guard.recent_image_ids, enriched.id.clone(), 200);
                Self::record_bounded(&mut guard.recent_content_hashes, content_hash, 200);
                Self::record_primary_category_locked(&mut guard, &enriched);

                guard.next_change_epoch_secs = if guard.settings.is_paused {
                    None
                } else {
                    guard
                        .settings
                        .frequency
                        .interval_secs()
                        .map(|s| now_epoch_secs() + s)
                };

                let mut protected = HashSet::new();
                protected.insert(saved_path);
                let cache = self.cache.clone();
                tokio::task::spawn_blocking(move || {
                    cache.prune_old(&protected, 8);
                });
                self.persist_locked(&guard);
            }
            Err(err_msg) => {
                guard.error_message = Some(err_msg);
                let overdue = guard
                    .next_change_epoch_secs
                    .map(|ts| ts <= now_epoch_secs())
                    .unwrap_or(false);
                if (is_automatic || overdue) && !guard.settings.is_paused {
                    if let Some(interval) = guard.settings.frequency.interval_secs() {
                        let retry = interval.min(5 * 60);
                        guard.next_change_epoch_secs = Some(now_epoch_secs() + retry);
                        self.persist_locked(&guard);
                    }
                }
            }
        }

        Self::snapshot_from(&guard)
    }

    // MARK: Favorites

    /// Saves the current wallpaper to Favorites, or removes it if it is already saved.
    pub async fn toggle_current_favorite(&self) -> AppStateSnapshot {
        let (image, path, hash) = {
            let mut guard = self.inner.lock().await;
            let Some(image) = guard.current_image.clone() else {
                return Self::snapshot_from(&guard);
            };
            if guard.favorites.iter().any(|f| f.image.id == image.id) {
                drop(guard);
                return self.remove_favorite(&image.id).await;
            }
            let Some(path) = guard.current_file_path.clone() else {
                guard.error_message = Some("There is no wallpaper to save yet.".to_string());
                return Self::snapshot_from(&guard);
            };
            (image, path, guard.current_content_hash.clone())
        };

        let lib = self.favorites.clone();
        let saved_at = now_epoch_secs();
        let image_for_copy = image.clone();
        let result = tokio::task::spawn_blocking(move || {
            lib.add_file(&path, &image_for_copy, hash, saved_at)
        })
        .await
        .map_err(|e| e.to_string())
        .and_then(|r| r);

        let mut guard = self.inner.lock().await;
        match result {
            Ok(favorite) => {
                let img_for_taste = favorite.image.clone();
                guard.favorites.retain(|f| f.image.id != favorite.image.id);
                guard.favorites.insert(0, favorite);
                guard.current_positive_recorded = true;
                Self::record_taste_locked(&mut guard, &img_for_taste, TasteSignalKind::FavoriteAdded);
                guard.catalog_pool.clear();
                self.persist_locked(&guard);
                guard.error_message = self.favorites.save(&guard.favorites).err();
            }
            Err(e) => guard.error_message = Some(format!("Could not save to Favorites: {e}")),
        }
        Self::snapshot_from(&guard)
    }

    pub async fn remove_favorite(&self, id: &str) -> AppStateSnapshot {
        let mut guard = self.inner.lock().await;
        if let Some(pos) = guard.favorites.iter().position(|f| f.image.id == id) {
            let removed = guard.favorites.remove(pos);
            self.favorites.remove_files(&removed);
            Self::record_taste_locked(&mut guard, &removed.image, TasteSignalKind::FavoriteRemoved);
            guard.catalog_pool.clear();
            self.persist_locked(&guard);
            guard.error_message = self.favorites.save(&guard.favorites).err();
        }
        Self::snapshot_from(&guard)
    }

    /// Favorites with thumbnails for the gallery, newest first.
    pub async fn list_favorites(&self) -> Vec<FavoriteView> {
        let entries = self.inner.lock().await.favorites.clone();
        let lib = self.favorites.clone();
        tokio::task::spawn_blocking(move || {
            entries
                .into_iter()
                .map(|f| FavoriteView {
                    id: f.image.id.clone(),
                    thumbnail_data_url: lib.thumbnail_data_url(&f),
                    saved_at_epoch_secs: f.saved_at_epoch_secs,
                    image: f.image,
                })
                .collect()
        })
        .await
        .unwrap_or_default()
    }

    /// Sets a saved wallpaper on the desktop. It stays until the next scheduled change.
    pub async fn apply_favorite(&self, id: &str) -> AppStateSnapshot {
        let (favorite, scope) = {
            let mut guard = self.inner.lock().await;
            if guard.is_loading {
                guard.error_message =
                    Some("Wait for the current wallpaper download to finish.".to_string());
                return Self::snapshot_from(&guard);
            }
            let Some(favorite) = guard.favorites.iter().find(|f| f.image.id == id).cloned() else {
                guard.error_message = Some("That wallpaper is no longer in Favorites.".to_string());
                return Self::snapshot_from(&guard);
            };
            guard.is_loading = true;
            guard.error_message = None;
            (favorite, guard.settings.display_scope)
        };

        let source = self.favorites.file_path(&favorite);
        let cache = self.cache.clone();
        let fav_id = favorite.image.id.clone();
        let staged = tokio::task::spawn_blocking(move || {
            let path = cache
                .import_validated_file(&source, &fav_id)
                .map_err(|e| e.to_string())?;
            let preview = WallpaperCache::make_preview_data_url(&path);
            Ok::<_, String>((path, preview))
        })
        .await
        .map_err(|e| e.to_string())
        .and_then(|r| r);

        let applied = match staged {
            Ok((path, preview)) => match self.applier.apply(&path, scope) {
                Ok(()) => Ok((path, preview)),
                Err(e) => {
                    let _ = fs::remove_file(&path);
                    Err(match e {
                        WallpaperError::ApplyFailed(msg) => msg,
                        other => other.to_string(),
                    })
                }
            },
            Err(e) => Err(e),
        };

        let mut guard = self.inner.lock().await;
        guard.is_loading = false;
        match applied {
            Ok((path, preview)) => {
                let enriched = Self::enrich_image_locked(&guard, favorite.image.clone());
                guard.current_image = Some(enriched.clone());
                guard.current_file_path = Some(path.clone());
                guard.current_content_hash = favorite.content_hash.clone();
                guard.preview_data_url = preview;
                guard.error_message = None;
                guard.current_applied_at_secs = Some(now_epoch_secs());
                guard.current_positive_recorded = true;
                Self::record_bounded(&mut guard.recent_image_ids, enriched.id.clone(), 200);
                Self::record_primary_category_locked(&mut guard, &enriched);
                Self::record_taste_locked(&mut guard, &enriched, TasteSignalKind::FavoriteApplied);
                if let Some(hash) = favorite.content_hash.clone() {
                    Self::record_bounded(&mut guard.recent_content_hashes, hash, 200);
                }
                guard.next_change_epoch_secs = if guard.settings.is_paused {
                    None
                } else {
                    guard
                        .settings
                        .frequency
                        .interval_secs()
                        .map(|s| now_epoch_secs() + s)
                };
                let mut protected = HashSet::new();
                protected.insert(path);
                let cache = self.cache.clone();
                tokio::task::spawn_blocking(move || cache.prune_old(&protected, 8));
                self.persist_locked(&guard);
            }
            Err(e) => guard.error_message = Some(e),
        }
        Self::snapshot_from(&guard)
    }

    // MARK: Download

    /// Copies the current wallpaper at full resolution into the Downloads folder.
    pub async fn download_current(&self) -> Result<PathBuf, String> {
        let (image, path) = {
            let guard = self.inner.lock().await;
            match (guard.current_image.clone(), guard.current_file_path.clone()) {
                (Some(i), Some(p)) => (i, p),
                _ => return Err("There is no wallpaper to download yet.".to_string()),
            }
        };
        self.export(path, image).await
    }

    /// Copies a saved wallpaper at full resolution into the Downloads folder.
    pub async fn download_favorite(&self, id: &str) -> Result<PathBuf, String> {
        let favorite = {
            let guard = self.inner.lock().await;
            guard.favorites.iter().find(|f| f.image.id == id).cloned()
        }
        .ok_or_else(|| "That wallpaper is no longer in Favorites.".to_string())?;
        self.export(self.favorites.file_path(&favorite), favorite.image)
            .await
    }

    async fn export(&self, source: PathBuf, image: HubbleImage) -> Result<PathBuf, String> {
        let dir = self.downloads_dir.clone();
        let img_clone = image.clone();
        let saved = tokio::task::spawn_blocking(move || favorites::export_copy(&source, &img_clone, &dir))
            .await
            .map_err(|e| e.to_string())??;
        let mut guard = self.inner.lock().await;
        guard.last_download_path = Some(saved.clone());
        if guard.current_image.as_ref().map(|c| c.id.as_str()) == Some(image.id.as_str()) {
            guard.current_positive_recorded = true;
        }
        Self::record_taste_locked(&mut guard, &image, TasteSignalKind::Download);
        self.persist_locked(&guard);
        Ok(saved)
    }

    pub async fn last_download_path(&self) -> Option<PathBuf> {
        self.inner.lock().await.last_download_path.clone()
    }

    /// Resolves and applies a specific Hubble wallpaper by ID (from Search or `spacewall://w/<id>` deep link).
    pub async fn apply_wallpaper_by_id(
        &self,
        id: &str,
        candidate_hint: Option<HubbleImage>,
    ) -> AppStateSnapshot {
        self.apply_wallpaper_by_id_internal(id, candidate_hint, true).await
    }

    async fn apply_wallpaper_by_id_internal(
        &self,
        id: &str,
        candidate_hint: Option<HubbleImage>,
        record_explicit: bool,
    ) -> AppStateSnapshot {
        let trimmed = id.trim();
        let (is_fav_id, scope) = {
            let mut guard = self.inner.lock().await;
            if let Some(fav) = guard
                .favorites
                .iter()
                .find(|f| f.image.id.eq_ignore_ascii_case(trimmed))
            {
                let fav_id = fav.image.id.clone();
                drop(guard);
                return self.apply_favorite(&fav_id).await;
            }
            if guard.is_loading {
                guard.error_message =
                    Some("Wait for the current wallpaper download to finish.".to_string());
                return Self::snapshot_from(&guard);
            }
            guard.is_loading = true;
            guard.error_message = None;
            (None::<String>, guard.settings.display_scope)
        };
        let _ = is_fav_id;

        let resolved: Result<(HubbleImage, PathBuf, String, Option<String>), String> = async {
            let candidate = match candidate_hint {
                Some(img) => img,
                None => self
                    .client
                    .fetch_by_id(trimmed)
                    .await
                    .map_err(|e| e.to_string())?,
            };

            let saved = self.download_and_validate(&candidate).await?;
            if let Err(e) = self.applier.apply(&saved.file_path, scope) {
                let _ = fs::remove_file(&saved.file_path);
                return Err(match e {
                    WallpaperError::ApplyFailed(msg) => msg,
                    other => other.to_string(),
                });
            }

            let preview = WallpaperCache::make_preview_data_url(&saved.file_path);
            let final_image = HubbleImage {
                width: Some(saved.width),
                height: Some(saved.height),
                ..candidate
            };
            Ok((final_image, saved.file_path, saved.content_hash, preview))
        }
        .await;

        let mut guard = self.inner.lock().await;
        guard.is_loading = false;
        match resolved {
            Ok((image, saved_path, content_hash, preview)) => {
                let enriched = Self::enrich_image_locked(&guard, image);
                guard.current_image = Some(enriched.clone());
                guard.current_file_path = Some(saved_path.clone());
                guard.current_content_hash = Some(content_hash.clone());
                guard.preview_data_url = preview;
                guard.error_message = None;
                guard.current_applied_at_secs = Some(now_epoch_secs());
                guard.current_positive_recorded = true;
                Self::record_bounded(&mut guard.recent_image_ids, enriched.id.clone(), 200);
                Self::record_bounded(&mut guard.recent_content_hashes, content_hash, 200);
                Self::record_primary_category_locked(&mut guard, &enriched);
                if record_explicit {
                    Self::record_taste_locked(&mut guard, &enriched, TasteSignalKind::ExplicitPick);
                    guard.catalog_pool.clear();
                }

                guard.next_change_epoch_secs = if guard.settings.is_paused {
                    None
                } else {
                    guard
                        .settings
                        .frequency
                        .interval_secs()
                        .map(|s| now_epoch_secs() + s)
                };

                let mut protected = HashSet::new();
                protected.insert(saved_path);
                let cache = self.cache.clone();
                tokio::task::spawn_blocking(move || {
                    cache.prune_old(&protected, 8);
                });
                self.persist_locked(&guard);
            }
            Err(err_msg) => {
                guard.error_message = Some(err_msg);
            }
        }
        Self::snapshot_from(&guard)
    }

    async fn fetch_and_apply_inner(
        &self,
    ) -> Result<(HubbleImage, PathBuf, String, Option<String>), String> {
        let max_attempts = 6;
        let mut last_error = "No high-resolution Hubble wallpapers available.".to_string();
        let mut catalog_failures = 0usize;

        for _ in 0..max_attempts {
            let prefer_catalog = catalog_failures < 2;
            let (raw_candidate, from_catalog) = match self.draw_next_candidate(prefer_catalog).await {
                Ok(Some(c)) => c,
                Ok(None) => return Err(HubbleError::EmptyCatalog.to_string()),
                Err(e) => return Err(e.to_string()),
            };

            let enriched = if from_catalog {
                raw_candidate.clone()
            } else {
                match self.client.verify_and_enrich(&raw_candidate).await {
                    Ok(c) => c,
                    Err(e) => {
                        last_error = e.to_string();
                        self.mark_id_seen(&raw_candidate.id).await;
                        continue;
                    }
                }
            };

            let saved = match self.download_and_validate(&enriched).await {
                Ok(s) => s,
                Err(e) => {
                    if from_catalog {
                        catalog_failures += 1;
                    }
                    last_error = e;
                    self.mark_id_seen(&enriched.id).await;
                    continue;
                }
            };

            let is_dup_hash = {
                let guard = self.inner.lock().await;
                guard.recent_content_hashes.contains(&saved.content_hash)
            };
            if is_dup_hash {
                let _ = fs::remove_file(&saved.file_path);
                self.mark_id_seen(&enriched.id).await;
                continue;
            }

            let scope = self.inner.lock().await.settings.display_scope;
            if let Err(e) = self.applier.apply(&saved.file_path, scope) {
                let _ = fs::remove_file(&saved.file_path);
                return Err(match e {
                    WallpaperError::ApplyFailed(msg) => msg,
                    other => other.to_string(),
                });
            }

            let final_image = HubbleImage {
                width: Some(saved.width),
                height: Some(saved.height),
                ..enriched
            };

            return Ok((
                final_image,
                saved.file_path,
                saved.content_hash,
                saved.preview_data_url,
            ));
        }

        Err(last_error)
    }

    async fn download_and_validate(
        &self,
        candidate: &HubbleImage,
    ) -> Result<crate::cache::SavedWallpaper, String> {
        match self.fetch_validate_url(&candidate.image_url, &candidate.id).await {
            Ok(saved) => Ok(saved),
            Err(primary_err) => {
                if let Some(fallback) = &candidate.fallback_image_url {
                    if fallback != &candidate.image_url {
                        return self.fetch_validate_url(fallback, &candidate.id).await;
                    }
                }
                Err(primary_err)
            }
        }
    }

    async fn fetch_validate_url(
        &self,
        url: &str,
        id: &str,
    ) -> Result<crate::cache::SavedWallpaper, String> {
        let temp_path = self
            .client
            .download_to_temp(url)
            .await
            .map_err(|e| e.to_string())?;
        let cache = self.cache.clone();
        let id = id.to_string();
        let result = tokio::task::spawn_blocking(move || {
            let res = cache.save_validated_image(&temp_path, &id);
            let _ = fs::remove_file(&temp_path);
            res
        })
        .await
        .map_err(|e| e.to_string())?;

        result.map_err(|e| e.to_string())
    }

    async fn draw_next_candidate(
        &self,
        prefer_local_catalog: bool,
    ) -> Result<Option<(HubbleImage, bool)>, HubbleError> {
        if prefer_local_catalog {
            let target_aspect = self.applier.primary_display_aspect();
            let mut guard = self.inner.lock().await;
            if guard.taste_profile.has_signals() {
                if let Some(catalog) = guard.cached_catalog.clone() {
                    if !catalog.wallpapers.is_empty() {
                        let current_id = guard.current_image.as_ref().map(|i| i.id.clone());
                        let recent_set: HashSet<String> =
                            guard.recent_image_ids.iter().cloned().collect();
                        let mut unseen: Vec<CatalogWallpaper> = catalog
                            .wallpapers
                            .iter()
                            .filter(|w| {
                                !recent_set.contains(&w.id)
                                    && current_id.as_deref() != Some(w.id.as_str())
                            })
                            .cloned()
                            .collect();
                        if unseen.is_empty() && !guard.recent_image_ids.is_empty() {
                            guard.recent_image_ids.clear();
                            if let Some(cid) = current_id.clone() {
                                guard.recent_image_ids.push(cid);
                            }
                            let active_hash = guard.current_content_hash.clone();
                            guard.recent_content_hashes.clear();
                            if let Some(h) = active_hash {
                                guard.recent_content_hashes.push(h);
                            }
                            unseen = catalog
                                .wallpapers
                                .iter()
                                .filter(|w| current_id.as_deref() != Some(w.id.as_str()))
                                .cloned()
                                .collect();
                        }
                        let recent_cats = guard.recent_primary_categories.clone();
                        let now = now_epoch_secs();
                        let seed = now ^ guard.taste_profile.rotation_counter.wrapping_mul(2654435761);
                        if let Some(selection) = guard.taste_profile.select_next_candidate(
                            &unseen,
                            target_aspect,
                            &recent_cats,
                            Some(seed),
                            now,
                        ) {
                            self.persist_locked(&guard);
                            return Ok(Some((selection.wallpaper.to_hubble_image(), true)));
                        }
                    }
                }
            }
        }

        {
            let mut guard = self.inner.lock().await;
            if !guard.catalog_pool.is_empty() {
                return Ok(Some((guard.catalog_pool.remove(0), false)));
            }
        }

        self.refill_catalog_pool().await?;

        let should_reset = {
            let guard = self.inner.lock().await;
            guard.catalog_pool.is_empty()
                && !guard.recent_image_ids.is_empty()
                && guard.pages_checked_without_unseen >= MAX_CATALOG_PAGES
        };

        if should_reset {
            {
                let mut guard = self.inner.lock().await;
                guard.recent_image_ids.clear();
                if let Some(id) = guard.current_image.as_ref().map(|i| i.id.clone()) {
                    guard.recent_image_ids.push(id);
                }
                let active_hash = guard.current_content_hash.clone();
                guard.recent_content_hashes.clear();
                if let Some(h) = active_hash {
                    guard.recent_content_hashes.push(h);
                }
                guard.pages_checked_without_unseen = 0;
            }
            self.refill_catalog_pool().await?;
        }

        let mut guard = self.inner.lock().await;
        if guard.catalog_pool.is_empty() {
            Ok(None)
        } else {
            Ok(Some((guard.catalog_pool.remove(0), false)))
        }
    }

    async fn refill_catalog_pool(&self) -> Result<(), HubbleError> {
        let target_aspect = self.applier.primary_display_aspect();
        let mut last_err: Option<HubbleError> = None;

        for _ in 0..MAX_CATALOG_PAGES {
            let page = {
                let mut guard = self.inner.lock().await;
                let p = guard.next_page_number;
                guard.next_page_number = (guard.next_page_number % MAX_CATALOG_PAGES) + 1;
                self.persist_locked(&guard);
                p
            };

            match self.client.fetch_catalog_page(page, target_aspect).await {
                Ok(fetched) => {
                    let mut guard = self.inner.lock().await;
                    let current_id = guard.current_image.as_ref().map(|i| i.id.as_str());
                    let unseen: Vec<HubbleImage> = fetched
                        .into_iter()
                        .filter(|i| {
                            !guard.recent_image_ids.contains(&i.id)
                                && Some(i.id.as_str()) != current_id
                        })
                        .collect();
                    if !unseen.is_empty() {
                        guard.pages_checked_without_unseen = 0;
                        if guard.taste_profile.has_signals() {
                            let by_id: HashMap<String, CatalogWallpaper> = guard
                                .cached_catalog
                                .as_ref()
                                .map(|c| {
                                    c.wallpapers
                                        .iter()
                                        .map(|w| (w.id.to_ascii_lowercase(), w.clone()))
                                        .collect()
                                })
                                .unwrap_or_default();
                            let ranked = guard.taste_profile.rank_archive_candidates(
                                unseen,
                                target_aspect,
                                &by_id,
                                now_epoch_secs(),
                            );
                            guard.catalog_pool.extend(ranked);
                        } else {
                            guard.catalog_pool.extend(unseen);
                        }
                        return Ok(());
                    }
                    guard.pages_checked_without_unseen += 1;
                    if guard.pages_checked_without_unseen >= MAX_CATALOG_PAGES {
                        return Ok(());
                    }
                }
                Err(e) => {
                    last_err = Some(e);
                    let mut guard = self.inner.lock().await;
                    guard.pages_checked_without_unseen += 1;
                    if guard.pages_checked_without_unseen >= 3 {
                        break;
                    }
                }
            }
        }

        if let Some(e) = last_err {
            Err(e)
        } else {
            Ok(())
        }
    }

    async fn mark_id_seen(&self, id: &str) {
        let mut guard = self.inner.lock().await;
        Self::record_bounded(&mut guard.recent_image_ids, id.to_string(), 200);
        self.persist_locked(&guard);
    }

    fn record_bounded(vec: &mut Vec<String>, item: String, max_len: usize) {
        vec.retain(|x| x != &item);
        vec.push(item);
        if vec.len() > max_len {
            let excess = vec.len() - max_len;
            vec.drain(0..excess);
        }
    }

    fn find_catalog_item<'a>(inner: &'a StoreInner, id: &str) -> Option<&'a CatalogWallpaper> {
        inner.cached_catalog.as_ref().and_then(|c| {
            c.wallpapers
                .iter()
                .find(|w| w.id.eq_ignore_ascii_case(id))
        })
    }

    fn enrich_image_locked(inner: &StoreInner, image: HubbleImage) -> HubbleImage {
        if let Some(cat) = Self::find_catalog_item(inner, &image.id) {
            return image.enriched_from(cat);
        }
        if let Some(starter) = taste::iconic_starter_deck()
            .into_iter()
            .find(|w| w.id.eq_ignore_ascii_case(&image.id))
        {
            return image.enriched_from(&starter);
        }
        image
    }

    fn record_taste_locked(inner: &mut StoreInner, image: &HubbleImage, kind: TasteSignalKind) {
        let cat = Self::find_catalog_item(inner, &image.id).cloned();
        let features = TasteFeatures::from_image(image, cat.as_ref());
        inner
            .taste_profile
            .record(&image.id, kind, features, now_epoch_secs());
    }

    fn record_dwell_or_skip_locked(inner: &mut StoreInner, is_automatic: bool) {
        let (Some(curr), Some(applied_at)) =
            (inner.current_image.clone(), inner.current_applied_at_secs)
        else {
            return;
        };
        let dwell = now_epoch_secs().saturating_sub(applied_at);
        if !is_automatic && dwell <= 60 && !inner.current_positive_recorded {
            Self::record_taste_locked(inner, &curr, TasteSignalKind::QuickSkip);
        } else if (is_automatic && dwell >= 300) || (!is_automatic && dwell >= 600) {
            Self::record_taste_locked(inner, &curr, TasteSignalKind::Kept);
        }
    }

    fn record_primary_category_locked(inner: &mut StoreInner, image: &HubbleImage) {
        if let Some(primary) = image.categories.first().cloned() {
            inner.recent_primary_categories.push(primary);
            if inner.recent_primary_categories.len() > 12 {
                let excess = inner.recent_primary_categories.len() - 12;
                inner.recent_primary_categories.drain(0..excess);
            }
        }
    }

    fn snapshot_from(inner: &StoreInner) -> AppStateSnapshot {
        let now = now_epoch_secs();
        let current_match_percent = inner.current_image.as_ref().and_then(|img| {
            let cat = Self::find_catalog_item(inner, &img.id);
            inner
                .taste_profile
                .match_percentage(&TasteFeatures::from_image(img, cat), now)
        });
        AppStateSnapshot {
            settings: inner.settings.clone(),
            current_image: inner.current_image.clone(),
            current_local_file: inner
                .current_file_path
                .as_ref()
                .map(|p| p.display().to_string()),
            preview_data_url: inner.preview_data_url.clone(),
            is_loading: inner.is_loading,
            error_message: inner.error_message.clone(),
            next_change_epoch_secs: inner.next_change_epoch_secs,
            favorite_ids: inner.favorites.iter().map(|f| f.image.id.clone()).collect(),
            is_current_favorite: inner
                .current_image
                .as_ref()
                .is_some_and(|c| inner.favorites.iter().any(|f| f.image.id == c.id)),
            needs_taste_onboarding: !inner.taste_profile.has_completed_onboarding,
            has_taste_signals: inner.taste_profile.has_signals(),
            current_match_percent,
            top_preferred_category: inner.taste_profile.top_preferred_category(now),
        }
    }

    fn persist_locked(&self, inner: &StoreInner) {
        let persisted = PersistedState {
            settings: inner.settings.clone(),
            current_image: inner.current_image.clone(),
            current_file_path: inner.current_file_path.clone(),
            current_content_hash: inner.current_content_hash.clone(),
            next_change_epoch_secs: inner.next_change_epoch_secs,
            next_page_number: inner.next_page_number,
            recent_image_ids: inner.recent_image_ids.clone(),
            recent_content_hashes: inner.recent_content_hashes.clone(),
            taste_profile: inner.taste_profile.clone(),
            recent_primary_categories: inner.recent_primary_categories.clone(),
        };
        if let Some(parent) = self.state_file.parent() {
            let _ = fs::create_dir_all(parent);
        }
        if let Ok(json) = serde_json::to_string_pretty(&persisted) {
            let _ = fs::write(&self.state_file, json);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    struct NoopApplier;
    impl WallpaperApplier for NoopApplier {
        fn apply(&self, _file_path: &std::path::Path, _scope: DisplayScope) -> Result<(), WallpaperError> {
            Ok(())
        }
    }

    #[tokio::test]
    async fn favorites_save_apply_download_and_remove() {
        use image::{ImageBuffer, Rgb};
        let dir = tempfile::tempdir().unwrap();
        let src = dir.path().join("src.jpg");
        ImageBuffer::from_fn(1920, 1080, |x, y| Rgb([(x % 256) as u8, (y % 256) as u8, 40]))
            .save_with_format(&src, image::ImageFormat::Jpeg)
            .unwrap();

        let cache = WallpaperCache::new(dir.path().join("cache"));
        let lib = FavoritesLibrary::new(dir.path().join("favorites"));
        let downloads = dir.path().join("downloads");
        let state_file = dir.path().join("state.json");
        let make_store = || {
            WallpaperStore::with_options(
                state_file.clone(),
                cache.clone(),
                lib.clone(),
                downloads.clone(),
                HubbleClient::new(),
                Arc::new(NoopApplier),
            )
        };
        let store = make_store();

        let saved = cache.save_validated_image(&src, "heic1501a").unwrap();
        let image = HubbleImage {
            id: "heic1501a".into(),
            title: "Pillars of Creation".into(),
            credit: "ESA/Hubble & NASA".into(),
            date_captured: Some("2014".into()),
            image_url: "https://cdn.esahubble.org/archives/images/large/heic1501a.jpg".into(),
            fallback_image_url: None,
            details_url: "https://esahubble.org/images/heic1501a/".into(),
            width: Some(1920),
            height: Some(1080),
            summary: None,
            objects: Vec::new(),
            object_type: None,
            constellation: None,
            categories: Vec::new(),
        };
        {
            let mut g = store.inner.lock().await;
            g.current_image = Some(image.clone());
            g.current_file_path = Some(saved.file_path.clone());
            g.current_content_hash = Some(saved.content_hash.clone());
        }

        let snap = store.toggle_current_favorite().await;
        assert!(snap.is_current_favorite);
        assert_eq!(snap.favorite_ids, vec!["heic1501a".to_string()]);
        let views = store.list_favorites().await;
        assert_eq!(views.len(), 1);
        assert!(views[0].thumbnail_data_url.is_some());

        let downloaded = store.download_current().await.unwrap();
        assert_eq!(downloaded.parent().unwrap(), downloads.as_path());
        assert_eq!(
            downloaded.file_name().unwrap().to_string_lossy(),
            "Pillars of Creation (heic1501a).jpg"
        );
        let second = store.download_favorite("heic1501a").await.unwrap();
        assert!(second.to_string_lossy().ends_with(" 2.jpg"));

        // Simulate moving on to another wallpaper, then bring the favorite back.
        {
            let mut g = store.inner.lock().await;
            g.current_image = None;
            g.current_file_path = None;
        }
        store.update_frequency(ChangeFrequency::Hourly).await;
        let snap = store.apply_favorite("heic1501a").await;
        assert!(snap.error_message.is_none(), "{:?}", snap.error_message);
        assert!(snap.is_current_favorite);
        assert!(snap.preview_data_url.is_some());
        assert!(snap.next_change_epoch_secs.is_some());
        let applied = store.current_file_path().await.unwrap();
        assert_eq!(applied.parent().unwrap(), cache.directory.as_path());

        // Favorites survive a relaunch.
        let relaunched = make_store();
        assert_eq!(relaunched.snapshot().await.favorite_ids, vec!["heic1501a".to_string()]);
        assert!(relaunched.snapshot().await.is_current_favorite);

        // Removing deletes the favorite but leaves the applied cache copy alone.
        let snap = store.toggle_current_favorite().await;
        assert!(snap.favorite_ids.is_empty());
        assert!(applied.exists());
        assert!(lib.load().is_empty());
        assert!(store.apply_favorite("heic1501a").await.error_message.is_some());
    }

    #[tokio::test]
    async fn frequency_pause_and_manual_persistence() {
        let dir = tempfile::tempdir().unwrap();
        let state_file = dir.path().join("state.json");
        let cache = WallpaperCache::new(dir.path().join("cache"));
        let store = WallpaperStore::with_dependencies(
            state_file.clone(),
            cache.clone(),
            HubbleClient::new(),
            Arc::new(NoopApplier),
        );

        let snap = store.update_frequency(ChangeFrequency::Every15Minutes).await;
        assert_eq!(snap.settings.frequency, ChangeFrequency::Every15Minutes);
        assert!(snap.next_change_epoch_secs.is_some());

        let snap = store.toggle_paused().await;
        assert!(snap.settings.is_paused);
        assert!(snap.next_change_epoch_secs.is_none());
        assert!(!store.should_auto_fetch_now().await);

        let snap = store.update_frequency(ChangeFrequency::Manual).await;
        assert_eq!(snap.settings.frequency, ChangeFrequency::Manual);
        assert!(!store.should_auto_fetch_now().await);

        // Reloading from disk preserves settings
        let reloaded = WallpaperStore::with_dependencies(
            state_file,
            cache,
            HubbleClient::new(),
            Arc::new(NoopApplier),
        );
        assert_eq!(reloaded.snapshot().await.settings.frequency, ChangeFrequency::Manual);
    }
}
