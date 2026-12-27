pub mod cache;
pub mod catalog;
pub mod favorites;
pub mod hubble;
mod jpeg_validator;
pub mod models;
pub mod store;
pub mod taste;
pub mod wallpaper;

use crate::catalog::{CatalogClient, CatalogWallpaper, WallpaperCatalog, WallpaperSearchResponse};
use crate::favorites::FavoriteView;
use crate::models::{AppStateSnapshot, ChangeFrequency, DisplayScope};
use crate::store::{TasteRecommendationsSnapshot, WallpaperStore};
use serde::Serialize;
use std::sync::Arc;
use std::time::Duration;
use tauri::menu::{Menu, MenuItem, PredefinedMenuItem, Submenu};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{AppHandle, Emitter, Manager, State, WindowEvent};
use tauri_plugin_deep_link::DeepLinkExt;
use tauri_plugin_updater::UpdaterExt;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct UpdateInfo {
    version: String,
    notes: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct UpdateProgress {
    downloaded: u64,
    total: Option<u64>,
}

struct AppState {
    store: Arc<WallpaperStore>,
    catalog: Arc<CatalogClient>,
}

fn spawn_deep_link_apply(app: AppHandle, store: Arc<WallpaperStore>, catalog: Arc<CatalogClient>, raw_url: String) {
    let Some(id) = catalog::extract_deep_link_wallpaper_id(&raw_url) else {
        return;
    };
    show_main_window(&app);
    tauri::async_runtime::spawn(async move {
        let mut loading = store.snapshot().await;
        if !loading.is_loading {
            loading.is_loading = true;
            emit_state(&app, &loading);
        }
        let hint = catalog.find_cached_by_id(&id).map(|c| c.to_hubble_image());
        let snap = store.apply_wallpaper_by_id(&id, hint).await;
        emit_state(&app, &snap);
    });
}

fn emit_state(app: &AppHandle, snap: &AppStateSnapshot) {
    let _ = app.emit("state-changed", snap);
}

fn show_main_window(app: &AppHandle) {
    if let Some(window) = app.get_webview_window("main") {
        let _ = window.unminimize();
        let _ = window.show();
        let _ = window.set_focus();
    }
}

#[tauri::command]
async fn get_state(state: State<'_, AppState>) -> Result<AppStateSnapshot, String> {
    Ok(state.store.snapshot().await)
}

#[tauri::command]
async fn next_wallpaper(
    app: AppHandle,
    state: State<'_, AppState>,
) -> Result<AppStateSnapshot, String> {
    let loading_snap = {
        let mut s = state.store.snapshot().await;
        s.is_loading = true;
        s
    };
    emit_state(&app, &loading_snap);

    let snap = state.store.apply_next_wallpaper(false).await;
    emit_state(&app, &snap);
    Ok(snap)
}

#[tauri::command]
async fn set_frequency(
    app: AppHandle,
    state: State<'_, AppState>,
    frequency: ChangeFrequency,
) -> Result<AppStateSnapshot, String> {
    let snap = state.store.update_frequency(frequency).await;
    emit_state(&app, &snap);
    Ok(snap)
}

#[tauri::command]
async fn set_display_scope(
    app: AppHandle,
    state: State<'_, AppState>,
    scope: DisplayScope,
) -> Result<AppStateSnapshot, String> {
    let snap = state.store.update_display_scope(scope).await;
    emit_state(&app, &snap);
    Ok(snap)
}

#[tauri::command]
async fn toggle_paused(
    app: AppHandle,
    state: State<'_, AppState>,
) -> Result<AppStateSnapshot, String> {
    let snap = state.store.toggle_paused().await;
    emit_state(&app, &snap);
    Ok(snap)
}

#[tauri::command]
async fn reveal_current_file(state: State<'_, AppState>) -> Result<(), String> {
    if let Some(path) = state.store.current_file_path().await {
        wallpaper::reveal_file_in_manager(&path);
    }
    Ok(())
}

#[tauri::command]
async fn toggle_favorite(
    app: AppHandle,
    state: State<'_, AppState>,
) -> Result<AppStateSnapshot, String> {
    let snap = state.store.toggle_current_favorite().await;
    emit_state(&app, &snap);
    let _ = app.emit("favorites-changed", ());
    Ok(snap)
}

#[tauri::command]
async fn remove_favorite(
    app: AppHandle,
    state: State<'_, AppState>,
    id: String,
) -> Result<AppStateSnapshot, String> {
    let snap = state.store.remove_favorite(&id).await;
    emit_state(&app, &snap);
    let _ = app.emit("favorites-changed", ());
    Ok(snap)
}

#[tauri::command]
async fn apply_favorite(
    app: AppHandle,
    state: State<'_, AppState>,
    id: String,
) -> Result<AppStateSnapshot, String> {
    let mut loading = state.store.snapshot().await;
    if !loading.is_loading {
        loading.is_loading = true;
        emit_state(&app, &loading);
    }
    let snap = state.store.apply_favorite(&id).await;
    emit_state(&app, &snap);
    Ok(snap)
}

#[tauri::command]
async fn list_favorites(state: State<'_, AppState>) -> Result<Vec<FavoriteView>, String> {
    Ok(state.store.list_favorites().await)
}

#[tauri::command]
async fn get_catalog(
    app: AppHandle,
    state: State<'_, AppState>,
    force_refresh: Option<bool>,
) -> Result<WallpaperCatalog, String> {
    let catalog = state
        .catalog
        .fetch_catalog(force_refresh.unwrap_or(false))
        .await?;
    let snap = state.store.set_catalog(catalog.clone()).await;
    emit_state(&app, &snap);
    Ok(catalog)
}

#[tauri::command]
async fn get_taste_recommendations(
    state: State<'_, AppState>,
) -> Result<TasteRecommendationsSnapshot, String> {
    Ok(state.store.taste_recommendations().await)
}

#[tauri::command]
async fn complete_taste_onboarding(
    app: AppHandle,
    state: State<'_, AppState>,
    selected: Vec<CatalogWallpaper>,
) -> Result<AppStateSnapshot, String> {
    let mut loading = state.store.snapshot().await;
    if !loading.is_loading {
        loading.is_loading = true;
        emit_state(&app, &loading);
    }
    let snap = state.store.complete_taste_onboarding(selected).await;
    emit_state(&app, &snap);
    Ok(snap)
}

#[tauri::command]
async fn skip_taste_onboarding(
    app: AppHandle,
    state: State<'_, AppState>,
) -> Result<AppStateSnapshot, String> {
    let snap = state.store.skip_taste_onboarding().await;
    emit_state(&app, &snap);
    Ok(snap)
}

#[tauri::command]
async fn reopen_taste_onboarding(
    app: AppHandle,
    state: State<'_, AppState>,
) -> Result<AppStateSnapshot, String> {
    let snap = state.store.reopen_taste_onboarding().await;
    emit_state(&app, &snap);
    Ok(snap)
}

#[tauri::command]
async fn search_wallpapers(
    state: State<'_, AppState>,
    query: String,
    category: Option<String>,
    limit: Option<usize>,
) -> Result<WallpaperSearchResponse, String> {
    let lim = limit.unwrap_or(24).clamp(1, 48);
    let trimmed = query.trim();
    if trimmed.len() >= 2 {
        if let Ok(remote) = state
            .catalog
            .search_remote(trimmed, category.as_deref(), lim)
            .await
        {
            return Ok(remote);
        }
    }
    let catalog = match state.catalog.load_cached() {
        Some(c) => c,
        None => state.catalog.fetch_catalog(false).await?,
    };
    let results = catalog::search_locally(&catalog.wallpapers, trimmed, category.as_deref(), lim);
    Ok(WallpaperSearchResponse {
        query: trimmed.to_string(),
        category,
        provider: "catalog".to_string(),
        latency_ms: None,
        no_match: None,
        total: results.len(),
        results,
    })
}

#[tauri::command]
async fn apply_catalog_wallpaper(
    app: AppHandle,
    state: State<'_, AppState>,
    wallpaper: CatalogWallpaper,
) -> Result<AppStateSnapshot, String> {
    let mut loading = state.store.snapshot().await;
    if !loading.is_loading {
        loading.is_loading = true;
        emit_state(&app, &loading);
    }
    let id = wallpaper.id.clone();
    let image = wallpaper.to_hubble_image();
    let snap = state.store.apply_wallpaper_by_id(&id, Some(image)).await;
    emit_state(&app, &snap);
    Ok(snap)
}

#[tauri::command]
async fn apply_wallpaper_by_id(
    app: AppHandle,
    state: State<'_, AppState>,
    id: String,
) -> Result<AppStateSnapshot, String> {
    let resolved_id = catalog::extract_direct_id(&id)
        .or_else(|| {
            let trimmed = id.trim();
            if catalog::is_safe_archive_id(trimmed) {
                Some(trimmed.to_string())
            } else {
                None
            }
        })
        .ok_or_else(|| "Invalid Hubble wallpaper ID or link.".to_string())?;

    let mut loading = state.store.snapshot().await;
    if !loading.is_loading {
        loading.is_loading = true;
        emit_state(&app, &loading);
    }
    let hint = state
        .catalog
        .find_cached_by_id(&resolved_id)
        .map(|c| c.to_hubble_image());
    let snap = state.store.apply_wallpaper_by_id(&resolved_id, hint).await;
    emit_state(&app, &snap);
    Ok(snap)
}

/// Returns the saved file name so the UI can confirm where it went.
#[tauri::command]
async fn download_current(state: State<'_, AppState>) -> Result<String, String> {
    let path = state.store.download_current().await?;
    Ok(file_name_of(&path))
}

#[tauri::command]
async fn download_favorite(state: State<'_, AppState>, id: String) -> Result<String, String> {
    let path = state.store.download_favorite(&id).await?;
    Ok(file_name_of(&path))
}

#[tauri::command]
async fn reveal_last_download(state: State<'_, AppState>) -> Result<(), String> {
    if let Some(path) = state.store.last_download_path().await {
        wallpaper::reveal_file_in_manager(&path);
    }
    Ok(())
}

fn file_name_of(path: &std::path::Path) -> String {
    path.file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_default()
}

#[tauri::command]
fn open_external_link(url: String) -> Result<(), String> {
    if url.starts_with("https://") {
        wallpaper::open_external_url(&url)
    } else {
        Err("Only HTTPS links are allowed".to_string())
    }
}

#[tauri::command]
async fn check_for_update(app: AppHandle) -> Result<Option<UpdateInfo>, String> {
    let updater = app.updater().map_err(|e| e.to_string())?;
    match updater.check().await {
        Ok(Some(update)) => Ok(Some(UpdateInfo {
            version: update.version,
            notes: update.body,
        })),
        Ok(None) => Ok(None),
        Err(e) => Err(e.to_string()),
    }
}

#[tauri::command]
async fn install_update(app: AppHandle) -> Result<(), String> {
    let updater = app.updater().map_err(|e| e.to_string())?;
    let Some(update) = updater.check().await.map_err(|e| e.to_string())? else {
        return Ok(());
    };

    let progress_app = app.clone();
    let mut downloaded: u64 = 0;
    update
        .download_and_install(
            move |chunk_len, content_len| {
                downloaded = downloaded.saturating_add(chunk_len as u64);
                let _ = progress_app.emit(
                    "update-progress",
                    UpdateProgress {
                        downloaded,
                        total: content_len,
                    },
                );
            },
            || {},
        )
        .await
        .map_err(|e| e.to_string())?;

    app.restart();
}

fn build_tray(app: &AppHandle, store: Arc<WallpaperStore>) -> tauri::Result<()> {
    let search_item = MenuItem::with_id(app, "search", "Search Wallpapers…", true, None::<&str>)?;
    let next_item = MenuItem::with_id(app, "next", "Next Wallpaper", true, None::<&str>)?;
    let pause_item = MenuItem::with_id(app, "toggle_pause", "Pause / Resume", true, None::<&str>)?;
    let favorite_item =
        MenuItem::with_id(app, "toggle_favorite", "Save / Remove Favorite", true, None::<&str>)?;
    let download_item =
        MenuItem::with_id(app, "download", "Download Wallpaper", true, None::<&str>)?;
    let favorites_item =
        MenuItem::with_id(app, "favorites", "Show Favorites…", true, None::<&str>)?;
    let sep_top = PredefinedMenuItem::separator(app)?;

    let freq_manual = MenuItem::with_id(app, "freq_manual", "Manual only", true, None::<&str>)?;
    let freq_5m = MenuItem::with_id(app, "freq_5m", "Every 5 minutes", true, None::<&str>)?;
    let freq_15m = MenuItem::with_id(app, "freq_15m", "Every 15 minutes", true, None::<&str>)?;
    let freq_1h = MenuItem::with_id(app, "freq_1h", "Every hour", true, None::<&str>)?;
    let freq_1d = MenuItem::with_id(app, "freq_1d", "Daily", true, None::<&str>)?;
    let freq_menu = Submenu::with_items(
        app,
        "Change Frequency",
        true,
        &[&freq_manual, &freq_5m, &freq_15m, &freq_1h, &freq_1d],
    )?;

    let disp_all = MenuItem::with_id(app, "disp_all", "All displays", true, None::<&str>)?;
    let disp_main = MenuItem::with_id(app, "disp_main", "Main display", true, None::<&str>)?;
    let disp_menu = Submenu::with_items(app, "Displays", true, &[&disp_all, &disp_main])?;

    let sep = PredefinedMenuItem::separator(app)?;
    let sep_bottom = PredefinedMenuItem::separator(app)?;
    let check_updates_item =
        MenuItem::with_id(app, "check_updates", "Check for Updates…", true, None::<&str>)?;
    let open_item = MenuItem::with_id(app, "open", "Open Space Wall", true, None::<&str>)?;
    let quit_item = MenuItem::with_id(app, "quit", "Quit Space Wall", true, None::<&str>)?;

    let menu = Menu::with_items(
        app,
        &[
            &search_item,
            &next_item,
            &pause_item,
            &sep_top,
            &favorite_item,
            &download_item,
            &favorites_item,
            &sep,
            &freq_menu,
            &disp_menu,
            &sep_bottom,
            &check_updates_item,
            &open_item,
            &quit_item,
        ],
    )?;

    let mut builder = TrayIconBuilder::with_id("main-tray")
        .menu(&menu)
        .tooltip("Space Wall")
        .on_menu_event(move |app, event| {
            let store = Arc::clone(&store);
            let app_handle = app.clone();
            match event.id.as_ref() {
                "open" => show_main_window(&app_handle),
                "check_updates" => {
                    show_main_window(&app_handle);
                    let _ = app_handle.emit("trigger-update-check", ());
                }
                "quit" => app_handle.exit(0),
                "favorites" => {
                    show_main_window(&app_handle);
                    let _ = app_handle.emit("open-favorites", ());
                }
                "search" => {
                    show_main_window(&app_handle);
                    let _ = app_handle.emit("open-search", ());
                }
                "toggle_favorite" => {
                    tauri::async_runtime::spawn(async move {
                        let snap = store.toggle_current_favorite().await;
                        emit_state(&app_handle, &snap);
                        let _ = app_handle.emit("favorites-changed", ());
                    });
                }
                "download" => {
                    tauri::async_runtime::spawn(async move {
                        if let Ok(path) = store.download_current().await {
                            wallpaper::reveal_file_in_manager(&path);
                        }
                    });
                }
                "next" => {
                    tauri::async_runtime::spawn(async move {
                        let mut loading = store.snapshot().await;
                        loading.is_loading = true;
                        emit_state(&app_handle, &loading);
                        let snap = store.apply_next_wallpaper(false).await;
                        emit_state(&app_handle, &snap);
                    });
                }
                "toggle_pause" => {
                    tauri::async_runtime::spawn(async move {
                        let snap = store.toggle_paused().await;
                        emit_state(&app_handle, &snap);
                    });
                }
                "freq_manual" => spawn_freq(app_handle, store, ChangeFrequency::Manual),
                "freq_5m" => spawn_freq(app_handle, store, ChangeFrequency::Every5Minutes),
                "freq_15m" => spawn_freq(app_handle, store, ChangeFrequency::Every15Minutes),
                "freq_1h" => spawn_freq(app_handle, store, ChangeFrequency::Hourly),
                "freq_1d" => spawn_freq(app_handle, store, ChangeFrequency::Daily),
                "disp_all" => spawn_scope(app_handle, store, DisplayScope::AllDisplays),
                "disp_main" => spawn_scope(app_handle, store, DisplayScope::MainDisplay),
                _ => {}
            }
        })
        .on_tray_icon_event(|tray, event| {
            if let TrayIconEvent::Click {
                button: MouseButton::Left,
                button_state: MouseButtonState::Up,
                ..
            } = event
            {
                show_main_window(tray.app_handle());
            }
        });

    if let Some(icon) = app.default_window_icon().cloned() {
        builder = builder.icon(icon);
    }

    builder.build(app)?;
    Ok(())
}

fn spawn_freq(app: AppHandle, store: Arc<WallpaperStore>, freq: ChangeFrequency) {
    tauri::async_runtime::spawn(async move {
        let snap = store.update_frequency(freq).await;
        emit_state(&app, &snap);
    });
}

fn spawn_scope(app: AppHandle, store: Arc<WallpaperStore>, scope: DisplayScope) {
    tauri::async_runtime::spawn(async move {
        let snap = store.update_display_scope(scope).await;
        emit_state(&app, &snap);
    });
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let store = Arc::new(WallpaperStore::new());
    let catalog = Arc::new(CatalogClient::new());

    let single_store = Arc::clone(&store);
    let single_catalog = Arc::clone(&catalog);

    tauri::Builder::default()
        .plugin(tauri_plugin_single_instance::init(move |app, argv, _cwd| {
            show_main_window(app);
            for arg in argv.into_iter().skip(1) {
                if catalog::extract_deep_link_wallpaper_id(&arg).is_some() {
                    spawn_deep_link_apply(
                        app.clone(),
                        Arc::clone(&single_store),
                        Arc::clone(&single_catalog),
                        arg,
                    );
                    break;
                }
            }
        }))
        .plugin(tauri_plugin_deep_link::init())
        .plugin(tauri_plugin_process::init())
        .plugin(tauri_plugin_updater::Builder::new().build())
        .manage(AppState {
            store: Arc::clone(&store),
            catalog: Arc::clone(&catalog),
        })
        .setup(move |app| {
            let handle = app.handle().clone();
            build_tray(&handle, Arc::clone(&store))?;

            // Handle spacewall://w/<id> deep links (both cold launch and while running).
            if let Ok(Some(urls)) = app.deep_link().get_current() {
                if let Some(first) = urls.into_iter().next() {
                    spawn_deep_link_apply(
                        handle.clone(),
                        Arc::clone(&store),
                        Arc::clone(&catalog),
                        first.to_string(),
                    );
                }
            }
            let dl_handle = handle.clone();
            let dl_store = Arc::clone(&store);
            let dl_catalog = Arc::clone(&catalog);
            app.deep_link().on_open_url(move |event| {
                if let Some(first) = event.urls().into_iter().next() {
                    spawn_deep_link_apply(
                        dl_handle.clone(),
                        Arc::clone(&dl_store),
                        Arc::clone(&dl_catalog),
                        first.to_string(),
                    );
                }
            });

            // Warm the local Hubble catalog in the background for on-device taste recommendations.
            let cat_store = Arc::clone(&store);
            let cat_client = Arc::clone(&catalog);
            let cat_handle = handle.clone();
            tauri::async_runtime::spawn(async move {
                if let Some(cached) = cat_client.load_cached() {
                    let snap = cat_store.set_catalog(cached).await;
                    emit_state(&cat_handle, &snap);
                }
                if let Ok(fresh) = cat_client.fetch_catalog(false).await {
                    let snap = cat_store.set_catalog(fresh).await;
                    emit_state(&cat_handle, &snap);
                }
            });

            // Background scheduler loop (checks immediately on launch and every 20s, handling sleep/wake automatically).
            let bg_store = Arc::clone(&store);
            let bg_handle = handle.clone();
            tauri::async_runtime::spawn(async move {
                loop {
                    if bg_store.should_auto_fetch_now().await {
                        let snap = bg_store.apply_next_wallpaper(true).await;
                        emit_state(&bg_handle, &snap);
                    }
                    tokio::time::sleep(Duration::from_secs(20)).await;
                }
            });

            Ok(())
        })
        .on_window_event(|window, event| {
            // Closing the window hides it to the system tray so wallpaper rotation keeps running.
            if let WindowEvent::CloseRequested { api, .. } = event {
                api.prevent_close();
                let _ = window.hide();
            }
        })
        .invoke_handler(tauri::generate_handler![
            get_state,
            next_wallpaper,
            set_frequency,
            set_display_scope,
            toggle_paused,
            reveal_current_file,
            toggle_favorite,
            remove_favorite,
            apply_favorite,
            list_favorites,
            get_catalog,
            get_taste_recommendations,
            complete_taste_onboarding,
            skip_taste_onboarding,
            reopen_taste_onboarding,
            search_wallpapers,
            apply_catalog_wallpaper,
            apply_wallpaper_by_id,
            download_current,
            download_favorite,
            reveal_last_download,
            open_external_link,
            check_for_update,
            install_update
        ])
        .run(tauri::generate_context!())
        .expect("error while running Space Wallpapers desktop app");
}
