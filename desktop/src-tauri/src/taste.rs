use crate::catalog::{CatalogWallpaper, WallpaperCatalog};
use crate::models::HubbleImage;
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};

pub const MINIMUM_ONBOARDING_PICKS: usize = 3;
pub const MAX_STORED_EVENTS: usize = 160;

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum TasteSignalKind {
    OnboardingPick,
    FavoriteAdded,
    Download,
    ExplicitPick,
    FavoriteApplied,
    Kept,
    QuickSkip,
    FavoriteRemoved,
}

impl TasteSignalKind {
    pub fn weight(self) -> f64 {
        match self {
            Self::OnboardingPick => 3.5,
            Self::FavoriteAdded => 3.0,
            Self::Download => 2.5,
            Self::ExplicitPick => 2.2,
            Self::FavoriteApplied => 1.8,
            Self::Kept => 0.7,
            Self::QuickSkip => -1.4,
            Self::FavoriteRemoved => -2.0,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, Default)]
#[serde(rename_all = "camelCase")]
pub struct TasteFeatures {
    #[serde(default)]
    pub categories: Vec<String>,
    #[serde(default)]
    pub object_type: Option<String>,
    #[serde(default)]
    pub constellation: Option<String>,
    #[serde(default)]
    pub tokens: Vec<String>,
}

impl TasteFeatures {
    pub fn is_empty(&self) -> bool {
        self.categories.is_empty()
            && self.object_type.is_none()
            && self.constellation.is_none()
            && self.tokens.is_empty()
    }

    pub fn from_catalog(item: &CatalogWallpaper) -> Self {
        let categories = normalize_list(&item.categories);
        let object_type = normalize_single(item.object_type.as_deref());
        let constellation = normalize_single(item.constellation.as_deref());
        let mut text = item.title.clone();
        if let Some(d) = &item.description {
            text.push(' ');
            text.push_str(d);
        }
        if !item.objects.is_empty() {
            text.push(' ');
            text.push_str(&item.objects.join(" "));
        }
        if let Some(ot) = &item.object_type {
            text.push(' ');
            text.push_str(ot);
        }
        Self {
            categories,
            object_type,
            constellation,
            tokens: extract_tokens(&text),
        }
    }

    pub fn from_image(image: &HubbleImage, catalog_item: Option<&CatalogWallpaper>) -> Self {
        if let Some(cat) = catalog_item {
            return Self::from_catalog(cat);
        }
        let categories = normalize_list(&image.categories);
        let object_type = normalize_single(image.object_type.as_deref());
        let constellation = normalize_single(image.constellation.as_deref());
        let mut text = image.title.clone();
        if let Some(s) = &image.summary {
            text.push(' ');
            text.push_str(s);
        }
        if !image.objects.is_empty() {
            text.push(' ');
            text.push_str(&image.objects.join(" "));
        }
        if let Some(ot) = &image.object_type {
            text.push(' ');
            text.push_str(ot);
        }
        Self {
            categories,
            object_type,
            constellation,
            tokens: extract_tokens(&text),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct TasteEvent {
    pub id: String,
    pub kind: TasteSignalKind,
    pub timestamp_epoch_secs: u64,
    pub features: TasteFeatures,
}

#[derive(Debug, Clone)]
pub struct TasteSelection {
    pub wallpaper: CatalogWallpaper,
    pub is_exploration: bool,
    pub score: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct TasteProfile {
    #[serde(default)]
    pub has_completed_onboarding: bool,
    #[serde(default)]
    pub onboarding_seed_ids: Vec<String>,
    #[serde(default)]
    pub rotation_counter: u64,
    #[serde(default)]
    pub events: Vec<TasteEvent>,
}

struct FeatureWeights {
    categories: HashMap<String, f64>,
    object_types: HashMap<String, f64>,
    constellations: HashMap<String, f64>,
    tokens: HashMap<String, f64>,
    disliked_ids: HashSet<String>,
}

impl TasteProfile {
    pub fn has_signals(&self) -> bool {
        !self.events.is_empty()
    }

    pub fn record(
        &mut self,
        image_id: &str,
        kind: TasteSignalKind,
        features: TasteFeatures,
        now_secs: u64,
    ) {
        if features.is_empty() {
            return;
        }
        self.events.push(TasteEvent {
            id: image_id.to_string(),
            kind,
            timestamp_epoch_secs: now_secs,
            features,
        });
        if self.events.len() > MAX_STORED_EVENTS {
            let excess = self.events.len() - MAX_STORED_EVENTS;
            self.events.drain(0..excess);
        }
    }

    pub fn complete_onboarding(&mut self, picks: &[CatalogWallpaper], now_secs: u64) {
        self.has_completed_onboarding = true;
        self.onboarding_seed_ids = picks.iter().map(|p| p.id.clone()).collect();
        for item in picks {
            self.record(
                &item.id,
                TasteSignalKind::OnboardingPick,
                TasteFeatures::from_catalog(item),
                now_secs,
            );
        }
    }

    pub fn skip_onboarding(&mut self) {
        self.has_completed_onboarding = true;
    }

    fn compute_weights(&self, now_secs: u64) -> FeatureWeights {
        let mut categories: HashMap<String, f64> = HashMap::new();
        let mut object_types: HashMap<String, f64> = HashMap::new();
        let mut constellations: HashMap<String, f64> = HashMap::new();
        let mut tokens: HashMap<String, f64> = HashMap::new();
        let mut id_scores: HashMap<String, f64> = HashMap::new();

        let total = self.events.len();
        for (idx, event) in self.events.iter().enumerate() {
            let age_secs = now_secs.saturating_sub(event.timestamp_epoch_secs) as f64;
            let age_days = age_secs / 86_400.0;
            let time_decay = 0.5_f64.powf(age_days / 45.0);
            let rank_from_newest = total.saturating_sub(1).saturating_sub(idx) as f64;
            let order_decay = 0.985_f64.powf(rank_from_newest);
            let effective = event.kind.weight() * time_decay * order_decay;

            *id_scores.entry(event.id.clone()).or_insert(0.0) += event.kind.weight();

            for cat in &event.features.categories {
                *categories.entry(cat.clone()).or_insert(0.0) += effective;
            }
            if let Some(ot) = &event.features.object_type {
                *object_types.entry(ot.clone()).or_insert(0.0) += effective;
            }
            if let Some(c) = &event.features.constellation {
                *constellations.entry(c.clone()).or_insert(0.0) += effective;
            }
            for tok in &event.features.tokens {
                *tokens.entry(tok.clone()).or_insert(0.0) += effective;
            }
        }

        let disliked_ids = id_scores
            .into_iter()
            .filter_map(|(k, v)| if v < -0.5 { Some(k) } else { None })
            .collect();

        FeatureWeights {
            categories,
            object_types,
            constellations,
            tokens,
            disliked_ids,
        }
    }

    fn score_with_weights(features: &TasteFeatures, w: &FeatureWeights) -> f64 {
        let mut score = 0.0;
        if !features.categories.is_empty() {
            let sum: f64 = features
                .categories
                .iter()
                .map(|c| w.categories.get(c).copied().unwrap_or(0.0))
                .sum();
            score += (sum / features.categories.len() as f64) * 1.15;
        }
        if let Some(ot) = &features.object_type {
            score += w.object_types.get(ot).copied().unwrap_or(0.0) * 1.25;
        }
        if let Some(c) = &features.constellation {
            score += w.constellations.get(c).copied().unwrap_or(0.0) * 0.45;
        }
        if !features.tokens.is_empty() {
            let sum: f64 = features
                .tokens
                .iter()
                .map(|t| w.tokens.get(t).copied().unwrap_or(0.0))
                .sum();
            score += (sum / (features.tokens.len() as f64).sqrt()) * 0.55;
        }
        score
    }

    pub fn score(&self, features: &TasteFeatures, now_secs: u64) -> f64 {
        if self.events.is_empty() || features.is_empty() {
            return 0.0;
        }
        let w = self.compute_weights(now_secs);
        Self::score_with_weights(features, &w)
    }

    pub fn match_percentage(&self, features: &TasteFeatures, now_secs: u64) -> Option<u8> {
        if self.events.is_empty() {
            return None;
        }
        let raw = self.score(features, now_secs);
        if raw <= 0.35 {
            return None;
        }
        let normalized = 1.0 - (-raw / 5.5).exp();
        let pct = (72.0 + normalized * 27.0).round() as i32;
        Some(pct.clamp(72, 99) as u8)
    }

    pub fn top_preferred_category(&self, now_secs: u64) -> Option<String> {
        if self.events.is_empty() {
            return None;
        }
        let w = self.compute_weights(now_secs);
        w.categories
            .into_iter()
            .filter(|(_, v)| *v > 0.8)
            .max_by(|a, b| a.1.total_cmp(&b.1))
            .map(|(k, _)| k)
    }

    pub fn next_draw_is_exploration(&self) -> bool {
        (self.rotation_counter % 4) == 3
    }

    /// Enforces a strict 75% personalized / 25% exploration rotation cadence.
    pub fn select_next_candidate(
        &mut self,
        unseen: &[CatalogWallpaper],
        target_aspect: f64,
        recent_primary_categories: &[String],
        shuffle_seed: Option<u64>,
        now_secs: u64,
    ) -> Option<TasteSelection> {
        if unseen.is_empty() {
            return None;
        }

        let is_exploration = self.next_draw_is_exploration();
        self.rotation_counter = self.rotation_counter.wrapping_add(1);

        let w = self.compute_weights(now_secs);
        let high_res: Vec<&CatalogWallpaper> = unseen
            .iter()
            .filter(|item| {
                let (Some(width), Some(height)) = (item.width, item.height) else {
                    return true;
                };
                if width == 0 || height == 0 {
                    return true;
                }
                item.to_hubble_image()
                    .is_high_resolution_priority(target_aspect)
            })
            .collect();
        let pool: Vec<&CatalogWallpaper> = if high_res.is_empty() {
            unseen.iter().collect()
        } else {
            high_res
        };

        let repeated_cat = if recent_primary_categories.len() >= 2 {
            let a = recent_primary_categories[recent_primary_categories.len() - 1].to_ascii_lowercase();
            let b = recent_primary_categories[recent_primary_categories.len() - 2].to_ascii_lowercase();
            if a == b { Some(a) } else { None }
        } else {
            None
        };

        let scored: Vec<(&CatalogWallpaper, f64, Option<String>)> = pool
            .into_iter()
            .map(|item| {
                let f = TasteFeatures::from_catalog(item);
                let mut s = Self::score_with_weights(&f, &w);
                if w.disliked_ids.contains(&item.id) {
                    s -= 6.0;
                }
                let primary_cat = f.categories.first().cloned();
                if repeated_cat.is_some() && primary_cat == repeated_cat {
                    s -= 1.5;
                }
                (item, s, primary_cat)
            })
            .collect();

        if is_exploration {
            let top_cat = w
                .categories
                .iter()
                .max_by(|a, b| a.1.total_cmp(b.1))
                .map(|(k, _)| k.clone());
            let non_disliked: Vec<_> = scored
                .iter()
                .filter(|(item, _, _)| !w.disliked_ids.contains(&item.id))
                .cloned()
                .collect();
            let base = if non_disliked.is_empty() {
                scored
            } else {
                non_disliked
            };
            let diverse: Vec<_> = base
                .iter()
                .filter(|(_, _, pc)| top_cat.is_none() || *pc != top_cat)
                .cloned()
                .collect();
            let mut candidates = if diverse.is_empty() { base } else { diverse };
            candidates.sort_by(|a, b| a.1.abs().total_cmp(&b.1.abs()));

            let band = candidates.len().min(16);
            let idx = shuffle_seed.map(|seed| (seed as usize) % band).unwrap_or(0);
            let chosen = &candidates[idx];
            Some(TasteSelection {
                wallpaper: chosen.0.clone(),
                is_exploration: true,
                score: chosen.1,
            })
        } else {
            let mut sorted = scored;
            sorted.sort_by(|a, b| {
                if (a.1 - b.1).abs() > 0.001 {
                    b.1.total_cmp(&a.1)
                } else {
                    let ap = (a.0.width.unwrap_or(0) as u64) * (a.0.height.unwrap_or(0) as u64);
                    let bp = (b.0.width.unwrap_or(0) as u64) * (b.0.height.unwrap_or(0) as u64);
                    bp.cmp(&ap)
                }
            });
            let band = sorted.len().min(8);
            let idx = shuffle_seed.map(|seed| (seed as usize) % band).unwrap_or(0);
            let chosen = &sorted[idx];
            Some(TasteSelection {
                wallpaper: chosen.0.clone(),
                is_exploration: false,
                score: chosen.1,
            })
        }
    }

    pub fn rank_archive_candidates(
        &self,
        unseen: Vec<HubbleImage>,
        target_aspect: f64,
        catalog_by_id: &HashMap<String, CatalogWallpaper>,
        now_secs: u64,
    ) -> Vec<HubbleImage> {
        if self.events.is_empty() || unseen.len() <= 1 {
            return unseen;
        }
        let w = self.compute_weights(now_secs);
        let mut scored: Vec<(HubbleImage, f64)> = unseen
            .into_iter()
            .map(|img| {
                let cat = catalog_by_id.get(&img.id.to_ascii_lowercase());
                let f = TasteFeatures::from_image(&img, cat);
                let mut s = Self::score_with_weights(&f, &w);
                if img.is_high_resolution_priority(target_aspect) {
                    s += 0.5;
                }
                if w.disliked_ids.contains(&img.id) {
                    s -= 6.0;
                }
                (img, s)
            })
            .collect();
        scored.sort_by(|a, b| b.1.total_cmp(&a.1));

        let split = ((scored.len() * 3) / 4).max(1);
        let mut personalized: Vec<HubbleImage> = scored[..split].iter().map(|(i, _)| i.clone()).collect();
        let mut exploration: Vec<HubbleImage> = scored[split..].iter().map(|(i, _)| i.clone()).collect();

        // Interleave 3 personalized : 1 exploration (75% / 25%)
        let mut out = Vec::with_capacity(personalized.len() + exploration.len());
        let mut slot = 0usize;
        while !personalized.is_empty() || !exploration.is_empty() {
            if (slot % 4) == 3 && !exploration.is_empty() {
                out.push(exploration.remove(0));
            } else if !personalized.is_empty() {
                out.push(personalized.remove(0));
            } else if !exploration.is_empty() {
                out.push(exploration.remove(0));
            }
            slot += 1;
        }
        out
    }

    pub fn recommended_row(
        &self,
        catalog: &[CatalogWallpaper],
        excluded_ids: &HashSet<String>,
        limit: usize,
        now_secs: u64,
    ) -> Vec<CatalogWallpaper> {
        let candidates: Vec<&CatalogWallpaper> = catalog
            .iter()
            .filter(|w| !excluded_ids.contains(&w.id))
            .collect();
        if self.events.is_empty() {
            return candidates.into_iter().take(limit).cloned().collect();
        }
        let w = self.compute_weights(now_secs);
        let mut scored: Vec<(&CatalogWallpaper, f64)> = candidates
            .into_iter()
            .map(|item| {
                let f = TasteFeatures::from_catalog(item);
                let mut s = Self::score_with_weights(&f, &w);
                if w.disliked_ids.contains(&item.id) {
                    s -= 6.0;
                }
                (item, s)
            })
            .collect();
        scored.sort_by(|a, b| {
            if (a.1 - b.1).abs() > 0.001 {
                b.1.total_cmp(&a.1)
            } else {
                let ap = (a.0.width.unwrap_or(0) as u64) * (a.0.height.unwrap_or(0) as u64);
                let bp = (b.0.width.unwrap_or(0) as u64) * (b.0.height.unwrap_or(0) as u64);
                bp.cmp(&ap)
            }
        });
        scored
            .into_iter()
            .take(limit)
            .map(|(item, _)| item.clone())
            .collect()
    }

    pub fn exploration_row(
        &self,
        catalog: &[CatalogWallpaper],
        excluded_ids: &HashSet<String>,
        limit: usize,
        now_secs: u64,
    ) -> Vec<CatalogWallpaper> {
        let w = self.compute_weights(now_secs);
        let top_cat = self.top_preferred_category(now_secs);
        let mut by_cat: HashMap<String, Vec<CatalogWallpaper>> = HashMap::new();
        let mut cat_order: Vec<String> = Vec::new();

        for item in catalog {
            if excluded_ids.contains(&item.id) || w.disliked_ids.contains(&item.id) {
                continue;
            }
            if let Some(ref tc) = top_cat {
                if item.categories.iter().any(|c| c.eq_ignore_ascii_case(tc)) {
                    continue;
                }
            }
            let key = item
                .categories
                .first()
                .cloned()
                .unwrap_or_else(|| "Cosmic".to_string());
            if !by_cat.contains_key(&key) {
                cat_order.push(key.clone());
            }
            by_cat.entry(key).or_default().push(item.clone());
        }

        let mut out = Vec::with_capacity(limit);
        let mut round = 0usize;
        while out.len() < limit {
            let mut added = false;
            for cat in &cat_order {
                if let Some(list) = by_cat.get(cat) {
                    if round < list.len() {
                        out.push(list[round].clone());
                        added = true;
                        if out.len() >= limit {
                            break;
                        }
                    }
                }
            }
            if !added {
                break;
            }
            round += 1;
        }
        out
    }
}

fn normalize_single(raw: Option<&str>) -> Option<String> {
    raw.map(|s| s.trim().to_ascii_lowercase())
        .filter(|s| !s.is_empty())
}

fn normalize_list(raw: &[String]) -> Vec<String> {
    let mut out = Vec::new();
    for item in raw {
        let cleaned = item.trim().to_ascii_lowercase();
        if !cleaned.is_empty() && !out.contains(&cleaned) {
            out.push(cleaned);
        }
    }
    out
}

const MEANINGFUL_TERMS: &[&str] = &[
    "nebula", "nebulae", "galaxy", "galaxies", "spiral", "barred", "elliptical", "lenticular",
    "irregular", "interacting", "merging", "merger", "collision", "starburst", "cluster",
    "globular", "open", "planetary", "emission", "reflection", "dark", "pillars", "supernova",
    "remnant", "pulsar", "quasar", "lensing", "gravitational", "deep", "field", "ultra",
    "extreme", "ring", "rings", "dust", "gas", "cloud", "clouds", "jet", "jets", "outflow",
    "shock", "star-forming", "nursery", "birth", "dwarf", "giant", "massive", "binary", "halo",
    "core", "disk", "disc", "arm", "arms", "filament", "filaments", "bubble", "veil", "lagoon",
    "carina", "orion", "crab", "eagle", "whirlpool", "sombrero", "andromeda", "triangulum",
    "antennae", "tarantula", "helix", "butterfly", "hourglass", "rosette", "horsehead", "saturn",
    "jupiter", "mars", "uranus", "neptune", "planet", "comet", "aurora", "eclipse", "moon",
    "infrared", "ultraviolet", "visible", "panoramic", "mosaic", "cosmic", "rose", "crown",
    "bridge",
];

fn extract_tokens(text: &str) -> Vec<String> {
    let lower = text.to_ascii_lowercase();
    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for raw in lower.split(|c: char| !c.is_ascii_alphanumeric() && c != '-') {
        if raw.len() < 3 {
            continue;
        }
        let canonical = match raw {
            "nebulae" => "nebula",
            "galaxies" => "galaxy",
            "clusters" => "cluster",
            "clouds" => "cloud",
            "jets" => "jet",
            "filaments" => "filament",
            "rings" => "ring",
            "arms" => "arm",
            other => other,
        };
        if MEANINGFUL_TERMS.contains(&raw) || MEANINGFUL_TERMS.contains(&canonical) {
            if seen.insert(canonical.to_string()) {
                out.push(canonical.to_string());
                if out.len() >= 16 {
                    break;
                }
            }
        }
    }
    out
}

pub fn iconic_starter_deck() -> Vec<CatalogWallpaper> {
    fn entry(
        id: &str,
        title: &str,
        desc: &str,
        credit: &str,
        year: &str,
        w: u32,
        h: u32,
        objects: &[&str],
        object_type: &str,
        constellation: &str,
        categories: &[&str],
        variant: &str,
    ) -> CatalogWallpaper {
        let image_url = format!("https://cdn.esahubble.org/archives/images/{variant}/{id}.jpg");
        CatalogWallpaper {
            id: id.to_string(),
            title: title.to_string(),
            description: Some(desc.to_string()),
            credit: credit.to_string(),
            year: Some(year.to_string()),
            release_date: None,
            width: Some(w),
            height: Some(h),
            orig_width: Some(w),
            orig_height: Some(h),
            objects: objects.iter().map(|s| s.to_string()).collect(),
            object_type: Some(object_type.to_string()),
            constellation: Some(constellation.to_string()),
            categories: categories.iter().map(|s| s.to_string()).collect(),
            thumb_url: Some(format!("https://cdn.esahubble.org/archives/images/thumb300y/{id}.jpg")),
            src: Some(format!("https://cdn.esahubble.org/archives/images/wallpaper5/{id}.jpg")),
            image_url: Some(image_url.clone()),
            fallback_image_url: Some(format!("https://cdn.esahubble.org/archives/images/wallpaper5/{id}.jpg")),
            full_url: Some(image_url),
            details_url: Some(format!("https://esahubble.org/images/{id}/")),
            snippet: None,
        }
    }

    vec![
        entry("heic1501a", "Pillars of Creation in the Eagle Nebula", "Towering elephant trunks of cool interstellar hydrogen gas and dust inside the Eagle Nebula where newborn stars are emerging.", "NASA, ESA/Hubble and the Hubble Heritage Team", "2015", 6780, 7071, &["Messier 16", "Eagle Nebula"], "Emission Nebula", "Serpens", &["Nebulae"], "large"),
        entry("heic0506a", "The Whirlpool Galaxy (M51) and Companion", "Graceful, winding spiral arms lined with pink star-forming regions and dark dust lanes sweeping around a luminous yellowish core.", "NASA, ESA, S. Beckwith (STScI), and The Hubble Heritage Team", "2005", 4000, 2776, &["Messier 51", "NGC 5194"], "Spiral Galaxy", "Canes Venatici", &["Galaxies"], "publicationjpg"),
        entry("heic0707a", "Star Birth in the Extreme — Carina Nebula", "A 50-light-year-wide panoramic view of tempestuous star birth and sculpted dust pillars in the Carina Nebula.", "NASA, ESA, N. Smith (UC Berkeley) and The Hubble Heritage Team", "2007", 8000, 3900, &["Carina Nebula", "NGC 3372"], "Star-Forming Nebula", "Carina", &["Nebulae"], "large"),
        entry("heic0604a", "The Magnificent Starburst Galaxy Messier 82", "A glowing cigar-shaped starburst galaxy blasting plumes of glowing hydrogen filaments out of its blazing core.", "NASA, ESA and the Hubble Heritage Team (STScI/AURA)", "2006", 9500, 7400, &["Messier 82", "NGC 3034"], "Starburst Galaxy", "Ursa Major", &["Galaxies"], "large"),
        entry("heic0515a", "Most Detailed Image of the Crab Nebula", "The intricate, expanding filamentary web of a supernova remnant observed by astronomers in 1054 AD, powered by a spinning pulsar.", "NASA, ESA, J. Hester and A. Loll (Arizona State University)", "2005", 3864, 3864, &["Messier 1", "Crab Nebula"], "Supernova Remnant", "Taurus", &["Nebulae", "Supernovae"], "large"),
        entry("heic1107a", "A Rose Made of Galaxies — Arp 273", "A dramatic pair of interacting galaxies gravitationally distorted into the shape of a cosmic rose 300 million light-years away.", "NASA, ESA and the Hubble Heritage Team (STScI/AURA)", "2011", 4000, 3770, &["Arp 273", "UGC 1810"], "Interacting Galaxies", "Andromeda", &["Galaxies"], "large"),
        entry("heic0601a", "Hubble's Sharpest View of the Orion Nebula", "A vivid tapestry of more than 3,000 stars glowing inside the nearest massive star-forming region to Earth.", "NASA, ESA, M. Robberto (STScI/ESA) and the Hubble Orion Treasury Team", "2006", 4000, 4000, &["Messier 42", "Orion Nebula"], "Diffuse Nebula", "Orion", &["Nebulae", "Star Clusters"], "publicationjpg"),
        entry("heic0706a", "Barred Spiral Galaxy NGC 1672", "Sweeping arms studded with bright blue star clusters and glowing red ionized hydrogen curving from a bold central stellar bar.", "NASA, ESA, and The Hubble Heritage Team (STScI/AURA)", "2007", 5302, 3805, &["NGC 1672"], "Barred Spiral Galaxy", "Dorado", &["Galaxies"], "large"),
        entry("opo0328a", "The Majestic Sombrero Galaxy (M104)", "A brilliant white bulbous core encircled by a razor-sharp, symmetrically sculpted dark dust lane seen nearly edge-on.", "NASA/ESA and The Hubble Heritage Team (STScI/AURA)", "2003", 4000, 2240, &["Messier 104", "Sombrero Galaxy"], "Spiral Galaxy", "Virgo", &["Galaxies"], "publicationjpg"),
        entry("heic0910h", "Butterfly Emerges from Stellar Demise (NGC 6302)", "Wing-like lobes of scorching gas heated above 20,000 °C tearing outward from a dying star hidden inside a dense torus of dust.", "NASA, ESA and the Hubble SM4 ERO Team", "2009", 4000, 3655, &["NGC 6302", "Butterfly Nebula"], "Planetary Nebula", "Scorpius", &["Nebulae", "Stars"], "large"),
        entry("heic1608a", "The Bubble Nebula (NGC 7635)", "An enormous 7-light-year-wide glowing shell carved into surrounding molecular clouds by fierce stellar winds from a super-hot massive star.", "NASA, ESA, Hubble Heritage Team", "2016", 4000, 3920, &["NGC 7635", "Bubble Nebula"], "Emission Nebula", "Cassiopeia", &["Nebulae", "Stars"], "large"),
        entry("heic0611b", "Hubble Ultra Deep Field", "A breathtaking core sample of the cosmos revealing nearly 10,000 galaxies stretching back billions of years into cosmic history.", "NASA, ESA, S. Beckwith (STScI) and the HUDF Team", "2006", 4000, 4000, &["Hubble Ultra Deep Field"], "Deep Field", "Fornax", &["Cosmology", "Galaxies"], "large"),
    ]
}

pub fn build_starter_deck(catalog: Option<&WallpaperCatalog>) -> Vec<CatalogWallpaper> {
    let base = iconic_starter_deck();
    let Some(cat) = catalog else {
        return base;
    };
    if cat.wallpapers.is_empty() {
        return base;
    }
    let by_id: HashMap<String, &CatalogWallpaper> = cat
        .wallpapers
        .iter()
        .map(|w| (w.id.to_ascii_lowercase(), w))
        .collect();
    base.into_iter()
        .map(|starter| {
            by_id
                .get(&starter.id.to_ascii_lowercase())
                .map(|live| (*live).clone())
                .unwrap_or(starter)
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn make_wp(id: &str, title: &str, cat: &str, ot: &str) -> CatalogWallpaper {
        CatalogWallpaper {
            id: id.into(),
            title: title.into(),
            description: Some(format!("Hubble image of {title}")),
            credit: "ESA/Hubble".into(),
            year: Some("2020".into()),
            release_date: None,
            width: Some(3840),
            height: Some(2160),
            orig_width: Some(3840),
            orig_height: Some(2160),
            objects: vec![title.into()],
            object_type: Some(ot.into()),
            constellation: Some("Orion".into()),
            categories: vec![cat.into()],
            thumb_url: None,
            src: None,
            image_url: None,
            fallback_image_url: None,
            full_url: None,
            details_url: None,
            snippet: None,
        }
    }

    #[test]
    fn enforces_75_personalized_25_exploration_cadence() {
        let now = 1_750_000_000u64;
        let mut profile = TasteProfile::default();
        let seeds = vec![
            make_wp("s1", "Carina Nebula", "Nebulae", "Emission Nebula"),
            make_wp("s2", "Orion Nebula", "Nebulae", "Diffuse Nebula"),
            make_wp("s3", "Eagle Nebula", "Nebulae", "Emission Nebula"),
        ];
        profile.complete_onboarding(&seeds, now);
        assert!(profile.has_completed_onboarding);
        assert_eq!(profile.top_preferred_category(now).as_deref(), Some("nebulae"));

        let mut unseen = Vec::new();
        for i in 0..10 {
            unseen.push(make_wp(&format!("n{i}"), &format!("Nebula {i}"), "Nebulae", "Emission Nebula"));
            unseen.push(make_wp(&format!("g{i}"), &format!("Galaxy {i}"), "Galaxies", "Spiral Galaxy"));
        }

        let mut personalized = 0;
        let mut exploration = 0;
        for step in 0..12 {
            let pick = profile
                .select_next_candidate(&unseen, 16.0 / 9.0, &[], None, now)
                .unwrap();
            unseen.retain(|w| w.id != pick.wallpaper.id);
            if step % 4 == 3 {
                assert!(pick.is_exploration);
                assert!(!pick.wallpaper.categories.contains(&"Nebulae".to_string()));
                exploration += 1;
            } else {
                assert!(!pick.is_exploration);
                assert!(pick.wallpaper.categories.contains(&"Nebulae".to_string()));
                personalized += 1;
            }
        }
        assert_eq!(personalized, 9);
        assert_eq!(exploration, 3);
    }

    #[test]
    fn starter_deck_has_12_diverse_items() {
        let deck = iconic_starter_deck();
        assert_eq!(deck.len(), 12);
        assert!(deck.iter().all(|w| w.description.is_some() && !w.objects.is_empty()));
    }
}
