use crate::cache::WallpaperCache;
use crate::hubble::{HubbleClient, HubbleError, MAX_CATALOG_PAGES};
use crate::models::{
    AppSettings, AppStateSnapshot, ChangeFrequency, DisplayScope, HubbleImage, PersistedState,
};
use crate::wallpaper::{NativeWallpaperApplier, WallpaperApplier, WallpaperError};
use std::collections::HashSet;
use std::fs;
use std::path::PathBuf;
use std::sync::Arc;
use std::time::{SystemTime, UNIX_EPOCH};
use tokio::sync::Mutex;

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
}

pub struct WallpaperStore {
    inner: Mutex<StoreInner>,
    state_file: PathBuf,
    cache: WallpaperCache,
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
        Self::with_dependencies(state_file, cache, HubbleClient::new(), Arc::new(NativeWallpaperApplier))
    }

    pub fn with_dependencies(
        state_file: PathBuf,
        cache: WallpaperCache,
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
        };

        Self {
            inner: Mutex::new(inner),
            state_file,
            cache,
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

    pub async fn apply_next_wallpaper(&self, is_automatic: bool) -> AppStateSnapshot {
        {
            let mut guard = self.inner.lock().await;
            if guard.is_loading {
                return Self::snapshot_from(&guard);
            }
            guard.is_loading = true;
            guard.error_message = None;
        }

        let result = self.fetch_and_apply_inner().await;

        let mut guard = self.inner.lock().await;
        guard.is_loading = false;

        match result {
            Ok((image, saved_path, content_hash, preview)) => {
                guard.current_image = Some(image.clone());
                guard.current_file_path = Some(saved_path.clone());
                guard.current_content_hash = Some(content_hash.clone());
                guard.preview_data_url = preview;
                guard.error_message = None;
                Self::record_bounded(&mut guard.recent_image_ids, image.id, 200);
                Self::record_bounded(&mut guard.recent_content_hashes, content_hash, 200);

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

    async fn fetch_and_apply_inner(
        &self,
    ) -> Result<(HubbleImage, PathBuf, String, Option<String>), String> {
        let max_attempts = 6;
        let mut last_error = "No high-resolution Hubble wallpapers available.".to_string();

        for _ in 0..max_attempts {
            let raw_candidate = match self.draw_next_candidate().await {
                Ok(Some(c)) => c,
                Ok(None) => return Err(HubbleError::EmptyCatalog.to_string()),
                Err(e) => return Err(e.to_string()),
            };

            let enriched = match self.client.verify_and_enrich(&raw_candidate).await {
                Ok(c) => c,
                Err(e) => {
                    last_error = e.to_string();
                    self.mark_id_seen(&raw_candidate.id).await;
                    continue;
                }
            };

            let saved = match self.download_and_validate(&enriched).await {
                Ok(s) => s,
                Err(e) => {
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

    async fn draw_next_candidate(&self) -> Result<Option<HubbleImage>, HubbleError> {
        {
            let mut guard = self.inner.lock().await;
            if !guard.catalog_pool.is_empty() {
                return Ok(Some(guard.catalog_pool.remove(0)));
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
            Ok(Some(guard.catalog_pool.remove(0)))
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
                        guard.catalog_pool.extend(unseen);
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

    fn snapshot_from(inner: &StoreInner) -> AppStateSnapshot {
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
