//! Screen capture. Windows: xcap grabs the monitor; X11: GetImage on the root window (x11rb). Either way (our own windows are excluded from capture on Windows,
//! hidden first on X11) and the region is picked on a frozen copy in the selector window. Wayland: the desktop's
//! screenshot portal (GNOME shows its own region picker in interactive mode), since clients can't read the screen.

use std::io::Cursor;
use image::{codecs::jpeg::JpegEncoder, ImageFormat, RgbaImage};

pub struct Shot {
    pub img: RgbaImage,
    pub jpeg: Vec<u8>,
}

pub fn is_wayland() -> bool {
    cfg!(target_os = "linux")
        && (std::env::var("PROM_WAYLAND").is_ok()
            || std::env::var("XDG_SESSION_TYPE").map(|s| s == "wayland").unwrap_or(false)
            || std::env::var_os("WAYLAND_DISPLAY").is_some())
}

/// The whole monitor containing physical point (x, y); `rect` is that monitor's physical rect (x, y, w, h).
#[cfg(windows)]
pub fn grab_monitor(x: i32, y: i32, _rect: (i32, i32, u32, u32)) -> Result<RgbaImage, String> {
    let m = match xcap::Monitor::from_point(x, y) {
        Ok(m) => m,
        Err(_) => xcap::Monitor::all().map_err(|e| e.to_string())?.into_iter().next().ok_or("no monitor")?,
    };
    m.capture_image().map_err(|e| format!("capture failed: {e}"))
}

#[cfg(target_os = "linux")]
pub fn grab_monitor(_x: i32, _y: i32, rect: (i32, i32, u32, u32)) -> Result<RgbaImage, String> {
    use x11rb::connection::Connection;
    use x11rb::protocol::xproto::{ConnectionExt, ImageFormat as XFormat};
    let (conn, n) = x11rb::connect(None).map_err(|e| format!("no X display: {e}"))?;
    let root = conn.setup().roots[n].root;
    let (x, y, w, h) = rect;
    let reply = conn
        .get_image(XFormat::Z_PIXMAP, root, x as i16, y as i16, w as u16, h as u16, !0)
        .map_err(|e| e.to_string())?
        .reply()
        .map_err(|e| format!("capture failed: {e}"))?;
    let data = reply.data;
    if data.len() < (w * h * 4) as usize {
        return Err(format!("unexpected X image format (depth {})", reply.depth));
    }
    let mut rgba = Vec::with_capacity((w * h * 4) as usize);
    for px in data.chunks_exact(4).take((w * h) as usize) {
        rgba.extend_from_slice(&[px[2], px[1], px[0], 255]); // BGRX -> RGBA
    }
    RgbaImage::from_raw(w, h, rgba).ok_or_else(|| "bad capture size".to_string())
}

#[cfg(not(any(windows, target_os = "linux")))]
pub fn grab_monitor(_x: i32, _y: i32, _rect: (i32, i32, u32, u32)) -> Result<RgbaImage, String> {
    Err("screen capture isn't supported on this OS".into())
}

pub fn png(img: &RgbaImage) -> Result<Vec<u8>, String> {
    let mut out = Vec::new();
    img.write_to(&mut Cursor::new(&mut out), ImageFormat::Png).map_err(|e| e.to_string())?;
    Ok(out)
}

/// A JPEG of the frozen screen for the selector's backdrop (fast to encode and to load).
pub fn preview(img: &RgbaImage) -> Vec<u8> {
    let rgb = image::DynamicImage::ImageRgba8(img.clone()).to_rgb8();
    let mut out = Vec::new();
    let _ = JpegEncoder::new_with_quality(&mut out, 88).encode_image(&rgb);
    out
}

/// Crop a rectangle given in the selector's CSS pixels (viewport `vw` x `vh`).
pub fn crop(img: &RgbaImage, x: f64, y: f64, w: f64, h: f64, vw: f64, vh: f64) -> Result<RgbaImage, String> {
    let (sx, sy) = (img.width() as f64 / vw.max(1.0), img.height() as f64 / vh.max(1.0));
    let x0 = (x * sx).round().clamp(0.0, img.width() as f64 - 1.0) as u32;
    let y0 = (y * sy).round().clamp(0.0, img.height() as f64 - 1.0) as u32;
    let cw = ((w * sx).round() as u32).clamp(1, img.width() - x0);
    let ch = ((h * sy).round() as u32).clamp(1, img.height() - y0);
    Ok(image::imageops::crop_imm(img, x0, y0, cw, ch).to_image())
}

pub fn dims(png: &[u8]) -> (u32, u32) {
    // IHDR width/height at bytes 16..24
    if png.len() > 24 {
        let w = u32::from_be_bytes([png[16], png[17], png[18], png[19]]);
        let h = u32::from_be_bytes([png[20], png[21], png[22], png[23]]);
        return (w, h);
    }
    (0, 0)
}

/// Screenshot through xdg-desktop-portal. `interactive`: the desktop's own picker (region/window/screen).
#[cfg(target_os = "linux")]
pub async fn portal(interactive: bool) -> Result<Vec<u8>, String> {
    use ashpd::desktop::screenshot::Screenshot;
    let resp = Screenshot::request()
        .interactive(interactive)
        .modal(true)
        .send()
        .await
        .map_err(|e| format!("screenshot portal unavailable: {e}"))?
        .response()
        .map_err(|e| match e {
            ashpd::Error::Response(ashpd::desktop::ResponseError::Cancelled) => "cancelled".to_string(),
            e => format!("screenshot refused: {e}"),
        })?;
    let path = resp.uri().to_file_path().map_err(|_| "portal gave a non-file uri".to_string())?;
    let data = std::fs::read(&path).map_err(|e| e.to_string())?;
    // the portal leaves the file in ~/Pictures (GNOME); it was only for us
    let fresh = std::fs::metadata(&path)
        .and_then(|m| m.modified())
        .map(|t| t.elapsed().map(|d| d.as_secs() < 120).unwrap_or(false))
        .unwrap_or(false);
    let name = path.file_name().map(|n| n.to_string_lossy().to_lowercase()).unwrap_or_default();
    if fresh && name.starts_with("screenshot") {
        let _ = std::fs::remove_file(&path);
    }
    if data.starts_with(&[0x89, b'P', b'N', b'G']) {
        return Ok(data);
    }
    let img = image::load_from_memory(&data).map_err(|e| e.to_string())?.to_rgba8();
    png(&img)
}

#[cfg(not(target_os = "linux"))]
pub async fn portal(_interactive: bool) -> Result<Vec<u8>, String> {
    Err("no screenshot portal on this OS".into())
}
