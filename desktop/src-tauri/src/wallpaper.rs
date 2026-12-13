use crate::models::DisplayScope;
use std::path::Path;
use thiserror::Error;

#[derive(Debug, Error)]
pub enum WallpaperError {
    #[error("Wallpaper file could not be found at {0}")]
    FileMissing(String),
    #[error("Failed to set desktop wallpaper: {0}")]
    ApplyFailed(String),
}

pub trait WallpaperApplier: Send + Sync {
    fn apply(&self, file_path: &Path, scope: DisplayScope) -> Result<(), WallpaperError>;
    fn primary_display_aspect(&self) -> f64 {
        16.0 / 9.0
    }
}

#[derive(Default)]
pub struct NativeWallpaperApplier;

impl WallpaperApplier for NativeWallpaperApplier {
    fn apply(&self, file_path: &Path, scope: DisplayScope) -> Result<(), WallpaperError> {
        if !file_path.exists() {
            return Err(WallpaperError::FileMissing(
                file_path.display().to_string(),
            ));
        }
        apply_os_wallpaper(file_path, scope)
    }
}

#[cfg(target_os = "windows")]
fn apply_os_wallpaper(file_path: &Path, scope: DisplayScope) -> Result<(), WallpaperError> {
    use std::ffi::OsStr;
    use std::os::windows::ffi::OsStrExt;
    use windows::core::{PCWSTR, PWSTR};
    use windows::Win32::System::Com::{
        CoCreateInstance, CoInitializeEx, CoUninitialize, CLSCTX_ALL, COINIT_APARTMENTTHREADED,
    };
    use windows::Win32::UI::Shell::{DesktopWallpaper, IDesktopWallpaper, DWPOS_FILL};
    use windows::Win32::UI::WindowsAndMessaging::{
        SystemParametersInfoW, SPIF_SENDCHANGE, SPIF_UPDATEINIFILE, SPI_SETDESKWALLPAPER,
    };

    let wide_path: Vec<u16> = OsStr::new(file_path)
        .encode_wide()
        .chain(std::iter::once(0))
        .collect();

    // Try IDesktopWallpaper COM API first (supports AllDisplays and MainDisplay individually + DWPOS_FILL).
    let com_result: windows::core::Result<()> = unsafe {
        let init = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
        let needs_uninit = init.is_ok();
        let res = (|| {
            let desktop: IDesktopWallpaper = CoCreateInstance(&DesktopWallpaper, None, CLSCTX_ALL)?;
            desktop.SetPosition(DWPOS_FILL)?;
            match scope {
                DisplayScope::AllDisplays => {
                    desktop.SetWallpaper(PCWSTR::null(), PCWSTR(wide_path.as_ptr()))?;
                }
                DisplayScope::MainDisplay => {
                    let count = desktop.GetMonitorDevicePathCount()?;
                    if count == 0 {
                        desktop.SetWallpaper(PCWSTR::null(), PCWSTR(wide_path.as_ptr()))?;
                    } else {
                        let monitor_id: PWSTR = desktop.GetMonitorDevicePathAt(0)?;
                        let set_res = desktop.SetWallpaper(PCWSTR(monitor_id.0), PCWSTR(wide_path.as_ptr()));
                        windows::Win32::System::Com::CoTaskMemFree(Some(monitor_id.0 as *const _));
                        set_res?;
                    }
                }
            }
            Ok(())
        })();
        if needs_uninit {
            CoUninitialize();
        }
        res
    };

    if com_result.is_ok() {
        return Ok(());
    }

    // Fallback to SystemParametersInfoW if IDesktopWallpaper is unavailable.
    let ok = unsafe {
        SystemParametersInfoW(
            SPI_SETDESKWALLPAPER,
            0,
            Some(wide_path.as_ptr() as *mut _),
            SPIF_UPDATEINIFILE | SPIF_SENDCHANGE,
        )
    };
    ok.map_err(|e| WallpaperError::ApplyFailed(e.to_string()))
}

#[cfg(target_os = "linux")]
fn apply_os_wallpaper(file_path: &Path, _scope: DisplayScope) -> Result<(), WallpaperError> {
    use std::process::Command;

    let path_str = file_path.to_string_lossy().to_string();
    let uri = format!("file://{path_str}");
    let desktop = std::env::var("XDG_CURRENT_DESKTOP")
        .unwrap_or_default()
        .to_lowercase();

    // 1. GNOME / Ubuntu / Pop!_OS / Pantheon
    if desktop.contains("gnome") || desktop.contains("ubuntu") || desktop.contains("unity") {
        let ok1 = run_cmd("gsettings", &["set", "org.gnome.desktop.background", "picture-uri", &uri]);
        let _ = run_cmd("gsettings", &["set", "org.gnome.desktop.background", "picture-uri-dark", &uri]);
        let _ = run_cmd("gsettings", &["set", "org.gnome.desktop.background", "picture-options", "zoom"]);
        if ok1 {
            return Ok(());
        }
    }

    // 2. Cinnamon
    if desktop.contains("cinnamon") {
        if run_cmd("gsettings", &["set", "org.cinnamon.desktop.background", "picture-uri", &uri]) {
            let _ = run_cmd("gsettings", &["set", "org.cinnamon.desktop.background", "picture-options", "zoom"]);
            return Ok(());
        }
    }

    // 3. KDE Plasma
    if desktop.contains("kde") || desktop.contains("plasma") {
        if run_cmd("plasma-apply-wallpaperimage", &[&path_str]) {
            return Ok(());
        }
    }

    // 4. XFCE
    if desktop.contains("xfce") {
        if let Ok(output) = Command::new("xfconf-query")
            .args(["-c", "xfce4-desktop", "-l"])
            .output()
        {
            if output.status.success() {
                let stdout = String::from_utf8_lossy(&output.stdout);
                let mut updated = false;
                for prop in stdout.lines().filter(|l| l.ends_with("/last-image")) {
                    if run_cmd("xfconf-query", &["-c", "xfce4-desktop", "-p", prop, "-s", &path_str]) {
                        updated = true;
                    }
                }
                if updated {
                    return Ok(());
                }
            }
        }
    }

    // 5. Wayland compositors (swww / hyprctl hyprpaper / swaybg)
    if run_cmd("swww", &["img", &path_str]) {
        return Ok(());
    }
    if desktop.contains("hyprland") {
        let _ = run_cmd("hyprctl", &["hyprpaper", "preload", &path_str]);
        if run_cmd("hyprctl", &["hyprpaper", "wallpaper", &format!(",{path_str}")]) {
            return Ok(());
        }
    }

    // 6. X11 fallbacks (feh / nitrogen)
    if run_cmd("feh", &["--bg-fill", &path_str]) {
        return Ok(());
    }
    if run_cmd("nitrogen", &["--set-zoom-fill", "--save", &path_str]) {
        return Ok(());
    }

    // 7. Generic GNOME gsettings fallback when XDG_CURRENT_DESKTOP is unset
    if run_cmd("gsettings", &["set", "org.gnome.desktop.background", "picture-uri", &uri]) {
        let _ = run_cmd("gsettings", &["set", "org.gnome.desktop.background", "picture-uri-dark", &uri]);
        return Ok(());
    }

    Err(WallpaperError::ApplyFailed(
        "No supported Linux wallpaper backend found (tried GNOME gsettings, KDE plasma-apply-wallpaperimage, XFCE xfconf-query, swww, hyprctl, feh, nitrogen)".to_string(),
    ))
}

#[cfg(target_os = "macos")]
fn apply_os_wallpaper(file_path: &Path, scope: DisplayScope) -> Result<(), WallpaperError> {
    let escaped = file_path
        .to_string_lossy()
        .replace('\\', "\\\\")
        .replace('"', "\\\"");
    let script = match scope {
        DisplayScope::AllDisplays => format!(
            r#"tell application "System Events" to tell every desktop to set picture to POSIX file "{escaped}""#
        ),
        DisplayScope::MainDisplay => format!(
            r#"tell application "System Events" to tell desktop 1 to set picture to POSIX file "{escaped}""#
        ),
    };
    if run_cmd("osascript", &["-e", &script]) {
        Ok(())
    } else {
        Err(WallpaperError::ApplyFailed("osascript failed".to_string()))
    }
}

#[cfg(not(target_os = "windows"))]
fn run_cmd(program: &str, args: &[&str]) -> bool {
    std::process::Command::new(program)
        .args(args)
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

pub fn reveal_file_in_manager(file_path: &Path) {
    #[cfg(target_os = "windows")]
    {
        let _ = std::process::Command::new("explorer")
            .arg(format!("/select,{}", file_path.display()))
            .spawn();
    }
    #[cfg(target_os = "linux")]
    {
        if let Some(parent) = file_path.parent() {
            let _ = std::process::Command::new("xdg-open").arg(parent).spawn();
        }
    }
    #[cfg(target_os = "macos")]
    {
        let _ = std::process::Command::new("open")
            .args(["-R", &file_path.to_string_lossy()])
            .spawn();
    }
}

pub fn open_external_url(url: &str) -> Result<(), String> {
    #[cfg(target_os = "windows")]
    {
        // Pass the complete URL directly to the browser. cmd interprets & and % in query strings.
        use windows::core::{w, HSTRING, PCWSTR};
        use windows::Win32::UI::Shell::ShellExecuteW;
        use windows::Win32::UI::WindowsAndMessaging::SW_SHOWNORMAL;
        let result = unsafe {
            ShellExecuteW(
                None,
                w!("open"),
                &HSTRING::from(url),
                PCWSTR::null(),
                PCWSTR::null(),
                SW_SHOWNORMAL,
            )
        };
        if result.0 as isize <= 32 {
            return Err("Could not open the browser".into());
        }
        Ok(())
    }
    #[cfg(not(target_os = "windows"))]
    {
        let command = if cfg!(target_os = "macos") { "open" } else { "xdg-open" };
        std::process::Command::new(command)
            .arg(url)
            .spawn()
            .map(|_| ())
            .map_err(|error| error.to_string())
    }
}

#[cfg(all(test, target_os = "windows"))]
mod windows_tests {
    use super::*;
    use image::{ImageBuffer, Rgb};

    #[test]
    fn native_windows_applier_sets_wallpaper_or_falls_back_cleanly() {
        let dir = tempfile::tempdir().unwrap();
        let img_path = dir.path().join("test-wallpaper.jpg");
        let img = ImageBuffer::from_fn(64, 64, |x, y| Rgb([(x * 4) as u8, (y * 4) as u8, 128]));
        img.save_with_format(&img_path, image::ImageFormat::Jpeg)
            .unwrap();

        let applier = NativeWallpaperApplier;
        applier
            .apply(&img_path, DisplayScope::AllDisplays)
            .expect("Windows wallpaper apply (IDesktopWallpaper or SystemParametersInfoW fallback) should succeed");
        applier
            .apply(&img_path, DisplayScope::MainDisplay)
            .expect("Windows MainDisplay wallpaper apply should succeed");
    }
}
