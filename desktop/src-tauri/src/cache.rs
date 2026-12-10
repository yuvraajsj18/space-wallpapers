pub use base64_mini::encode_base64;
use image::ImageReader;
use sha2::{Digest, Sha256};
use std::collections::HashSet;
use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::time::SystemTime;
use thiserror::Error;
use uuid::Uuid;

pub const MIN_WIDTH: u32 = 1920;
pub const MIN_HEIGHT: u32 = 1080;
pub const MIN_ASPECT: f64 = 1.1;
pub const MAX_ASPECT: f64 = 2.6;

#[derive(Debug, Error)]
pub enum CacheError {
    #[error("Downloaded file was not a valid or complete image: {0}")]
    InvalidImage(String),
    #[error("Image resolution ({0}×{1}) is below the 1920×1080 wallpaper threshold")]
    TooSmall(u32, u32),
    #[error("Image aspect ratio ({0}×{1}) is not suitable for a widescreen desktop")]
    BadAspect(u32, u32),
    #[error("Cache file I/O error: {0}")]
    Io(#[from] std::io::Error),
}

#[derive(Debug, Clone)]
pub struct SavedWallpaper {
    pub file_path: PathBuf,
    pub width: u32,
    pub height: u32,
    pub content_hash: String,
    pub preview_data_url: Option<String>,
}

#[derive(Debug, Clone)]
pub struct WallpaperCache {
    pub directory: PathBuf,
}

impl WallpaperCache {
    pub fn new(directory: PathBuf) -> Self {
        Self { directory }
    }

    pub fn default_directory() -> PathBuf {
        dirs::data_local_dir()
            .or_else(dirs::cache_dir)
            .unwrap_or_else(std::env::temp_dir)
            .join("SpaceWallpapers")
            .join("Wallpapers")
    }

    /// Fully decodes the downloaded file to prove bitstream completeness (catching truncated JPEGs/PNGs),
    /// verifies HD widescreen dimensions, computes SHA-256, and stores under a unique filename.
    pub fn save_validated_image(&self, source_path: &Path, image_id: &str) -> Result<SavedWallpaper, CacheError> {
        let reader = ImageReader::open(source_path)
            .map_err(|e| CacheError::InvalidImage(e.to_string()))?
            .with_guessed_format()
            .map_err(|e| CacheError::InvalidImage(e.to_string()))?;

        let format = reader.format();
        let (width, height) = reader
            .into_dimensions()
            .map_err(|e| CacheError::InvalidImage(e.to_string()))?;

        if width < MIN_WIDTH || height < MIN_HEIGHT {
            return Err(CacheError::TooSmall(width, height));
        }

        let aspect = width as f64 / height as f64;
        if !(MIN_ASPECT..=MAX_ASPECT).contains(&aspect) {
            return Err(CacheError::BadAspect(width, height));
        }

        // Strict bitstream completeness check (catches truncated JPEGs even with a fake trailing EOI marker).
        let content_hash = if format == Some(image::ImageFormat::Jpeg) {
            let bytes = fs::read(source_path)?;
            crate::jpeg_validator::validate_jpeg_bytes(&bytes)?;
            format!("{:x}", Sha256::digest(&bytes))
        } else {
            sha256_file(source_path)?
        };
        let decoded = ImageReader::open(source_path)
            .map_err(|e| CacheError::InvalidImage(e.to_string()))?
            .with_guessed_format()
            .map_err(|e| CacheError::InvalidImage(e.to_string()))?
            .decode()
            .map_err(|e| CacheError::InvalidImage(e.to_string()))?;

        let preview_data_url = encode_preview_data_url(&decoded);

        let ext = match format {
            Some(image::ImageFormat::Png) => "png",
            Some(image::ImageFormat::WebP) => "webp",
            _ => "jpg",
        };
        let safe_id = sanitize_id(image_id);
        let suffix = &Uuid::new_v4().simple().to_string()[..8];
        let filename = format!("{safe_id}-{suffix}.{ext}");

        fs::create_dir_all(&self.directory)?;
        let destination = self.directory.join(filename);
        fs::copy(source_path, &destination)?;

        Ok(SavedWallpaper {
            file_path: destination,
            width,
            height,
            content_hash,
            preview_data_url,
        })
    }

    /// Copies an already-validated file (such as a favorite) into the cache under a fresh unique name,
    /// so the applied wallpaper never points at a file the user can delete from Favorites.
    pub fn import_validated_file(&self, source_path: &Path, image_id: &str) -> Result<PathBuf, CacheError> {
        fs::create_dir_all(&self.directory)?;
        let ext = source_path
            .extension()
            .and_then(|e| e.to_str())
            .filter(|e| !e.is_empty())
            .unwrap_or("jpg")
            .to_ascii_lowercase();
        let suffix = &Uuid::new_v4().simple().to_string()[..8];
        let destination = self
            .directory
            .join(format!("{}-{suffix}.{ext}", sanitize_id(image_id)));
        fs::copy(source_path, &destination)?;
        Ok(destination)
    }

    pub fn prune_old(&self, protected: &HashSet<PathBuf>, max_retained: usize) {
        let Ok(entries) = fs::read_dir(&self.directory) else {
            return;
        };

        let mut files: Vec<(PathBuf, SystemTime)> = entries
            .filter_map(|e| e.ok())
            .filter_map(|e| {
                let meta = e.metadata().ok()?;
                if !meta.is_file() {
                    return None;
                }
                let modified = meta.modified().unwrap_or(SystemTime::UNIX_EPOCH);
                Some((e.path(), modified))
            })
            .collect();

        files.sort_by(|a, b| b.1.cmp(&a.1));

        let mut retained = 0usize;
        for (path, _) in files {
            let is_protected = protected.contains(&path);
            if is_protected || retained < max_retained {
                retained += 1;
                continue;
            }
            let _ = fs::remove_file(path);
        }
    }

    /// Generates a small inline JPEG data URL for crisp UI preview without loading 20+ MB originals into the webview.
    pub fn make_preview_data_url(path: &Path) -> Option<String> {
        let img = ImageReader::open(path).ok()?.with_guessed_format().ok()?.decode().ok()?;
        encode_preview_data_url(&img)
    }
}

fn encode_preview_data_url(img: &image::DynamicImage) -> Option<String> {
    let thumb = img.resize(840, 520, image::imageops::FilterType::Triangle);
    let mut buf = Vec::new();
    let mut cursor = std::io::Cursor::new(&mut buf);
    thumb
        .write_to(&mut cursor, image::ImageFormat::Jpeg)
        .ok()?;
    Some(format!("data:image/jpeg;base64,{}", encode_base64(&buf)))
}

fn sha256_file(path: &Path) -> Result<String, std::io::Error> {
    let mut file = fs::File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = file.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Ok(format!("{:x}", hasher.finalize()))
}

fn sanitize_id(raw: &str) -> String {
    let cleaned: String = raw
        .chars()
        .take(48)
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '-' || c == '_' {
                c
            } else {
                '_'
            }
        })
        .collect();
    if cleaned.is_empty() {
        "hubble".to_string()
    } else {
        cleaned
    }
}

mod base64_mini {
    const TABLE: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

    pub fn encode_base64(input: &[u8]) -> String {
        let mut out = String::with_capacity(input.len().div_ceil(3) * 4);
        for chunk in input.chunks(3) {
            let b0 = chunk[0] as u32;
            let b1 = if chunk.len() > 1 { chunk[1] as u32 } else { 0 };
            let b2 = if chunk.len() > 2 { chunk[2] as u32 } else { 0 };
            let triple = (b0 << 16) | (b1 << 8) | b2;
            out.push(TABLE[((triple >> 18) & 0x3F) as usize] as char);
            out.push(TABLE[((triple >> 12) & 0x3F) as usize] as char);
            if chunk.len() > 1 {
                out.push(TABLE[((triple >> 6) & 0x3F) as usize] as char);
            } else {
                out.push('=');
            }
            if chunk.len() > 2 {
                out.push(TABLE[(triple & 0x3F) as usize] as char);
            } else {
                out.push('=');
            }
        }
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::{ImageBuffer, Rgb};

    fn write_test_jpeg(path: &Path, w: u32, h: u32) {
        let img = ImageBuffer::from_fn(w, h, |x, y| {
            Rgb([(x % 256) as u8, (y % 256) as u8, ((x + y) % 256) as u8])
        });
        img.save_with_format(path, image::ImageFormat::Jpeg).unwrap();
    }

    #[test]
    fn saves_valid_unique_jpeg_and_rejects_truncated_and_undersized() {
        let dir = tempfile::tempdir().unwrap();
        let cache = WallpaperCache::new(dir.path().join("cache"));

        let valid_path = dir.path().join("valid.jpg");
        write_test_jpeg(&valid_path, 1920, 1080);

        let s1 = cache.save_validated_image(&valid_path, "heic1509a").unwrap();
        let s2 = cache.save_validated_image(&valid_path, "heic1509a").unwrap();
        assert_ne!(s1.file_path, s2.file_path);
        assert_eq!(s1.content_hash, s2.content_hash);
        assert_eq!(s1.width, 1920);
        assert_eq!(s1.height, 1080);

        // Truncated 25% JPEG with appended fake EOI must be rejected.
        let bytes = fs::read(&valid_path).unwrap();
        let mut trunc = bytes[..(bytes.len() / 4)].to_vec();
        trunc.extend_from_slice(&[0xFF, 0xD9]);
        let trunc_path = dir.path().join("trunc.jpg");
        fs::write(&trunc_path, trunc).unwrap();
        assert!(cache.save_validated_image(&trunc_path, "TRUNC").is_err());

        // Too small
        let small_path = dir.path().join("small.jpg");
        write_test_jpeg(&small_path, 1280, 720);
        assert!(cache.save_validated_image(&small_path, "SMALL").is_err());

        // Square (aspect 1.0 < 1.1)
        let sq_path = dir.path().join("square.jpg");
        write_test_jpeg(&sq_path, 2000, 2000);
        assert!(cache.save_validated_image(&sq_path, "SQ").is_err());
    }
}
