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
}

impl HubbleImage {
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
}
