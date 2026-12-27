use crate::models::HubbleImage;
use futures_util::StreamExt;
use regex::Regex;
use reqwest::Client;
use std::collections::HashSet;
use std::path::PathBuf;
use std::sync::OnceLock;
use std::time::Duration;
use thiserror::Error;
use tokio::io::AsyncWriteExt;
use uuid::Uuid;

pub const MAX_CATALOG_PAGES: u32 = 25;
pub const MAX_DOWNLOAD_BYTES: u64 = 100 * 1024 * 1024;
const MIN_ORIG_WIDTH: u32 = 2000;
const MIN_ORIG_HEIGHT: u32 = 1200;
const MIN_ASPECT: f64 = 1.15;
const MAX_ASPECT: f64 = 2.6;
const MEGA_MOSAIC_WIDTH: u32 = 10_000;
const PUBLICATION_MAX_EDGE: f64 = 4000.0;

const EXCLUDED_TITLE_KEYWORDS: &[&str] = &[
    "artist",
    "illustration",
    "impression",
    "diagram",
    "infographic",
    "comparison",
    "collage",
    "annotated",
    "labeled",
    "compass",
    "poster",
    "webb",
    "jwst",
    "eso 2.2-m",
    "spitzer",
    "chandra",
    "herschel",
    "ground-based",
];

const EXCLUDED_CREDIT_SOURCES: &[&str] = &[
    "cfht",
    "canada-france-hawaii",
    "noao",
    "kpno",
    "kitt peak",
    "ctio",
    "cerro tololo",
    "subaru",
    "keck",
    "vlt",
    "very large telescope",
    "alma",
    "eso 2.2-m",
    "mpg/eso",
    "chandra",
    "spitzer",
    "herschel",
    "webb",
    "jwst",
    "digitized sky survey",
    "dss",
    "sdss",
    "sloan digital sky survey",
    "galex",
    "sofia",
    "gemini observatory",
    "ground-based",
];

#[derive(Debug, Error)]
pub enum HubbleError {
    #[error("Network error contacting ESA/Hubble archive: {0}")]
    Network(#[from] reqwest::Error),
    #[error("ESA/Hubble archive returned HTTP {0}")]
    HttpStatus(u16),
    #[error("No high-resolution Hubble telescope wallpapers matched on this page")]
    EmptyCatalog,
    #[error("Skipped oversized image ({:.1} MB)", *.0 as f64 / 1_048_576.0)]
    FileTooLarge(u64),
    #[error("Image download ended before all bytes were received")]
    IncompleteTransfer,
    #[error("Skipped image: {0}")]
    IneligibleImage(String),
    #[error("Temporary file I/O error: {0}")]
    Io(#[from] std::io::Error),
}

#[derive(Clone)]
pub struct HubbleClient {
    http: Client,
    max_download_bytes: u64,
}

impl HubbleClient {
    pub fn new() -> Self {
        let http = Client::builder()
            .user_agent("SpaceWallpapers/1.0 (Desktop)")
            .connect_timeout(Duration::from_secs(15))
            .timeout(Duration::from_secs(60))
            .build()
            .expect("failed to build reqwest client");
        Self {
            http,
            max_download_bytes: MAX_DOWNLOAD_BYTES,
        }
    }

    pub async fn fetch_catalog_page(
        &self,
        page: u32,
        target_aspect: f64,
    ) -> Result<Vec<HubbleImage>, HubbleError> {
        let page = page.max(1);
        let url = if page == 1 {
            "https://esahubble.org/images/archive/wallpapers/".to_string()
        } else {
            format!("https://esahubble.org/images/archive/wallpapers/page/{page}/")
        };

        let resp = self.http.get(&url).send().await?;
        let status = resp.status();
        if !status.is_success() {
            return Err(HubbleError::HttpStatus(status.as_u16()));
        }
        let html = resp.text().await?;
        Ok(parse_wallpaper_archive(&html, target_aspect))
    }

    pub async fn verify_and_enrich(
        &self,
        candidate: &HubbleImage,
    ) -> Result<HubbleImage, HubbleError> {
        let resp = self.http.get(&candidate.details_url).send().await?;
        let status = resp.status();
        if !status.is_success() {
            return Err(HubbleError::HttpStatus(status.as_u16()));
        }
        let html = resp.text().await?;
        parse_image_detail(&html, candidate)
    }

    pub async fn fetch_by_id(&self, id: &str) -> Result<HubbleImage, HubbleError> {
        let trimmed = id.trim();
        if !is_safe_archive_id(trimmed) {
            return Err(HubbleError::IneligibleImage("invalid archive ID".to_string()));
        }
        let details_url = format!("https://esahubble.org/images/{trimmed}/");
        let resp = self.http.get(&details_url).send().await?;
        let status = resp.status();
        if !status.is_success() {
            return Err(HubbleError::HttpStatus(status.as_u16()));
        }
        let html = resp.text().await?;
        parse_direct_image_detail(&html, trimmed)
    }

    pub async fn download_to_temp(&self, url: &str) -> Result<PathBuf, HubbleError> {
        let resp = self.http.get(url).send().await?;
        let status = resp.status();
        if !status.is_success() {
            return Err(HubbleError::HttpStatus(status.as_u16()));
        }

        let expected_len = resp.content_length();
        if let Some(len) = expected_len {
            if len > self.max_download_bytes {
                return Err(HubbleError::FileTooLarge(len));
            }
        }

        let temp_path = std::env::temp_dir().join(format!("hubble-dl-{}.tmp", Uuid::new_v4()));
        let mut file = tokio::fs::File::create(&temp_path).await?;
        let mut stream = resp.bytes_stream();
        let mut written: u64 = 0;

        while let Some(chunk_res) = stream.next().await {
            let chunk = match chunk_res {
                Ok(c) => c,
                Err(e) => {
                    let _ = tokio::fs::remove_file(&temp_path).await;
                    return Err(HubbleError::Network(e));
                }
            };
            written = written.saturating_add(chunk.len() as u64);
            if written > self.max_download_bytes {
                drop(file);
                let _ = tokio::fs::remove_file(&temp_path).await;
                return Err(HubbleError::FileTooLarge(written));
            }
            if let Err(e) = file.write_all(&chunk).await {
                drop(file);
                let _ = tokio::fs::remove_file(&temp_path).await;
                return Err(HubbleError::Io(e));
            }
        }

        file.flush().await?;
        drop(file);

        if let Some(len) = expected_len {
            if written != len {
                let _ = tokio::fs::remove_file(&temp_path).await;
                return Err(HubbleError::IncompleteTransfer);
            }
        }

        Ok(temp_path)
    }
}

pub fn parse_wallpaper_archive(html: &str, target_aspect: f64) -> Vec<HubbleImage> {
    static ARRAY_RE: OnceLock<Regex> = OnceLock::new();
    static BLOCK_RE: OnceLock<Regex> = OnceLock::new();

    let array_re = ARRAY_RE.get_or_init(|| Regex::new(r"(?s)var\s+images\s*=\s*(\[.*?\]);").unwrap());
    let block_re = BLOCK_RE.get_or_init(|| Regex::new(r"(?s)\{[^{}]*\}").unwrap());

    let Some(array_caps) = array_re.captures(html) else {
        return Vec::new();
    };
    let array_body = &array_caps[1];

    let mut results = Vec::new();
    let mut seen = HashSet::new();

    for m in block_re.find_iter(array_body) {
        let block = m.as_str();
        let (Some(raw_id), Some(raw_title), Some(orig_w), Some(orig_h)) = (
            extract_quoted_field("id", block),
            extract_quoted_field("title", block),
            extract_int_field("width", block),
            extract_int_field("height", block),
        ) else {
            continue;
        };

        let id = raw_id.trim().to_string();
        if !is_safe_archive_id(&id) || !seen.insert(id.clone()) {
            continue;
        }

        let title = decode_html_entities(&raw_title).trim().to_string();
        if title.is_empty() || !is_pure_hubble_title(&title) {
            continue;
        }

        if orig_w < MIN_ORIG_WIDTH || orig_h < MIN_ORIG_HEIGHT {
            continue;
        }
        let ratio = orig_w as f64 / orig_h as f64;
        if !(MIN_ASPECT..=MAX_ASPECT).contains(&ratio) {
            continue;
        }

        let is_mega = orig_w > MEGA_MOSAIC_WIDTH;
        let primary_variant = if is_mega { "publicationjpg" } else { "large" };
        let (selected_w, selected_h) = if is_mega {
            let scale = PUBLICATION_MAX_EDGE / (orig_w.max(orig_h) as f64);
            (
                (orig_w as f64 * scale).round() as u32,
                (orig_h as f64 * scale).round() as u32,
            )
        } else {
            (orig_w, orig_h)
        };

        let potw = extract_quoted_field("potw", block);
        let year = extract_year(potw.as_deref(), &id);

        results.push(HubbleImage {
            image_url: format!("https://cdn.esahubble.org/archives/images/{primary_variant}/{id}.jpg"),
            fallback_image_url: Some(format!("https://cdn.esahubble.org/archives/images/wallpaper5/{id}.jpg")),
            details_url: format!("https://esahubble.org/images/{id}/"),
            id,
            title,
            credit: "ESA/Hubble & NASA".to_string(),
            date_captured: year,
            width: Some(selected_w),
            height: Some(selected_h),
            summary: None,
            objects: Vec::new(),
            object_type: None,
            constellation: None,
            categories: Vec::new(),
        });
    }

    results.sort_by(|a, b| {
        let a_prio = a.is_high_resolution_priority(target_aspect);
        let b_prio = b.is_high_resolution_priority(target_aspect);
        b_prio
            .cmp(&a_prio)
            .then_with(|| b.usable_pixels(target_aspect).cmp(&a.usable_pixels(target_aspect)))
    });

    results
}

pub fn parse_image_detail(html: &str, candidate: &HubbleImage) -> Result<HubbleImage, HubbleError> {
    static TYPE_RE: OnceLock<Regex> = OnceLock::new();
    static CREDIT_RE: OnceLock<Regex> = OnceLock::new();
    static CREDIT_SOURCE_RES: OnceLock<Vec<(&'static str, Regex)>> = OnceLock::new();

    let type_re = TYPE_RE.get_or_init(|| {
        Regex::new(r#"(?s)<(?:td|th)[^>]*class="title"[^>]*>\s*Type:\s*</(?:td|th)>\s*<td[^>]*>(.*?)</td>"#).unwrap()
    });
    let image_type = type_re
        .captures(html)
        .map(|c| strip_html(&c[1]))
        .unwrap_or_default();
    if !image_type.eq_ignore_ascii_case("Observation") {
        return Err(HubbleError::IneligibleImage(
            "not a single Hubble observation".to_string(),
        ));
    }

    let credit_re = CREDIT_RE.get_or_init(|| {
        Regex::new(r#"(?s)<div[^>]*class="credit"[^>]*>(.*?)</div>"#).unwrap()
    });
    let credit = credit_re
        .captures(html)
        .map(|c| strip_html(&c[1]))
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| candidate.credit.clone());

    let source_res = CREDIT_SOURCE_RES.get_or_init(|| {
        EXCLUDED_CREDIT_SOURCES
            .iter()
            .map(|&s| {
                let pat = format!(r"(?i)\b{}\b", regex::escape(s));
                (s, Regex::new(&pat).unwrap())
            })
            .collect()
    });
    for (name, re) in source_res {
        if re.is_match(&credit) {
            return Err(HubbleError::IneligibleImage(format!(
                "contains non-Hubble observatory data ({name})"
            )));
        }
    }

    let variants = extract_cdn_variants(html, &candidate.id);
    let primary_url = if variants.contains("large") && candidate.image_url.contains("/large/") {
        candidate.image_url.clone()
    } else if variants.contains("publicationjpg") {
        format!("https://cdn.esahubble.org/archives/images/publicationjpg/{}.jpg", candidate.id)
    } else if variants.contains("wallpaper_uhd") {
        format!("https://cdn.esahubble.org/archives/images/wallpaper_uhd/{}.jpg", candidate.id)
    } else if variants.contains("large") {
        format!("https://cdn.esahubble.org/archives/images/large/{}.jpg", candidate.id)
    } else {
        candidate.image_url.clone()
    };

    let fallback_url = ["wallpaper_uhd", "wallpaper_qhd", "wallpaper5", "wallpaper4"]
        .iter()
        .find(|v| variants.contains(**v) && !primary_url.contains(&format!("/{v}/")))
        .map(|v| format!("https://cdn.esahubble.org/archives/images/{v}/{}.jpg", candidate.id))
        .or_else(|| candidate.fallback_image_url.clone());

    let obj_meta = extract_object_metadata(html);

    Ok(HubbleImage {
        id: candidate.id.clone(),
        title: candidate.title.clone(),
        credit,
        date_captured: candidate.date_captured.clone(),
        image_url: primary_url,
        fallback_image_url: fallback_url,
        details_url: candidate.details_url.clone(),
        width: candidate.width,
        height: candidate.height,
        summary: obj_meta.summary.or_else(|| candidate.summary.clone()),
        objects: if obj_meta.objects.is_empty() { candidate.objects.clone() } else { obj_meta.objects },
        object_type: obj_meta.object_type.or_else(|| candidate.object_type.clone()),
        constellation: obj_meta.constellation.or_else(|| candidate.constellation.clone()),
        categories: if obj_meta.categories.is_empty() { candidate.categories.clone() } else { obj_meta.categories },
    })
}

pub fn parse_direct_image_detail(html: &str, id: &str) -> Result<HubbleImage, HubbleError> {
    static H1_RE: OnceLock<Regex> = OnceLock::new();
    static CREDIT_RE: OnceLock<Regex> = OnceLock::new();
    static SIZE_RE: OnceLock<Regex> = OnceLock::new();
    static RELEASE_RE: OnceLock<Regex> = OnceLock::new();

    if !is_safe_archive_id(id) {
        return Err(HubbleError::IneligibleImage("invalid archive ID".to_string()));
    }

    let h1_re = H1_RE.get_or_init(|| Regex::new(r"(?is)<h1[^>]*>(.*?)</h1>").unwrap());
    let title = h1_re
        .captures(html)
        .map(|c| strip_html(&c[1]))
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| format!("Hubble wallpaper · {id}"));

    let credit_re = CREDIT_RE.get_or_init(|| {
        Regex::new(r#"(?s)<div[^>]*class="credit"[^>]*>(.*?)</div>"#).unwrap()
    });
    let credit = credit_re
        .captures(html)
        .map(|c| strip_html(&c[1]))
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "ESA/Hubble & NASA".to_string());

    let size_re = SIZE_RE.get_or_init(|| Regex::new(r"(?i)Size:\s*</(?:td|th)>\s*<td[^>]*>(\d+)\s*[x×]\s*(\d+)").unwrap());
    let (orig_w, orig_h) = size_re
        .captures(html)
        .and_then(|c| Some((c[1].parse::<u32>().ok()?, c[2].parse::<u32>().ok()?)))
        .map(|(w, h)| (Some(w), Some(h)))
        .unwrap_or((None, None));

    let is_mega = orig_w.unwrap_or(0) > MEGA_MOSAIC_WIDTH;
    let (width, height) = match (orig_w, orig_h) {
        (Some(w), Some(h)) if is_mega && w > 0 && h > 0 => {
            let scale = PUBLICATION_MAX_EDGE / (w.max(h) as f64);
            (
                Some((w as f64 * scale).round() as u32),
                Some((h as f64 * scale).round() as u32),
            )
        }
        other => other,
    };

    let variants = extract_cdn_variants(html, id);
    let primary_url = if !is_mega && variants.contains("large") {
        format!("https://cdn.esahubble.org/archives/images/large/{id}.jpg")
    } else if variants.contains("publicationjpg") {
        format!("https://cdn.esahubble.org/archives/images/publicationjpg/{id}.jpg")
    } else if variants.contains("wallpaper_uhd") {
        format!("https://cdn.esahubble.org/archives/images/wallpaper_uhd/{id}.jpg")
    } else if variants.contains("large") {
        format!("https://cdn.esahubble.org/archives/images/large/{id}.jpg")
    } else if variants.contains("wallpaper5") {
        format!("https://cdn.esahubble.org/archives/images/wallpaper5/{id}.jpg")
    } else {
        format!("https://cdn.esahubble.org/archives/images/screen/{id}.jpg")
    };

    let fallback_url = ["wallpaper_uhd", "wallpaper_qhd", "wallpaper5", "wallpaper4", "screen"]
        .iter()
        .find(|v| variants.contains(**v) && !primary_url.contains(&format!("/{v}/")))
        .map(|v| format!("https://cdn.esahubble.org/archives/images/{v}/{id}.jpg"))
        .or_else(|| Some(format!("https://cdn.esahubble.org/archives/images/wallpaper5/{id}.jpg")));

    let release_re = RELEASE_RE.get_or_init(|| {
        Regex::new(r#"(?is)<(?:td|th)[^>]*class="title"[^>]*>\s*Release date:\s*</(?:td|th)>\s*<td[^>]*>(.*?)</td>"#).unwrap()
    });
    let release_text = release_re.captures(html).map(|c| strip_html(&c[1]));
    let year = extract_year(release_text.as_deref(), id);

    let obj_meta = extract_object_metadata(html);

    Ok(HubbleImage {
        id: id.to_string(),
        title,
        credit,
        date_captured: year,
        image_url: primary_url,
        fallback_image_url: fallback_url,
        details_url: format!("https://esahubble.org/images/{id}/"),
        width,
        height,
        summary: obj_meta.summary,
        objects: obj_meta.objects,
        object_type: obj_meta.object_type,
        constellation: obj_meta.constellation,
        categories: obj_meta.categories,
    })
}

struct ObjectMetadata {
    summary: Option<String>,
    objects: Vec<String>,
    object_type: Option<String>,
    constellation: Option<String>,
    categories: Vec<String>,
}

fn extract_object_metadata(html: &str) -> ObjectMetadata {
    static ABOUT_OBJ_RE: OnceLock<Regex> = OnceLock::new();
    let about_re = ABOUT_OBJ_RE.get_or_init(|| {
        Regex::new(r"(?is)<h3>\s*About the Object\s*</h3>([\s\S]*?)(?:<hr|<h3>|</div>\s*</div>|$)").unwrap()
    });
    let section = about_re
        .captures(html)
        .map(|c| c[1].to_string())
        .unwrap_or_default();

    ObjectMetadata {
        summary: extract_caption_summary(html),
        objects: extract_list_field("Name:", &section),
        object_type: extract_table_field("Type:", &section),
        constellation: extract_table_field("Constellation:", &section),
        categories: extract_list_field("Category:", &section),
    }
}

fn extract_table_field(label: &str, section: &str) -> Option<String> {
    if section.is_empty() {
        return None;
    }
    let pat = format!(
        r#"(?is)<(?:td|th)[^>]*class="title"[^>]*>\s*{}\s*</(?:td|th)>\s*<td[^>]*>([\s\S]*?)</td>"#,
        regex::escape(label)
    );
    let re = Regex::new(&pat).ok()?;
    let val = strip_html(&re.captures(section)?[1]);
    if val.is_empty() { None } else { Some(val) }
}

fn extract_list_field(label: &str, section: &str) -> Vec<String> {
    if section.is_empty() {
        return Vec::new();
    }
    let pat = format!(
        r#"(?is)<(?:td|th)[^>]*class="title"[^>]*>\s*{}\s*</(?:td|th)>\s*<td[^>]*>([\s\S]*?)</td>"#,
        regex::escape(label)
    );
    let Ok(re) = Regex::new(&pat) else {
        return Vec::new();
    };
    let Some(caps) = re.captures(section) else {
        return Vec::new();
    };
    let cell = &caps[1];
    static A_RE: OnceLock<Regex> = OnceLock::new();
    let a_re = A_RE.get_or_init(|| Regex::new(r"(?is)<a[^>]*>([\s\S]*?)</a>").unwrap());
    let mut items: Vec<String> = Vec::new();
    for m in a_re.captures_iter(cell) {
        let s = strip_html(&m[1]);
        if !s.is_empty() && !items.contains(&s) {
            items.push(s);
        }
    }
    if !items.is_empty() {
        return items;
    }
    for part in cell.split([',', '\n']) {
        let s = strip_html(part);
        if !s.is_empty() && !items.contains(&s) {
            items.push(s);
        }
    }
    items
}

fn extract_caption_summary(html: &str) -> Option<String> {
    let lower = html.to_ascii_lowercase();
    let start = lower.find("class=\"archive-image")?;
    static CREDIT_STRONG_RE: OnceLock<Regex> = OnceLock::new();
    let credit_re = CREDIT_STRONG_RE.get_or_init(|| Regex::new(r"(?i)<strong>\s*Credit:\s*</strong>").unwrap());
    let m = credit_re.find(&html[start..])?;
    let slice = &html[start..start + m.start()];
    static P_RE: OnceLock<Regex> = OnceLock::new();
    let p_re = P_RE.get_or_init(|| Regex::new(r"(?is)<p[^>]*>([\s\S]*?)</p>").unwrap());
    let paras: Vec<String> = p_re
        .captures_iter(slice)
        .map(|c| strip_html(&c[1]))
        .filter(|s| s.len() > 20)
        .collect();
    if paras.is_empty() {
        return None;
    }
    let mut combined = paras.join(" ");
    if combined.len() > 650 {
        let mut end = 650;
        while !combined.is_char_boundary(end) && end > 0 {
            end -= 1;
        }
        let cut = &combined[..end];
        if let Some(dot) = cut.rfind(". ") {
            if dot > 200 {
                combined = cut[..=dot].to_string();
            } else {
                combined = format!("{}…", cut.trim_end());
            }
        } else {
            combined = format!("{}…", cut.trim_end());
        }
    }
    Some(combined)
}

fn extract_cdn_variants(html: &str, id: &str) -> HashSet<String> {
    let pat = format!(
        r"https://cdn\.esahubble\.org/archives/images/([a-z0-9_]+)/{}\.jpg",
        regex::escape(id)
    );
    let Ok(re) = Regex::new(&pat) else {
        return HashSet::new();
    };
    re.captures_iter(html).map(|c| c[1].to_string()).collect()
}

fn extract_quoted_field(name: &str, block: &str) -> Option<String> {
    let pat = format!(r"\b{}\s*:\s*'((?:\\.|[^'\\])*)'", regex::escape(name));
    let re = Regex::new(&pat).ok()?;
    let val = re.captures(block)?.get(1)?.as_str();
    Some(val.replace(r"\'", "'").replace(r"\\", r"\"))
}

fn extract_int_field(name: &str, block: &str) -> Option<u32> {
    let pat = format!(r"\b{}\s*:\s*(\d+)", regex::escape(name));
    let re = Regex::new(&pat).ok()?;
    re.captures(block)?.get(1)?.as_str().parse().ok()
}

fn is_safe_archive_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 48
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}

fn is_pure_hubble_title(title: &str) -> bool {
    let lower = title.to_lowercase();
    !EXCLUDED_TITLE_KEYWORDS.iter().any(|k| lower.contains(k))
}

fn extract_year(potw: Option<&str>, id: &str) -> Option<String> {
    static YEAR4_RE: OnceLock<Regex> = OnceLock::new();
    static ID_YEAR_RE: OnceLock<Regex> = OnceLock::new();

    if let Some(p) = potw {
        let re = YEAR4_RE.get_or_init(|| Regex::new(r"\b((?:19|20)\d{2})\b").unwrap());
        if let Some(c) = re.captures(p) {
            return Some(c[1].to_string());
        }
    }

    let re = ID_YEAR_RE.get_or_init(|| Regex::new(r"^(?:heic|potw|potm|opo|ann)(\d{2})").unwrap());
    let lower = id.to_lowercase();
    if let Some(c) = re.captures(&lower) {
        if let Ok(yy) = c[1].parse::<u32>() {
            let full = if yy >= 90 { 1900 + yy } else { 2000 + yy };
            return Some(full.to_string());
        }
    }
    None
}

fn strip_html(raw: &str) -> String {
    static BLOCK_RE: OnceLock<Regex> = OnceLock::new();
    static TAG_RE: OnceLock<Regex> = OnceLock::new();

    let block_re =
        BLOCK_RE.get_or_init(|| Regex::new(r"(?i)</?(?:p|br|div|li|tr|td|th)[^>]*>").unwrap());
    let tag_re = TAG_RE.get_or_init(|| Regex::new(r"<[^>]+>").unwrap());

    let spaced = block_re.replace_all(raw, " ");
    let plain = tag_re.replace_all(&spaced, "");
    let decoded = decode_html_entities(&plain);
    decoded.split_whitespace().collect::<Vec<_>>().join(" ")
}

fn decode_html_entities(text: &str) -> String {
    static NUM_RE: OnceLock<Regex> = OnceLock::new();
    let s = text
        .replace("&#39;", "'")
        .replace("&#x27;", "'")
        .replace("&apos;", "'")
        .replace("&quot;", "\"")
        .replace("&amp;", "&")
        .replace("&ndash;", "–")
        .replace("&mdash;", "—")
        .replace("&lsquo;", "‘")
        .replace("&rsquo;", "’")
        .replace("&ldquo;", "“")
        .replace("&rdquo;", "”");

    let num_re = NUM_RE.get_or_init(|| Regex::new(r"&#(\d+);").unwrap());
    num_re
        .replace_all(&s, |caps: &regex::Captures| {
            caps[1]
                .parse::<u32>()
                .ok()
                .and_then(char::from_u32)
                .map(|c| c.to_string())
                .unwrap_or_else(|| caps[0].to_string())
        })
        .into_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ranks_by_selected_dimensions_and_filters_non_hubble() {
        let html = r#"
        <script>
        var images = [
            { id: 'heic2007a', title: 'Tapestry of Blazing Starbirth', width: 17043, height: 11710, potw: '' },
            { id: 'heic1509a', title: 'Westerlund 2 — Hubble&#39;s 25th anniversary', width: 8919, height: 6683, potw: '' },
            { id: 'potw2050a', title: 'Rings of Relativity', width: 3547, height: 2065, potw: '14 December 2020' },
            { id: 'heic1501a', title: 'Pillars Portrait', width: 6780, height: 7071, potw: '' },
            { id: 'heic2401a', title: 'Artist&#39;s impression', width: 4000, height: 2250, potw: '' }
        ];
        </script>
        "#;
        let items = parse_wallpaper_archive(html, 16.0 / 9.0);
        assert_eq!(items.len(), 3);
        assert_eq!(items[0].id, "heic1509a");
        assert_eq!(items[1].id, "heic2007a");
        assert_eq!(items[1].width, Some(4000));
        assert_eq!(items[1].height, Some(2748));
        assert_eq!(items[2].id, "potw2050a");
    }

    #[test]
    fn detail_parser_requires_pure_observation_and_uses_word_boundaries() {
        let base = HubbleImage {
            id: "heic1509a".into(),
            title: "Westerlund 2".into(),
            credit: "ESA/Hubble & NASA".into(),
            date_captured: Some("2015".into()),
            image_url: "https://cdn.esahubble.org/archives/images/large/heic1509a.jpg".into(),
            fallback_image_url: None,
            details_url: "https://esahubble.org/images/heic1509a/".into(),
            width: Some(8919),
            height: Some(6683),
            summary: None,
            objects: Vec::new(),
            object_type: None,
            constellation: None,
            categories: Vec::new(),
        };

        let ok_html = r#"
        <table><tr><td class="title">Type:</td><td>Observation</td></tr></table>
        <div class="credit"><p><a href="https://nasa.gov">NASA</a>, <a href="https://esa.int">ESA</a>, and R. Palma (STScI)</p></div>
        <a href="https://cdn.esahubble.org/archives/images/large/heic1509a.jpg">Large</a>
        <a href="https://cdn.esahubble.org/archives/images/wallpaper_uhd/heic1509a.jpg">4K</a>
        "#;
        let enriched = parse_image_detail(ok_html, &base).unwrap();
        assert_eq!(enriched.credit, "NASA, ESA, and R. Palma (STScI)");
        assert_eq!(
            enriched.fallback_image_url.as_deref(),
            Some("https://cdn.esahubble.org/archives/images/wallpaper_uhd/heic1509a.jpg")
        );

        let collage = r#"<table><tr><td class="title">Type:</td><td>Collage</td></tr></table><div class="credit">NASA, ESA</div>"#;
        assert!(parse_image_detail(collage, &base).is_err());

        let mixed = r#"<table><tr><td class="title">Type:</td><td>Observation</td></tr></table><div class="credit">NASA, ESA; CFHT image: Canada-France-Hawaii Telescope</div>"#;
        assert!(parse_image_detail(mixed, &base).is_err());
    }
}
