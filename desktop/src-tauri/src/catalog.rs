use crate::models::HubbleImage;
use reqwest::Client;
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::PathBuf;
use std::time::Duration;

const DEFAULT_BASE_URL: &str = "https://spacewall.app";

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct CatalogCategory {
    pub name: String,
    pub count: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct CatalogWallpaper {
    pub id: String,
    pub title: String,
    pub description: Option<String>,
    #[serde(default = "default_credit")]
    pub credit: String,
    pub year: Option<String>,
    pub release_date: Option<String>,
    pub width: Option<u32>,
    pub height: Option<u32>,
    pub orig_width: Option<u32>,
    pub orig_height: Option<u32>,
    #[serde(default)]
    pub objects: Vec<String>,
    pub object_type: Option<String>,
    pub constellation: Option<String>,
    #[serde(default)]
    pub categories: Vec<String>,
    pub thumb_url: Option<String>,
    pub src: Option<String>,
    pub image_url: Option<String>,
    pub fallback_image_url: Option<String>,
    pub full_url: Option<String>,
    pub details_url: Option<String>,
    pub snippet: Option<String>,
}

fn default_credit() -> String {
    "ESA/Hubble & NASA".to_string()
}

impl CatalogWallpaper {
    pub fn to_hubble_image(&self) -> HubbleImage {
        let image_url = self
            .image_url
            .clone()
            .or_else(|| self.full_url.clone())
            .or_else(|| self.src.clone())
            .unwrap_or_else(|| {
                format!(
                    "https://cdn.esahubble.org/archives/images/large/{}.jpg",
                    self.id
                )
            });
        let fallback_image_url = self
            .fallback_image_url
            .clone()
            .or_else(|| self.src.clone())
            .or_else(|| {
                Some(format!(
                    "https://cdn.esahubble.org/archives/images/wallpaper5/{}.jpg",
                    self.id
                ))
            });
        let details_url = self
            .details_url
            .clone()
            .unwrap_or_else(|| format!("https://esahubble.org/images/{}/", self.id));

        HubbleImage {
            id: self.id.clone(),
            title: self.title.clone(),
            credit: self.credit.clone(),
            date_captured: self.year.clone(),
            image_url,
            fallback_image_url,
            details_url,
            width: self.width,
            height: self.height,
            summary: self.description.clone(),
            objects: self.objects.clone(),
            object_type: self.object_type.clone(),
            constellation: self.constellation.clone(),
            categories: self.categories.clone(),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WallpaperCatalog {
    pub version: u32,
    pub generated_at: String,
    pub count: usize,
    #[serde(default)]
    pub categories: Vec<CatalogCategory>,
    #[serde(default)]
    pub wallpapers: Vec<CatalogWallpaper>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WallpaperSearchResponse {
    pub query: String,
    pub category: Option<String>,
    pub provider: String,
    pub latency_ms: Option<u64>,
    pub no_match: Option<bool>,
    pub total: usize,
    #[serde(default)]
    pub results: Vec<CatalogWallpaper>,
}

pub fn is_safe_archive_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 48
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}

pub fn extract_deep_link_wallpaper_id(raw: &str) -> Option<String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }

    // Handle spacewall://w/<id>, spacewall://wallpaper/<id>, https://spacewall.app/w/<id>, https://esahubble.org/images/<id>/
    let lower = trimmed.to_ascii_lowercase();
    let candidate = if lower.starts_with("spacewall://") {
        let rest = &trimmed["spacewall://".len()..];
        let path_part = rest.split(['?', '#']).next().unwrap_or("");
        let segments: Vec<&str> = path_part.split('/').filter(|s| !s.is_empty()).collect();
        match segments.as_slice() {
            [first, second, ..]
                if first.eq_ignore_ascii_case("w") || first.eq_ignore_ascii_case("wallpaper") =>
            {
                Some(*second)
            }
            [only] => Some(*only),
            _ => None,
        }
    } else if lower.starts_with("https://spacewall.app/w/")
        || lower.starts_with("http://spacewall.app/w/")
        || lower.starts_with("https://www.spacewall.app/w/")
    {
        let idx = lower.find("/w/")?;
        let rest = &trimmed[idx + 3..];
        rest.split(['/', '?', '#']).next()
    } else if lower.starts_with("https://esahubble.org/images/")
        || lower.starts_with("http://esahubble.org/images/")
        || lower.starts_with("https://www.esahubble.org/images/")
    {
        let idx = lower.find("/images/")?;
        let rest = &trimmed[idx + 8..];
        rest.split(['/', '?', '#']).next()
    } else {
        None
    };

    candidate
        .filter(|id| is_safe_archive_id(id))
        .map(|id| id.to_string())
}

pub fn extract_direct_id(raw: &str) -> Option<String> {
    if let Some(from_url) = extract_deep_link_wallpaper_id(raw) {
        return Some(from_url);
    }
    let trimmed = raw.trim();
    let lower = trimmed.to_ascii_lowercase();
    let prefixes = [
        "heic",
        "potw",
        "potm",
        "opo",
        "ann",
        "stsci-h-p",
        "hubble",
    ];
    if prefixes.iter().any(|p| lower.starts_with(p))
        && trimmed.len() >= 6
        && is_safe_archive_id(trimmed)
    {
        return Some(trimmed.to_string());
    }
    None
}

#[derive(Clone)]
pub struct CatalogClient {
    http: Client,
    base_url: String,
    cache_dir: PathBuf,
}

impl CatalogClient {
    pub fn new() -> Self {
        let cache_dir = dirs::config_dir()
            .unwrap_or_else(std::env::temp_dir)
            .join("SpaceWallpapers");
        let http = Client::builder()
            .user_agent("SpaceWallpapers/1.4 (Desktop)")
            .timeout(Duration::from_secs(15))
            .build()
            .expect("HTTP client");
        Self {
            http,
            base_url: DEFAULT_BASE_URL.to_string(),
            cache_dir,
        }
    }

    fn catalog_path(&self) -> PathBuf {
        self.cache_dir.join("catalog.json")
    }

    fn etag_path(&self) -> PathBuf {
        self.cache_dir.join("catalog.etag")
    }

    pub fn load_cached(&self) -> Option<WallpaperCatalog> {
        let raw = fs::read_to_string(self.catalog_path()).ok()?;
        serde_json::from_str(&raw).ok()
    }

    pub fn find_cached_by_id(&self, id: &str) -> Option<CatalogWallpaper> {
        let catalog = self.load_cached()?;
        catalog
            .wallpapers
            .into_iter()
            .find(|w| w.id.eq_ignore_ascii_case(id))
    }

    pub async fn fetch_catalog(&self, force_refresh: bool) -> Result<WallpaperCatalog, String> {
        let cached = self.load_cached();
        let etag = if force_refresh {
            None
        } else {
            fs::read_to_string(self.etag_path())
                .ok()
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty())
        };

        let url = format!("{}/api/catalog.json", self.base_url);
        let mut req = self.http.get(&url);
        if let Some(tag) = etag {
            req = req.header("If-None-Match", tag);
        }

        match req.send().await {
            Ok(res) if res.status().as_u16() == 304 => {
                if let Some(c) = cached {
                    return Ok(c);
                }
                Err("Catalog cache missing after 304".to_string())
            }
            Ok(res) if res.status().is_success() => {
                let new_etag = res
                    .headers()
                    .get("etag")
                    .and_then(|v| v.to_str().ok())
                    .map(|s| s.to_string());
                let body = res.text().await.map_err(|e| e.to_string())?;
                let parsed: WallpaperCatalog =
                    serde_json::from_str(&body).map_err(|e| e.to_string())?;
                let _ = fs::create_dir_all(&self.cache_dir);
                let _ = fs::write(self.catalog_path(), &body);
                if let Some(tag) = new_etag {
                    let _ = fs::write(self.etag_path(), tag);
                }
                Ok(parsed)
            }
            Ok(res) => {
                if let Some(c) = cached {
                    return Ok(c);
                }
                Err(format!("Catalog request returned HTTP {}", res.status().as_u16()))
            }
            Err(err) => {
                if let Some(c) = cached {
                    return Ok(c);
                }
                Err(err.to_string())
            }
        }
    }

    pub async fn search_remote(
        &self,
        query: &str,
        category: Option<&str>,
        limit: usize,
    ) -> Result<WallpaperSearchResponse, String> {
        let url = format!("{}/api/search", self.base_url);
        let clamped_limit = limit.clamp(1, 48).to_string();
        let mut params: Vec<(&str, String)> = vec![
            ("q", query.to_string()),
            ("limit", clamped_limit),
        ];
        if let Some(cat) = category.filter(|c| !c.trim().is_empty()) {
            params.push(("category", cat.to_string()));
        }

        let res = self
            .http
            .get(&url)
            .query(&params)
            .timeout(Duration::from_secs(8))
            .send()
            .await
            .map_err(|e| e.to_string())?;

        if !res.status().is_success() {
            return Err(format!("Search returned HTTP {}", res.status().as_u16()));
        }

        let body = res.text().await.map_err(|e| e.to_string())?;
        serde_json::from_str(&body).map_err(|e| e.to_string())
    }
}

pub fn search_locally(
    wallpapers: &[CatalogWallpaper],
    query: &str,
    category: Option<&str>,
    limit: usize,
) -> Vec<CatalogWallpaper> {
    let cat_lower = category
        .map(|c| c.trim().to_ascii_lowercase())
        .unwrap_or_default();
    let filtered: Vec<&CatalogWallpaper> = wallpapers
        .iter()
        .filter(|w| {
            cat_lower.is_empty()
                || w.categories
                    .iter()
                    .any(|c| c.to_ascii_lowercase() == cat_lower)
        })
        .collect();

    let trimmed = query.trim();
    if trimmed.is_empty() {
        return filtered.into_iter().take(limit).cloned().collect();
    }

    let lower = trimmed.to_ascii_lowercase();
    let direct_id = extract_direct_id(trimmed).map(|s| s.to_ascii_lowercase());
    let tokens: Vec<&str> = lower
        .split_whitespace()
        .filter(|t| t.len() >= 2 || t.chars().all(|c| c.is_ascii_digit()))
        .collect();
    let active_tokens: Vec<&str> = if tokens.is_empty() {
        vec![lower.as_str()]
    } else {
        tokens
    };

    let mut scored: Vec<(i32, &CatalogWallpaper)> = Vec::new();
    for item in filtered {
        let id_l = item.id.to_ascii_lowercase();
        if let Some(ref did) = direct_id {
            if id_l == *did {
                scored.push((1000, item));
                continue;
            }
        }
        let title_l = item.title.to_ascii_lowercase();
        let objs_l = item.objects.join(" ").to_ascii_lowercase();
        let cats_l = item.categories.join(" ").to_ascii_lowercase();
        let const_l = item
            .constellation
            .as_deref()
            .unwrap_or("")
            .to_ascii_lowercase();
        let type_l = item
            .object_type
            .as_deref()
            .unwrap_or("")
            .to_ascii_lowercase();
        let desc_l = item
            .description
            .as_deref()
            .unwrap_or("")
            .to_ascii_lowercase();
        let year_l = item.year.as_deref().unwrap_or("").to_ascii_lowercase();

        let mut score = 0;
        if id_l == lower {
            score += 1000;
        }
        if title_l == lower {
            score += 500;
        } else if title_l.contains(&lower) {
            score += 220;
        }
        if objs_l.contains(&lower) {
            score += 260;
        }
        if const_l == lower {
            score += 180;
        }
        if cats_l.contains(&lower) {
            score += 140;
        }
        if desc_l.contains(&lower) {
            score += 90;
        }

        let mut matched = 0usize;
        for tok in &active_tokens {
            let mut ts = 0;
            if id_l.contains(tok) {
                ts = ts.max(90);
            }
            if objs_l.contains(tok) {
                ts = ts.max(85);
            }
            if title_l.contains(tok) {
                ts = ts.max(75);
            }
            if const_l.contains(tok) {
                ts = ts.max(60);
            }
            if cats_l.contains(tok) {
                ts = ts.max(55);
            }
            if type_l.contains(tok) {
                ts = ts.max(45);
            }
            if year_l == *tok {
                ts = ts.max(40);
            }
            if desc_l.contains(tok) {
                ts = ts.max(28);
            }
            if ts > 0 {
                matched += 1;
                score += ts;
            }
        }

        if matched > 0 && score > 0 {
            if active_tokens.len() > 1 && matched == active_tokens.len() {
                score += 80;
            }
            scored.push((score, item));
        }
    }

    scored.sort_by(|a, b| {
        b.0.cmp(&a.0).then_with(|| {
            let ap = a.1.width.unwrap_or(0) as u64 * a.1.height.unwrap_or(0) as u64;
            let bp = b.1.width.unwrap_or(0) as u64 * b.1.height.unwrap_or(0) as u64;
            bp.cmp(&ap)
        })
    });

    scored
        .into_iter()
        .take(limit)
        .map(|(_, item)| item.clone())
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_deep_link_urls() {
        assert_eq!(
            extract_deep_link_wallpaper_id("spacewall://w/heic2007a"),
            Some("heic2007a".to_string())
        );
        assert_eq!(
            extract_deep_link_wallpaper_id("spacewall://wallpaper/heic1501a?utm_source=x"),
            Some("heic1501a".to_string())
        );
        assert_eq!(
            extract_deep_link_wallpaper_id("https://spacewall.app/w/heic2007a?utm_source=x"),
            Some("heic2007a".to_string())
        );
        assert_eq!(
            extract_deep_link_wallpaper_id("https://esahubble.org/images/potw2115a/"),
            Some("potw2115a".to_string())
        );
        assert_eq!(extract_deep_link_wallpaper_id("spacewall://w/bad/../../id"), Some("bad".to_string()));
        assert_eq!(extract_deep_link_wallpaper_id("https://example.com/w/heic2007a"), None);
    }

    #[test]
    fn extracts_direct_ids_and_searches_locally() {
        assert_eq!(extract_direct_id("heic2007a"), Some("heic2007a".to_string()));
        assert_eq!(extract_direct_id("random words"), None);

        let sample = vec![CatalogWallpaper {
            id: "heic2007a".to_string(),
            title: "Tapestry of Blazing Starbirth".to_string(),
            description: Some("Giant nebula NGC 2014 in Dorado".to_string()),
            credit: "NASA, ESA, and STScI".to_string(),
            year: Some("2020".to_string()),
            release_date: Some("24 April 2020".to_string()),
            width: Some(4000),
            height: Some(2748),
            orig_width: Some(17043),
            orig_height: Some(11710),
            objects: vec!["NGC 2014".to_string(), "NGC 2020".to_string()],
            object_type: Some("Local Universe : Nebula".to_string()),
            constellation: Some("Dorado".to_string()),
            categories: vec!["Anniversary".to_string(), "Nebulae".to_string()],
            thumb_url: None,
            src: None,
            image_url: None,
            fallback_image_url: None,
            full_url: None,
            details_url: None,
            snippet: None,
        }];

        assert_eq!(search_locally(&sample, "NGC 2014", None, 10).len(), 1);
        assert_eq!(search_locally(&sample, "starbirth", Some("Nebulae"), 10).len(), 1);
        assert_eq!(search_locally(&sample, "starbirth", Some("Galaxies"), 10).len(), 0);
    }
}
