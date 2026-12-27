use crate::catalog::CatalogWallpaper;
use crate::taste::TasteProfile;
use serde::{Deserialize, Serialize};
use std::path::PathBuf;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct HubbleImage {
    pub id: String,
    pub title: String,
    pub credit: String,
    pub date_captured: Option<String>,
    pub image_url: String,
    pub fallback_image_url: Option<String>,
    pub details_url: String,
    pub width: Option<u32>,
    pub height: Option<u32>,
    #[serde(default)]
    pub summary: Option<String>,
    #[serde(default)]
    pub objects: Vec<String>,
    #[serde(default)]
    pub object_type: Option<String>,
    #[serde(default)]
    pub constellation: Option<String>,
    #[serde(default)]
    pub categories: Vec<String>,
}

impl HubbleImage {
    pub fn enriched_from(&self, cat: &CatalogWallpaper) -> Self {
        Self {
            id: self.id.clone(),
            title: if self.title.is_empty() { cat.title.clone() } else { self.title.clone() },
            credit: if self.credit.is_empty() { cat.credit.clone() } else { self.credit.clone() },
            date_captured: self.date_captured.clone().or_else(|| cat.year.clone()),
            image_url: self.image_url.clone(),
            fallback_image_url: self.fallback_image_url.clone(),
            details_url: self.details_url.clone(),
            width: self.width.or(cat.width),
            height: self.height.or(cat.height),
            summary: self.summary.clone().filter(|s| !s.is_empty()).or_else(|| cat.description.clone()),
            objects: if self.objects.is_empty() { cat.objects.clone() } else { self.objects.clone() },
            object_type: self.object_type.clone().filter(|s| !s.is_empty()).or_else(|| cat.object_type.clone()),
            constellation: self.constellation.clone().filter(|s| !s.is_empty()).or_else(|| cat.constellation.clone()),
            categories: if self.categories.is_empty() { cat.categories.clone() } else { self.categories.clone() },
        }
    }
    pub fn usable_pixels(&self, target_aspect: f64) -> u64 {
        let (Some(w), Some(h)) = (self.width, self.height) else {
            return 0;
        };
        if w == 0 || h == 0 {
            return 0;
        }
        let image_aspect = w as f64 / h as f64;
        if image_aspect >= target_aspect {
            let cropped_w = (h as f64) * target_aspect;
            (cropped_w * h as f64) as u64
        } else {
            let cropped_h = (w as f64) / target_aspect;
            (w as f64 * cropped_h) as u64
        }
    }

    pub fn is_high_resolution_priority(&self, target_aspect: f64) -> bool {
        self.usable_pixels(target_aspect) >= 2560 * 1440
    }
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq, Default)]
#[serde(rename_all = "camelCase")]
pub enum ChangeFrequency {
    Manual,
    Every5Minutes,
    Every15Minutes,
    #[default]
    #[serde(alias = "every30Minutes", alias = "every6Hours")]
    Hourly,
    Daily,
}

impl ChangeFrequency {
    pub fn interval_secs(self) -> Option<u64> {
        match self {
            Self::Manual => None,
            Self::Every5Minutes => Some(5 * 60),
            Self::Every15Minutes => Some(15 * 60),
            Self::Hourly => Some(60 * 60),
            Self::Daily => Some(24 * 60 * 60),
        }
    }

    pub fn display_name(self) -> &'static str {
        match self {
            Self::Manual => "Manual only",
            Self::Every5Minutes => "Every 5 minutes",
            Self::Every15Minutes => "Every 15 minutes",
            Self::Hourly => "Every hour",
            Self::Daily => "Daily",
        }
    }
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq, Default)]
#[serde(rename_all = "camelCase")]
pub enum DisplayScope {
    #[default]
    AllDisplays,
    MainDisplay,
}

impl DisplayScope {
    pub fn display_name(self) -> &'static str {
        match self {
            Self::AllDisplays => "All displays",
            Self::MainDisplay => "Main display",
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct AppSettings {
    pub frequency: ChangeFrequency,
    pub display_scope: DisplayScope,
    pub is_paused: bool,
}

impl Default for AppSettings {
    fn default() -> Self {
        Self {
            frequency: ChangeFrequency::Hourly,
            display_scope: DisplayScope::AllDisplays,
            is_paused: false,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AppStateSnapshot {
    pub settings: AppSettings,
    pub current_image: Option<HubbleImage>,
    pub current_local_file: Option<String>,
    pub preview_data_url: Option<String>,
    pub is_loading: bool,
    pub error_message: Option<String>,
    pub next_change_epoch_secs: Option<u64>,
    pub favorite_ids: Vec<String>,
    pub is_current_favorite: bool,
    pub needs_taste_onboarding: bool,
    pub has_taste_signals: bool,
    pub current_match_percent: Option<u8>,
    pub top_preferred_category: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct PersistedState {
    pub settings: AppSettings,
    pub current_image: Option<HubbleImage>,
    pub current_file_path: Option<PathBuf>,
    pub current_content_hash: Option<String>,
    pub next_change_epoch_secs: Option<u64>,
    pub next_page_number: u32,
    pub recent_image_ids: Vec<String>,
    pub recent_content_hashes: Vec<String>,
    #[serde(default)]
    pub taste_profile: TasteProfile,
    #[serde(default)]
    pub recent_primary_categories: Vec<String>,
}
