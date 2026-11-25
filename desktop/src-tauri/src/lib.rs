pub mod cache;
pub mod hubble;
mod jpeg_validator;
pub mod models;
pub mod store;
pub mod wallpaper;

use crate::models::{AppStateSnapshot, ChangeFrequency, DisplayScope};
use crate::store::WallpaperStore;
use std::sync::Arc;
use std::time::Duration;
use tauri::menu::{Menu, MenuItem, PredefinedMenuItem, Submenu};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{AppHandle, Emitter, Manager, State, WindowEvent};

struct AppState {
    store: Arc<WallpaperStore>,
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
fn open_external_link(url: String) -> Result<(), String> {
    if url.starts_with("https://") {
        wallpaper::open_external_url(&url);
        Ok(())
    } else {
        Err("Only HTTPS links are allowed".to_string())
    }
}

fn build_tray(app: &AppHandle, store: Arc<WallpaperStore>) -> tauri::Result<()> {
    let next_item = MenuItem::with_id(app, "next", "Next Wallpaper", true, None::<&str>)?;
    let pause_item = MenuItem::with_id(app, "toggle_pause", "Pause / Resume", true, None::<&str>)?;

    let freq_manual = MenuItem::with_id(app, "freq_manual", "Manual only", true, None::<&str>)?;
    let freq_15m = MenuItem::with_id(app, "freq_15m", "Every 15 minutes", true, None::<&str>)?;
    let freq_30m = MenuItem::with_id(app, "freq_30m", "Every 30 minutes", true, None::<&str>)?;
    let freq_1h = MenuItem::with_id(app, "freq_1h", "Every hour", true, None::<&str>)?;
    let freq_6h = MenuItem::with_id(app, "freq_6h", "Every 6 hours", true, None::<&str>)?;
    let freq_1d = MenuItem::with_id(app, "freq_1d", "Daily", true, None::<&str>)?;
    let freq_menu = Submenu::with_items(
        app,
        "Change Frequency",
        true,
        &[&freq_manual, &freq_15m, &freq_30m, &freq_1h, &freq_6h, &freq_1d],
    )?;

    let disp_all = MenuItem::with_id(app, "disp_all", "All displays", true, None::<&str>)?;
    let disp_main = MenuItem::with_id(app, "disp_main", "Main display", true, None::<&str>)?;
    let disp_menu = Submenu::with_items(app, "Displays", true, &[&disp_all, &disp_main])?;

    let sep = PredefinedMenuItem::separator(app)?;
    let open_item = MenuItem::with_id(app, "open", "Open Space Wallpapers", true, None::<&str>)?;
    let quit_item = MenuItem::with_id(app, "quit", "Quit Space Wallpapers", true, None::<&str>)?;

    let menu = Menu::with_items(
        app,
        &[
            &next_item,
            &pause_item,
            &freq_menu,
            &disp_menu,
            &sep,
            &open_item,
            &quit_item,
        ],
    )?;

    let mut builder = TrayIconBuilder::with_id("main-tray")
        .menu(&menu)
        .tooltip("Space Wallpapers")
        .on_menu_event(move |app, event| {
            let store = Arc::clone(&store);
            let app_handle = app.clone();
            match event.id.as_ref() {
                "open" => show_main_window(&app_handle),
                "quit" => app_handle.exit(0),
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
                "freq_15m" => spawn_freq(app_handle, store, ChangeFrequency::Every15Minutes),
                "freq_30m" => spawn_freq(app_handle, store, ChangeFrequency::Every30Minutes),
                "freq_1h" => spawn_freq(app_handle, store, ChangeFrequency::Hourly),
                "freq_6h" => spawn_freq(app_handle, store, ChangeFrequency::Every6Hours),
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

    tauri::Builder::default()
        .manage(AppState {
            store: Arc::clone(&store),
        })
        .setup(move |app| {
            let handle = app.handle().clone();
            build_tray(&handle, Arc::clone(&store))?;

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
            open_external_link
        ])
        .run(tauri::generate_context!())
        .expect("error while running Space Wallpapers desktop app");
}
