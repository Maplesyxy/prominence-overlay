//! Per-OS bits: system accent + dark/light, window styling (Fluent corners/acrylic, capture exclusion, no-activate
//! orb, topmost re-assert), the app in front (for /app), start at login, and GNOME shortcuts on Wayland.

use tauri::WebviewWindow;

#[allow(dead_code)]
fn hex(r: u8, g: u8, b: u8) -> String {
    format!("#{r:02x}{g:02x}{b:02x}")
}

// ---------------------------------------------------------------- Windows

#[cfg(windows)]
mod win {
    use windows_sys::Win32::Foundation::HWND;
    use windows_sys::Win32::Graphics::Dwm::DwmSetWindowAttribute;
    use windows_sys::Win32::System::Registry::{RegGetValueW, HKEY_CURRENT_USER, RRF_RT_REG_DWORD};
    use windows_sys::Win32::UI::WindowsAndMessaging::*;

    pub fn wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(Some(0)).collect()
    }

    pub fn reg_dword(key: &str, value: &str) -> Option<u32> {
        let (k, v) = (wide(key), wide(value));
        let mut data: u32 = 0;
        let mut size = 4u32;
        let rc = unsafe {
            RegGetValueW(HKEY_CURRENT_USER, k.as_ptr(), v.as_ptr(), RRF_RT_REG_DWORD, std::ptr::null_mut(),
                         &mut data as *mut u32 as *mut _, &mut size)
        };
        (rc == 0).then_some(data)
    }

    pub fn hwnd(w: &tauri::WebviewWindow) -> Option<HWND> {
        w.hwnd().ok().map(|h| h.0 as HWND)
    }

    pub fn round_corners(h: HWND, small: bool) {
        const DWMWA_WINDOW_CORNER_PREFERENCE: u32 = 33;
        let pref: u32 = if small { 3 } else { 2 }; // DWMWCP_ROUNDSMALL / DWMWCP_ROUND
        unsafe { DwmSetWindowAttribute(h, DWMWA_WINDOW_CORNER_PREFERENCE, &pref as *const u32 as *const _, 4) };
    }

    pub fn dark_frame(h: HWND, dark: bool) {
        const DWMWA_USE_IMMERSIVE_DARK_MODE: u32 = 20;
        let v: u32 = dark as u32;
        unsafe { DwmSetWindowAttribute(h, DWMWA_USE_IMMERSIVE_DARK_MODE, &v as *const u32 as *const _, 4) };
    }

    /// Leave our windows out of every screen capture (ours and other apps'), Windows 10 2004+.
    /// PROMINENCE_OVERLAY_SHOW_IN_CAPTURES=1 keeps them in (screenshots of the overlay itself, the CI test).
    pub fn exclude_from_capture(h: HWND) {
        if std::env::var_os("PROMINENCE_OVERLAY_SHOW_IN_CAPTURES").is_some() {
            return;
        }
        const WDA_EXCLUDEFROMCAPTURE: u32 = 0x11;
        unsafe { SetWindowDisplayAffinity(h, WDA_EXCLUDEFROMCAPTURE) };
    }

    /// Clicking the orb shouldn't pull focus away from a game or the app you're in.
    pub fn no_activate(h: HWND) {
        unsafe {
            let ex = GetWindowLongPtrW(h, GWL_EXSTYLE);
            SetWindowLongPtrW(h, GWL_EXSTYLE, ex | (WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW) as isize);
        }
    }

    /// The foreground window if it isn't ours: (app name, window title). The app name is the exe's
    /// FileDescription ("Google Chrome"), else its file name.
    pub fn front_window() -> Option<(String, String)> {
        use windows_sys::Win32::Foundation::CloseHandle;
        use windows_sys::Win32::System::Threading::{OpenProcess, QueryFullProcessImageNameW, PROCESS_QUERY_LIMITED_INFORMATION};
        unsafe {
            let h = GetForegroundWindow();
            if h.is_null() {
                return None;
            }
            let mut pid = 0u32;
            GetWindowThreadProcessId(h, &mut pid);
            if pid == 0 || pid == std::process::id() {
                return None;
            }
            let mut buf = [0u16; 512];
            let n = GetWindowTextW(h, buf.as_mut_ptr(), buf.len() as i32).max(0) as usize;
            let title = String::from_utf16_lossy(&buf[..n]);
            let mut name = String::new();
            let ph = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
            if !ph.is_null() {
                let mut path = [0u16; 1024];
                let mut len = path.len() as u32;
                if QueryFullProcessImageNameW(ph, 0, path.as_mut_ptr(), &mut len) != 0 {
                    let p = &path[..len as usize];
                    name = file_description(p).unwrap_or_else(|| {
                        let s = String::from_utf16_lossy(p);
                        std::path::Path::new(&s).file_stem().map(|f| f.to_string_lossy().into_owned()).unwrap_or(s)
                    });
                }
                CloseHandle(ph);
            }
            if name.is_empty() {
                name = "?".into();
            }
            Some((name, title))
        }
    }

    unsafe fn file_description(path: &[u16]) -> Option<String> {
        use windows_sys::Win32::Storage::FileSystem::{GetFileVersionInfoSizeW, GetFileVersionInfoW, VerQueryValueW};
        let mut z: Vec<u16> = path.to_vec();
        z.push(0);
        let size = GetFileVersionInfoSizeW(z.as_ptr(), std::ptr::null_mut());
        if size == 0 {
            return None;
        }
        let mut data = vec![0u8; size as usize];
        if GetFileVersionInfoW(z.as_ptr(), 0, size, data.as_mut_ptr() as *mut _) == 0 {
            return None;
        }
        let mut ptr: *mut core::ffi::c_void = std::ptr::null_mut();
        let mut len = 0u32;
        let q = wide("\\VarFileInfo\\Translation");
        if VerQueryValueW(data.as_ptr() as *const _, q.as_ptr(), &mut ptr, &mut len) == 0 || len < 4 {
            return None;
        }
        let lang = *(ptr as *const u16);
        let cp = *((ptr as *const u16).add(1));
        let q = wide(&format!("\\StringFileInfo\\{lang:04x}{cp:04x}\\FileDescription"));
        if VerQueryValueW(data.as_ptr() as *const _, q.as_ptr(), &mut ptr, &mut len) == 0 || len == 0 {
            return None;
        }
        let s = std::slice::from_raw_parts(ptr as *const u16, len as usize);
        let d = String::from_utf16_lossy(s).trim_end_matches('\0').trim().to_string();
        (!d.is_empty()).then_some(d)
    }

    pub fn topmost(h: HWND) {
        unsafe {
            SetWindowPos(h, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER);
        }
    }
}

/// System accent as #rrggbb.
pub async fn accent() -> Option<String> {
    #[cfg(windows)]
    {
        // DWM\AccentColor is 0xAABBGGRR
        let v = win::reg_dword("Software\\Microsoft\\Windows\\DWM", "AccentColor")?;
        return Some(hex((v & 0xff) as u8, (v >> 8 & 0xff) as u8, (v >> 16 & 0xff) as u8));
    }
    #[cfg(target_os = "linux")]
    {
        if let Ok(s) = ashpd::desktop::settings::Settings::new().await {
            if let Ok(c) = s.accent_color().await {
                let f = |x: f64| (x.clamp(0.0, 1.0) * 255.0).round() as u8;
                if (0.0..=1.0).contains(&c.red()) {
                    return Some(hex(f(c.red()), f(c.green()), f(c.blue())));
                }
            }
        }
        // GNOME 47+ named accents, when the portal doesn't have the key
        let out = std::process::Command::new("gsettings")
            .args(["get", "org.gnome.desktop.interface", "accent-color"])
            .output()
            .ok()?;
        let name = String::from_utf8_lossy(&out.stdout).trim().trim_matches('\'').to_string();
        let c = match name.as_str() {
            "teal" => "#2190a4", "green" => "#3a944a", "yellow" => "#c88800", "orange" => "#ed5b00",
            "red" => "#e62d42", "pink" => "#d56199", "purple" => "#9141ac", "slate" => "#6f8396",
            "blue" => "#3584e4", _ => return None,
        };
        return Some(c.into());
    }
    #[allow(unreachable_code)]
    None
}

/// "dark" or "light".
pub async fn scheme() -> &'static str {
    #[cfg(windows)]
    {
        let light = win::reg_dword(
            "Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", "AppsUseLightTheme");
        return if light == Some(0) { "dark" } else { "light" };
    }
    #[cfg(target_os = "linux")]
    {
        use ashpd::desktop::settings::{ColorScheme, Settings};
        if let Ok(s) = Settings::new().await {
            match s.color_scheme().await {
                Ok(ColorScheme::PreferDark) => return "dark",
                Ok(ColorScheme::PreferLight) => return "light",
                _ => {}
            }
        }
        let gtk = std::process::Command::new("gsettings")
            .args(["get", "org.gnome.desktop.interface", "gtk-theme"])
            .output()
            .map(|o| String::from_utf8_lossy(&o.stdout).to_lowercase())
            .unwrap_or_default();
        return if gtk.contains("dark") { "dark" } else { "light" };
    }
    #[allow(unreachable_code)]
    "light"
}

pub fn style_orb(w: &WebviewWindow) {
    #[cfg(windows)]
    if let Some(h) = win::hwnd(w) {
        win::no_activate(h);
        win::exclude_from_capture(h);
    }
    let _ = w;
}

/// Fluent flyout on Windows: acrylic, rounded corners, dark/light frame. Linux draws its own rounded card in CSS.
pub fn style_panel(w: &WebviewWindow, dark: bool, setup: bool) {
    #[cfg(windows)]
    {
        use tauri::window::{Effect, EffectsBuilder};
        let effect = if setup { Effect::Mica } else { Effect::Acrylic };
        let _ = w.set_effects(EffectsBuilder::new().effect(effect).build());
        if let Some(h) = win::hwnd(w) {
            win::round_corners(h, false);
            win::dark_frame(h, dark);
            if !setup {
                win::exclude_from_capture(h);
            }
        }
    }
    let _ = (w, dark, setup);
}

pub fn exclude_from_capture(w: &WebviewWindow) {
    #[cfg(windows)]
    if let Some(h) = win::hwnd(w) {
        win::exclude_from_capture(h);
    }
    let _ = w;
}

/// Re-assert topmost (borderless-fullscreen games push themselves to the top now and then).
pub fn keep_on_top(w: &WebviewWindow) {
    #[cfg(windows)]
    if let Some(h) = win::hwnd(w) {
        win::topmost(h);
    }
    #[cfg(not(windows))]
    let _ = w.set_always_on_top(true);
}

/// The app in front, if it isn't us: (app name, window title). Windows: the foreground window. X11 (and XWayland
/// apps on Wayland): _NET_ACTIVE_WINDOW. Wayland-native windows aren't visible to anyone: None.
pub fn front_window() -> Option<(String, String)> {
    #[cfg(windows)]
    return win::front_window();
    #[cfg(target_os = "linux")]
    return x11_front_window();
    #[allow(unreachable_code)]
    None
}

#[cfg(target_os = "linux")]
fn x11_front_window() -> Option<(String, String)> {
    use x11rb::connection::Connection;
    use x11rb::protocol::xproto::{Atom, AtomEnum, ConnectionExt, Window};
    let (conn, n) = x11rb::connect(None).ok()?;
    let root = conn.setup().roots[n].root;
    let atom = |name: &str| -> Option<Atom> { Some(conn.intern_atom(false, name.as_bytes()).ok()?.reply().ok()?.atom) };
    let prop = |w: Window, p: Atom, t: Atom, len: u32| -> Option<Vec<u8>> {
        let r = conn.get_property(false, w, p, t, 0, len).ok()?.reply().ok()?;
        (!r.value.is_empty()).then_some(r.value)
    };
    let active = prop(root, atom("_NET_ACTIVE_WINDOW")?, AtomEnum::WINDOW.into(), 1)?;
    let w = u32::from_ne_bytes(active.get(..4)?.try_into().ok()?);
    if w == 0 {
        return None;
    }
    if let Some(pid) = prop(w, atom("_NET_WM_PID")?, AtomEnum::CARDINAL.into(), 1) {
        if pid.len() >= 4 && u32::from_ne_bytes(pid[..4].try_into().ok()?) == std::process::id() {
            return None;
        }
    }
    let title = prop(w, atom("_NET_WM_NAME")?, atom("UTF8_STRING")?, 1024)
        .or_else(|| prop(w, AtomEnum::WM_NAME.into(), AtomEnum::STRING.into(), 1024))
        .map(|v| String::from_utf8_lossy(&v).into_owned())
        .unwrap_or_default();
    // WM_CLASS is "instance\0Class\0": the class is the app's name ("Firefox", "Gnome-terminal")
    let class = prop(w, AtomEnum::WM_CLASS.into(), AtomEnum::STRING.into(), 256)
        .map(|v| {
            let parts: Vec<String> =
                v.split(|b| *b == 0).filter(|p| !p.is_empty()).map(|p| String::from_utf8_lossy(p).into_owned()).collect();
            parts.get(1).or(parts.first()).cloned().unwrap_or_default()
        })
        .unwrap_or_default();
    if class.is_empty() && title.is_empty() {
        return None;
    }
    Some((if class.is_empty() { "?".into() } else { class }, title))
}

/// Whether our windows are left out of captures automatically (else hide them before grabbing).
pub fn capture_excludes_self() -> bool {
    cfg!(windows)
}

// ---------------------------------------------------------------- start at login

fn exe_for_login() -> String {
    // an AppImage runs from a temporary mount: start the .AppImage file itself
    std::env::var("APPIMAGE")
        .ok()
        .or_else(|| std::env::current_exe().ok().map(|p| p.to_string_lossy().into_owned()))
        .unwrap_or_default()
}

#[cfg(target_os = "linux")]
fn autostart_file() -> std::path::PathBuf {
    let base = std::env::var_os("XDG_CONFIG_HOME")
        .map(std::path::PathBuf::from)
        .unwrap_or_else(|| std::path::PathBuf::from(std::env::var("HOME").unwrap_or_default()).join(".config"));
    base.join("autostart").join("prominence-overlay.desktop")
}

pub fn autostart_enabled() -> bool {
    #[cfg(target_os = "linux")]
    return autostart_file().exists();
    #[cfg(windows)]
    return std::process::Command::new("reg")
        .args(["query", r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run", "/v", "ProminenceOverlay"])
        .creation_flags(0x0800_0000)
        .output()
        .map(|o| o.status.success())
        .unwrap_or(false);
    #[allow(unreachable_code)]
    false
}

#[cfg(windows)]
use std::os::windows::process::CommandExt;

pub fn set_autostart(on: bool) -> Result<(), String> {
    let exe = exe_for_login();
    #[cfg(target_os = "linux")]
    {
        let f = autostart_file();
        if !on {
            let _ = std::fs::remove_file(&f);
            return Ok(());
        }
        std::fs::create_dir_all(f.parent().unwrap()).map_err(|e| e.to_string())?;
        let body = format!(
            "[Desktop Entry]\nType=Application\nName=Prominence Overlay\nExec=\"{exe}\"\nIcon=prominence-overlay\n\
             X-GNOME-Autostart-enabled=true\nX-GNOME-Autostart-Delay=3\nNoDisplay=true\n"
        );
        return std::fs::write(&f, body).map_err(|e| e.to_string());
    }
    #[cfg(windows)]
    {
        let key = r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run";
        let mut c = std::process::Command::new("reg");
        if on {
            c.args(["add", key, "/v", "ProminenceOverlay", "/t", "REG_SZ", "/d", &format!("\"{exe}\""), "/f"]);
        } else {
            c.args(["delete", key, "/v", "ProminenceOverlay", "/f"]);
        }
        let ok = c.creation_flags(0x0800_0000).output().map(|o| o.status.success()).unwrap_or(false);
        return if ok || !on { Ok(()) } else { Err("couldn't write the Run key".into()) };
    }
    #[allow(unreachable_code)]
    {
        let _ = (on, exe);
        Err("start at login isn't supported here".into())
    }
}

// ---------------------------------------------------------------- GNOME shortcuts (Wayland has no global hotkeys)

pub fn desktop() -> String {
    std::env::var("XDG_CURRENT_DESKTOP").unwrap_or_default()
}

/// Adds Ctrl+Alt+Space (toggle) and Ctrl+Alt+R (region) as GNOME custom shortcuts that run this app with
/// --toggle / --region (the running instance picks them up).
pub fn add_gnome_shortcuts() -> Result<(), String> {
    let exe = exe_for_login();
    let base = "/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings";
    let gs = |args: &[&str]| -> Result<String, String> {
        let o = std::process::Command::new("gsettings").args(args).output().map_err(|e| e.to_string())?;
        if !o.status.success() {
            return Err(String::from_utf8_lossy(&o.stderr).trim().to_string());
        }
        Ok(String::from_utf8_lossy(&o.stdout).trim().to_string())
    };
    let list_key = ["org.gnome.settings-daemon.plugins.media-keys", "custom-keybindings"];
    let cur = gs(&["get", list_key[0], list_key[1]])?;
    let mut paths: Vec<String> = cur
        .trim_start_matches("@as ")
        .trim_matches(|c| c == '[' || c == ']')
        .split(',')
        .map(|s| s.trim().trim_matches('\'').to_string())
        .filter(|s| !s.is_empty())
        .collect();
    for (id, name, arg, binding) in [
        ("prominence-toggle", "Prominence: chat", "--toggle", "<Control><Alt>space"),
        ("prominence-region", "Prominence: region capture", "--region", "<Control><Alt>r"),
    ] {
        let path = format!("{base}/{id}/");
        let schema = format!("org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:{path}");
        gs(&["set", &schema, "name", name])?;
        gs(&["set", &schema, "command", &format!("\"{exe}\" {arg}")])?;
        gs(&["set", &schema, "binding", binding])?;
        if !paths.contains(&path) {
            paths.push(path);
        }
    }
    let v = format!("[{}]", paths.iter().map(|p| format!("'{p}'")).collect::<Vec<_>>().join(", "));
    gs(&["set", list_key[0], list_key[1], &v])?;
    Ok(())
}

pub fn gnome_shortcuts_present() -> bool {
    std::process::Command::new("gsettings")
        .args(["get", "org.gnome.settings-daemon.plugins.media-keys", "custom-keybindings"])
        .output()
        .map(|o| String::from_utf8_lossy(&o.stdout).contains("prominence-toggle"))
        .unwrap_or(false)
}
