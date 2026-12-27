use crate::models::HubbleImage;
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::{Path, PathBuf};

/// A wallpaper the user saved. The file lives in the favorites folder, which the cache pruner never touches.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct FavoriteWallpaper {
    pub image: HubbleImage,
    pub file_name: String,
    pub content_hash: Option<String>,
    pub saved_at_epoch_secs: u64,
}

/// What the gallery needs to draw one tile.
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct FavoriteView {
    pub id: String,
    pub image: HubbleImage,
    pub saved_at_epoch_secs: u64,
    pub thumbnail_data_url: Option<String>,
}

#[derive(Debug, Clone)]
pub struct FavoritesLibrary {
    pub directory: PathBuf,
}

impl FavoritesLibrary {
    pub fn new(directory: PathBuf) -> Self {
        Self { directory }
    }

    pub fn default_directory() -> PathBuf {
        dirs::data_local_dir()
            .or_else(dirs::data_dir)
            .unwrap_or_else(std::env::temp_dir)
            .join("SpaceWallpapers")
            .join("Favorites")
    }

    fn index_path(&self) -> PathBuf {
        self.directory.join("favorites.json")
    }

    pub fn file_path(&self, favorite: &FavoriteWallpaper) -> PathBuf {
        self.directory.join(&favorite.file_name)
    }

    fn thumbnail_path(&self, favorite: &FavoriteWallpaper) -> PathBuf {
        self.directory
            .join("thumbs")
            .join(format!("{}.jpg", sanitize_component(&favorite.image.id)))
    }

    /// Loads the saved list, newest first, dropping entries whose file was deleted outside the app.
    pub fn load(&self) -> Vec<FavoriteWallpaper> {
        let Ok(raw) = fs::read_to_string(self.index_path()) else {
            return Vec::new();
        };
        let entries: Vec<FavoriteWallpaper> = serde_json::from_str(&raw).unwrap_or_default();
        entries
            .into_iter()
            .filter(|f| self.file_path(f).exists())
            .collect()
    }

    pub fn save(&self, favorites: &[FavoriteWallpaper]) -> Result<(), String> {
        fs::create_dir_all(&self.directory).map_err(|e| e.to_string())?;
        let json = serde_json::to_string_pretty(favorites).map_err(|e| e.to_string())?;
        let tmp = self.directory.join("favorites.json.tmp");
        fs::write(&tmp, json).map_err(|e| e.to_string())?;
        fs::rename(&tmp, self.index_path()).map_err(|e| e.to_string())
    }

    /// Copies a wallpaper file into the favorites folder and writes a small gallery thumbnail.
    pub fn add_file(
        &self,
        source: &Path,
        image: &HubbleImage,
        content_hash: Option<String>,
        saved_at_epoch_secs: u64,
    ) -> Result<FavoriteWallpaper, String> {
        if !source.exists() {
            return Err("The wallpaper file is missing.".to_string());
        }
        fs::create_dir_all(&self.directory).map_err(|e| e.to_string())?;
        let ext = extension_of(source);
        let file_name = format!("{}.{ext}", sanitize_component(&image.id));
        let destination = self.directory.join(&file_name);
        fs::copy(source, &destination).map_err(|e| e.to_string())?;

        let favorite = FavoriteWallpaper {
            image: image.clone(),
            file_name,
            content_hash,
            saved_at_epoch_secs,
        };
        self.write_thumbnail(&favorite);
        Ok(favorite)
    }

    pub fn remove_files(&self, favorite: &FavoriteWallpaper) {
        let _ = fs::remove_file(self.file_path(favorite));
        let _ = fs::remove_file(self.thumbnail_path(favorite));
    }

    /// Returns a base64 thumbnail, regenerating it if the cached one is missing.
    pub fn thumbnail_data_url(&self, favorite: &FavoriteWallpaper) -> Option<String> {
        let thumb_path = self.thumbnail_path(favorite);
        if !thumb_path.exists() {
            self.write_thumbnail(favorite);
        }
        let bytes = fs::read(&thumb_path).ok()?;
        Some(format!(
            "data:image/jpeg;base64,{}",
            crate::cache::encode_base64(&bytes)
        ))
    }

    fn write_thumbnail(&self, favorite: &FavoriteWallpaper) {
        let thumb_path = self.thumbnail_path(favorite);
        if let Some(parent) = thumb_path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        let Ok(reader) = image::ImageReader::open(self.file_path(favorite))
            .and_then(|r| r.with_guessed_format())
        else {
            return;
        };
        let Ok(decoded) = reader.decode() else {
            return;
        };
        let thumb = decoded
            .resize(640, 400, image::imageops::FilterType::Triangle)
            .to_rgb8();
        let _ = thumb.save_with_format(&thumb_path, image::ImageFormat::Jpeg);
    }
}

/// Copies a wallpaper into `directory` under a readable name such as
/// "Pillars of Creation (heic1501a).jpg", adding " 2", " 3"… instead of overwriting.
pub fn export_copy(source: &Path, image: &HubbleImage, directory: &Path) -> Result<PathBuf, String> {
    if !source.exists() {
        return Err("The wallpaper file is missing.".to_string());
    }
    fs::create_dir_all(directory).map_err(|e| e.to_string())?;
    let ext = extension_of(source);
    let base = export_base_name(image);

    let mut candidate = directory.join(format!("{base}.{ext}"));
    let mut counter = 2;
    while candidate.exists() {
        candidate = directory.join(format!("{base} {counter}.{ext}"));
        counter += 1;
    }
    fs::copy(source, &candidate).map_err(|e| e.to_string())?;
    Ok(candidate)
}

pub fn default_downloads_directory() -> PathBuf {
    dirs::download_dir()
        .or_else(|| dirs::home_dir().map(|h| h.join("Downloads")))
        .unwrap_or_else(std::env::temp_dir)
}

pub fn export_base_name(image: &HubbleImage) -> String {
    let cleaned: String = image
        .title
        .chars()
        .map(|c| {
            if matches!(c, '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|') || c.is_control() {
                ' '
            } else {
                c
            }
        })
        .collect();
    let mut title = cleaned.split_whitespace().collect::<Vec<_>>().join(" ");
    if title.chars().count() > 80 {
        title = title.chars().take(80).collect::<String>().trim_end().to_string();
    }
    // Windows rejects names ending in a dot or space.
    let title = title.trim_end_matches(['.', ' ']).to_string();
    let id = sanitize_component(&image.id);
    if title.is_empty() {
        format!("Hubble {id}")
    } else {
        format!("{title} ({id})")
    }
}

fn extension_of(path: &Path) -> String {
    path.extension()
        .and_then(|e| e.to_str())
        .filter(|e| !e.is_empty())
        .map(|e| e.to_ascii_lowercase())
        .unwrap_or_else(|| "jpg".to_string())
}

fn sanitize_component(raw: &str) -> String {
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

#[cfg(test)]
mod tests {
    use super::*;
    use image::{ImageBuffer, Rgb};

    fn sample_image(id: &str, title: &str) -> HubbleImage {
        HubbleImage {
            id: id.to_string(),
            title: title.to_string(),
            credit: "ESA/Hubble & NASA".to_string(),
            date_captured: Some("2015".to_string()),
            image_url: format!("https://cdn.esahubble.org/archives/images/large/{id}.jpg"),
            fallback_image_url: None,
            details_url: format!("https://esahubble.org/images/{id}/"),
            width: Some(1920),
            height: Some(1080),
            summary: None,
            objects: Vec::new(),
            object_type: None,
            constellation: None,
            categories: Vec::new(),
        }
    }

    #[test]
    fn add_load_thumbnail_export_and_remove() {
        let dir = tempfile::tempdir().unwrap();
        let src = dir.path().join("src.jpg");
        ImageBuffer::from_fn(1920, 1080, |x, y| Rgb([(x % 256) as u8, (y % 256) as u8, 90]))
            .save_with_format(&src, image::ImageFormat::Jpeg)
            .unwrap();

        let lib = FavoritesLibrary::new(dir.path().join("favorites"));
        let image = sample_image("heic1501a", "Pillars of Creation: Eagle/Nebula.");
        let fav = lib.add_file(&src, &image, Some("abc".into()), 42).unwrap();
        lib.save(std::slice::from_ref(&fav)).unwrap();

        assert_eq!(lib.load(), vec![fav.clone()]);
        assert!(lib.thumbnail_data_url(&fav).unwrap().starts_with("data:image/jpeg;base64,"));

        let downloads = dir.path().join("downloads");
        let first = export_copy(&lib.file_path(&fav), &image, &downloads).unwrap();
        let second = export_copy(&lib.file_path(&fav), &image, &downloads).unwrap();
        assert_eq!(
            first.file_name().unwrap().to_string_lossy(),
            "Pillars of Creation Eagle Nebula (heic1501a).jpg"
        );
        assert_eq!(
            second.file_name().unwrap().to_string_lossy(),
            "Pillars of Creation Eagle Nebula (heic1501a) 2.jpg"
        );

        lib.remove_files(&fav);
        assert!(lib.load().is_empty());
    }
}
