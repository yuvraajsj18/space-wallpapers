const invoke = window.__TAURI__.core.invoke;
const listen = window.__TAURI__.event.listen;

const els = {
  onboardingView: document.getElementById("onboardingView"),
  skipOnboardingBtn: document.getElementById("skipOnboardingBtn"),
  onboardingGrid: document.getElementById("onboardingGrid"),
  onboardingProgressBars: document.getElementById("onboardingProgressBars"),
  onboardingProgressText: document.getElementById("onboardingProgressText"),
  onboardingSelectedCount: document.getElementById("onboardingSelectedCount"),
  finishOnboardingBtn: document.getElementById("finishOnboardingBtn"),

  cinemaShell: document.getElementById("cinemaShell"),
  brandHomeBtn: document.getElementById("brandHomeBtn"),
  navHomeBtn: document.getElementById("navHomeBtn"),
  navMyListBtn: document.getElementById("navMyListBtn"),
  navSearchBtn: document.getElementById("navSearchBtn"),
  favoritesCount: document.getElementById("favoritesCount"),
  openSearchBtn: document.getElementById("openSearchBtn"),
  scheduleMenuBtn: document.getElementById("scheduleMenuBtn"),
  scheduleDot: document.getElementById("scheduleDot"),
  scheduleBadgeText: document.getElementById("scheduleBadgeText"),
  settingsPopover: document.getElementById("settingsPopover"),
  frequencySelect: document.getElementById("frequencySelect"),
  displaySelect: document.getElementById("displaySelect"),
  pauseDivider: document.getElementById("pauseDivider"),
  pauseRow: document.getElementById("pauseRow"),
  pauseSubtext: document.getElementById("pauseSubtext"),
  pauseBtn: document.getElementById("pauseBtn"),
  refineTasteBtn: document.getElementById("refineTasteBtn"),

  updateBanner: document.getElementById("updateBanner"),
  updateTitle: document.getElementById("updateTitle"),
  updateSub: document.getElementById("updateSub"),
  installUpdateBtn: document.getElementById("installUpdateBtn"),
  errorBanner: document.getElementById("errorBanner"),
  errorText: document.getElementById("errorText"),
  retryBtn: document.getElementById("retryBtn"),

  homeTab: document.getElementById("homeTab"),
  myListTab: document.getElementById("myListTab"),
  searchTab: document.getElementById("searchTab"),

  previewImg: document.getElementById("previewImg"),
  heroLiveDot: document.getElementById("heroLiveDot"),
  heroLiveLabel: document.getElementById("heroLiveLabel"),
  statusText: document.getElementById("statusText"),
  heroMetaStrip: document.getElementById("heroMetaStrip"),
  imageTitle: document.getElementById("imageTitle"),
  heroDescription: document.getElementById("heroDescription"),
  nextBtn: document.getElementById("nextBtn"),
  nextSpinner: document.getElementById("nextSpinner"),
  nextBtnLabel: document.getElementById("nextBtnLabel"),
  heroMoreInfoBtn: document.getElementById("heroMoreInfoBtn"),
  favoriteBtn: document.getElementById("favoriteBtn"),
  downloadBtn: document.getElementById("downloadBtn"),
  shareHeroBtn: document.getElementById("shareHeroBtn"),
  openDetailsBtn: document.getElementById("openDetailsBtn"),
  heroPostXBtn: document.getElementById("heroPostXBtn"),
  creditRow: document.getElementById("creditRow"),

  pickedRail: document.getElementById("pickedRail"),
  pickedRailTitle: document.getElementById("pickedRailTitle"),
  pickedRailSub: document.getElementById("pickedRailSub"),
  pickedTrack: document.getElementById("pickedTrack"),
  becauseRail: document.getElementById("becauseRail"),
  becauseRailTitle: document.getElementById("becauseRailTitle"),
  becauseTrack: document.getElementById("becauseTrack"),
  exploreRail: document.getElementById("exploreRail"),
  exploreTrack: document.getElementById("exploreTrack"),
  myListHomeRail: document.getElementById("myListHomeRail"),
  myListHomeTrack: document.getElementById("myListHomeTrack"),
  seeAllFavoritesBtn: document.getElementById("seeAllFavoritesBtn"),

  gallerySubtitle: document.getElementById("gallerySubtitle"),
  galleryGrid: document.getElementById("galleryGrid"),
  galleryEmpty: document.getElementById("galleryEmpty"),

  searchInput: document.getElementById("searchInput"),
  searchSpinner: document.getElementById("searchSpinner"),
  searchChips: document.getElementById("searchChips"),
  searchDirectBanner: document.getElementById("searchDirectBanner"),
  searchDirectLabel: document.getElementById("searchDirectLabel"),
  searchDirectBtn: document.getElementById("searchDirectBtn"),
  searchGrid: document.getElementById("searchGrid"),
  searchEmpty: document.getElementById("searchEmpty"),
  searchEmptyTitle: document.getElementById("searchEmptyTitle"),
  searchEmptyCopy: document.getElementById("searchEmptyCopy"),
  searchStatus: document.getElementById("searchStatus"),
  ceisiumLinkBtn: document.getElementById("ceisiumLinkBtn"),

  detailModalBackdrop: document.getElementById("detailModalBackdrop"),
  modalCloseBtn: document.getElementById("modalCloseBtn"),
  modalHeroImg: document.getElementById("modalHeroImg"),
  modalObjectEyebrow: document.getElementById("modalObjectEyebrow"),
  modalTitle: document.getElementById("modalTitle"),
  modalApplyBtn: document.getElementById("modalApplyBtn"),
  modalOnDesktopPill: document.getElementById("modalOnDesktopPill"),
  modalFavBtn: document.getElementById("modalFavBtn"),
  modalDownloadBtn: document.getElementById("modalDownloadBtn"),
  modalPostXBtn: document.getElementById("modalPostXBtn"),
  modalMetaRow: document.getElementById("modalMetaRow"),
  modalDescription: document.getElementById("modalDescription"),
  modalRevealBtn: document.getElementById("modalRevealBtn"),
  modalFacts: document.getElementById("modalFacts"),
  modalOfficialBtn: document.getElementById("modalOfficialBtn"),

  toast: document.getElementById("toast"),
  toastText: document.getElementById("toastText"),
  toastAction: document.getElementById("toastAction"),
};

let latestState = null;
let tasteRecs = null;
let favoritesCache = [];
let catalogCache = null;
let catalogLoading = false;
let activeTab = "home";
let selectedOnboardingIds = [];
let activeModalItem = null;
let searchCategory = "";
let currentDirectId = null;
let searchDebounceTimer = null;
let searchReqSeq = 0;
let isInstallingUpdate = false;
let toastTimer = null;

function qualityBadge(w, h) {
  if (!w || !h) return null;
  if (w >= 3840 || h >= 2160) return "4K UHD";
  if (w >= 2560 || h >= 1440) return "QHD";
  return "HD";
}

function formatObjectType(raw) {
  if (!raw) return null;
  const trimmed = raw.trim();
  if (!trimmed || !trimmed.includes(":")) return trimmed || null;
  let primary = trimmed;
  for (const prefix of ["Local Universe", "Milky Way", "Early Universe", "Solar System", "Unspecified"]) {
    const idx = primary.toLowerCase().indexOf(` ${prefix.toLowerCase()} :`);
    if (idx > 0) primary = primary.slice(0, idx);
  }
  const noise = new Set([
    "local universe", "milky way", "early universe", "solar system", "unspecified",
    "type", "appearance", "grouping", "activity", "circumstellar material", "agn",
  ]);
  const parts = primary
    .split(":")
    .map((s) => s.trim())
    .filter((s) => s && !noise.has(s.toLowerCase()));
  if (parts.length === 0) return trimmed;
  if (parts.length === 1) return parts[0];
  const [base, detail, third] = parts;
  const baseL = base.toLowerCase();
  const detailL = detail.toLowerCase();
  if (detailL.includes("remnant") || detailL.includes("nebula") || detailL.includes("galaxy") || detailL.includes("quasar")) {
    return detail;
  }
  if (baseL === "star" && detailL === "cluster") {
    return third ? `${third} Star Cluster` : "Star Cluster";
  }
  if (["galaxy", "nebula", "star", "planet"].includes(baseL)) {
    return `${detail} ${base}`;
  }
  return parts.slice(0, 2).join(" · ");
}

function frequencyShortLabel(freq) {
  switch (freq) {
    case "manual": return "Manual";
    case "every5Minutes": return "5 min";
    case "every15Minutes": return "15 min";
    case "hourly": return "Every hour";
    case "daily": return "Daily";
    default: return "Every hour";
  }
}

function formatStatus(state) {
  if (!state) return "";
  const { frequency, isPaused } = state.settings;
  if (frequency === "manual") return "Auto-change off";
  if (isPaused) return "Paused";
  if (!state.nextChangeEpochSecs) return "Scheduled";
  const remaining = state.nextChangeEpochSecs - Math.floor(Date.now() / 1000);
  if (remaining <= 45) return "Changing shortly…";
  const mins = Math.round(remaining / 60);
  if (mins < 60) return `Next in ${mins} min`;
  const hrs = Math.round(mins / 60);
  return `Next in ${hrs} hr`;
}

function showToast(text, actionLabel = null, onAction = null) {
  clearTimeout(toastTimer);
  els.toastText.textContent = text;
  if (actionLabel && onAction) {
    els.toastAction.textContent = actionLabel;
    els.toastAction.hidden = false;
    els.toastAction.onclick = () => {
      onAction();
      els.toast.hidden = true;
    };
  } else {
    els.toastAction.hidden = true;
    els.toastAction.onclick = null;
  }
  els.toast.hidden = false;
  toastTimer = setTimeout(() => {
    els.toast.hidden = true;
  }, 4000);
}

function setActiveTab(tab) {
  activeTab = tab;
  els.homeTab.hidden = tab !== "home";
  els.myListTab.hidden = tab !== "myList";
  els.searchTab.hidden = tab !== "search";

  els.navHomeBtn.classList.toggle("is-active", tab === "home");
  els.navMyListBtn.classList.toggle("is-active", tab === "myList");
  els.navSearchBtn.classList.toggle("is-active", tab === "search");
  els.openSearchBtn.hidden = tab === "search";

  if (tab === "myList") {
    loadFavorites();
  } else if (tab === "search") {
    els.searchInput.focus();
    ensureCatalogLoaded().then(() => runDesktopSearch(els.searchInput.value));
  }
}

// ---- Main State Render ----

function render(state) {
  latestState = state;
  const needsOnboarding = Boolean(state.needsTasteOnboarding);
  els.onboardingView.hidden = !needsOnboarding;
  els.cinemaShell.hidden = needsOnboarding;

  if (needsOnboarding) {
    renderOnboarding();
    return;
  }

  // Top nav schedule pill & popover
  const isManual = state.settings.frequency === "manual";
  const isActiveAuto = !isManual && !state.settings.isPaused;
  els.scheduleDot.classList.toggle("is-muted", !isActiveAuto);
  els.scheduleBadgeText.textContent = isManual
    ? "Manual"
    : state.settings.isPaused
      ? "Paused"
      : frequencyShortLabel(state.settings.frequency);
  els.frequencySelect.value = state.settings.frequency;
  els.displaySelect.value = state.settings.displayScope;
  els.pauseDivider.hidden = isManual;
  els.pauseRow.hidden = isManual;
  els.pauseBtn.textContent = state.settings.isPaused ? "Resume" : "Pause";
  els.pauseSubtext.textContent = state.settings.isPaused
    ? "Paused until you resume"
    : "75% tailored · 25% discovery";

  // Error banner
  if (state.errorMessage) {
    els.errorText.textContent = state.errorMessage;
    els.errorBanner.hidden = false;
    els.retryBtn.disabled = state.isLoading;
  } else {
    els.errorBanner.hidden = true;
  }

  // Favorites count badge
  const favCount = (state.favoriteIds || []).length;
  els.favoritesCount.hidden = favCount === 0;
  els.favoritesCount.textContent = `(${favCount})`;

  // Hero Billboard
  const img = state.currentImage;
  const fallbackPreview = tasteRecs?.starterDeck?.[0]?.src || null;
  if (state.previewDataUrl) {
    els.previewImg.src = state.previewDataUrl;
    els.previewImg.hidden = false;
  } else if (fallbackPreview) {
    els.previewImg.src = fallbackPreview;
    els.previewImg.hidden = false;
  } else {
    els.previewImg.hidden = true;
  }

  els.heroLiveDot.classList.toggle("is-loading", Boolean(state.isLoading));
  els.heroLiveLabel.textContent = state.isLoading ? "UPDATING DESKTOP" : "ON YOUR DESKTOP";
  els.statusText.textContent = formatStatus(state);

  els.nextBtn.disabled = state.isLoading;
  els.nextSpinner.hidden = !state.isLoading;
  els.nextBtnLabel.textContent = state.isLoading ? "Fetching…" : "Next Wallpaper";

  els.heroMetaStrip.replaceChildren();
  if (img) {
    if (state.currentMatchPercent) {
      const m = document.createElement("span");
      m.className = "match-tag";
      m.textContent = `${state.currentMatchPercent}% Match`;
      els.heroMetaStrip.appendChild(m);
    }
    if (img.objects && img.objects.length > 0) {
      const pill = document.createElement("span");
      pill.className = "object-pill";
      pill.textContent = img.objects[0];
      els.heroMetaStrip.appendChild(pill);
    }
    const textParts = [formatObjectType(img.objectType), img.constellation, img.dateCaptured].filter(Boolean);
    textParts.forEach((part, idx) => {
      if (idx > 0) {
        const sep = document.createElement("span");
        sep.className = "meta-sep";
        sep.textContent = "·";
        els.heroMetaStrip.appendChild(sep);
      }
      const sp = document.createElement("span");
      sp.textContent = part;
      els.heroMetaStrip.appendChild(sp);
    });
    const badge = qualityBadge(img.width, img.height);
    if (badge) {
      const q = document.createElement("span");
      q.className = "quality-tag";
      q.textContent = badge;
      els.heroMetaStrip.appendChild(q);
    }

    els.imageTitle.textContent = img.title;
    els.heroDescription.textContent =
      img.summary ||
      "Verified full-resolution Hubble Space Telescope observation from the official ESA/Hubble archive.";
    if (els.creditRow) {
      els.creditRow.textContent = img.credit;
      els.creditRow.hidden = true;
    }

    const hasFile = Boolean(state.currentLocalFile);
    els.heroMoreInfoBtn.hidden = false;
    els.favoriteBtn.hidden = !hasFile;
    els.downloadBtn.hidden = !hasFile;
    els.shareHeroBtn.hidden = false;
    els.openDetailsBtn.hidden = false;
    els.heroPostXBtn.hidden = false;

    const fav = Boolean(state.isCurrentFavorite);
    els.favoriteBtn.classList.toggle("is-active", fav);
    els.favoriteBtn.setAttribute("aria-pressed", String(fav));
    els.favoriteBtn.title = fav ? "Remove from My List" : "Add to My List";
  } else {
    els.imageTitle.textContent = "Hubble Space Telescope";
    els.heroDescription.textContent =
      "Real high-resolution photographs from the ESA/Hubble archive, personally curated on your device.";
    if (els.creditRow) els.creditRow.hidden = true;
    els.heroMoreInfoBtn.hidden = true;
    els.favoriteBtn.hidden = true;
    els.downloadBtn.hidden = true;
    els.shareHeroBtn.hidden = true;
    els.openDetailsBtn.hidden = true;
    els.heroPostXBtn.hidden = true;
  }

  refreshRecommendations();
  if (favCount > 0) {
    loadFavorites();
  } else {
    favoritesCache = [];
    renderMyListHomeRail();
  }
}

// ---- Netflix Cold-Start Onboarding ----

function renderOnboarding() {
  const deck = tasteRecs?.starterDeck || [];
  const count = selectedOnboardingIds.length;
  const remaining = Math.max(0, 3 - count);
  const canFinish = count >= 3;

  const bars = els.onboardingProgressBars.querySelectorAll(".progress-bar");
  bars.forEach((bar, idx) => bar.classList.toggle("is-filled", idx < count));
  els.onboardingProgressText.textContent = canFinish
    ? `${count} chosen · Ready to start`
    : `${count} of 3 minimum chosen`;
  els.onboardingProgressText.classList.toggle("is-ready", canFinish);

  els.onboardingSelectedCount.textContent = count > 0 ? `${count} selected` : "";
  els.finishOnboardingBtn.disabled = !canFinish;
  els.finishOnboardingBtn.textContent = canFinish
    ? "Finished"
    : count === 0
      ? "Pick 3 to Continue"
      : `Pick ${remaining} more`;

  els.onboardingGrid.replaceChildren();
  for (const item of deck) {
    const isSel = selectedOnboardingIds.includes(item.id);
    const tile = document.createElement("button");
    tile.type = "button";
    tile.className = `onboarding-tile${isSel ? " is-selected" : ""}`;
    tile.setAttribute("aria-pressed", String(isSel));

    const img = document.createElement("img");
    img.src = item.thumbUrl || item.src || `https://cdn.esahubble.org/archives/images/thumb300y/${item.id}.jpg`;
    img.alt = item.title;
    img.loading = "lazy";

    const grad = document.createElement("div");
    grad.className = "onboarding-tile-grad";

    const check = document.createElement("div");
    check.className = "onboarding-tile-check";
    check.innerHTML = `<span class="onboarding-thumb-badge"><svg viewBox="0 0 24 24" width="22" height="22" fill="currentColor" aria-hidden="true"><path d="M2 21h4V9H2v12zm20-11c0-1.1-.9-2-2-2h-6.31l.95-4.57.03-.32c0-.41-.17-.79-.44-1.06L13.17 1 6.59 7.59C6.22 7.95 6 8.45 6 9v10c0 1.1.9 2 2 2h9c.83 0 1.54-.5 1.84-1.22l3.02-7.05c.09-.23.14-.47.14-.73v-2z"/></svg></span>`;

    const meta = document.createElement("div");
    meta.className = "onboarding-tile-meta";
    const obj = document.createElement("span");
    obj.className = "onboarding-tile-obj";
    obj.textContent = item.objects?.[0] || item.categories?.[0] || "Hubble";
    const title = document.createElement("span");
    title.className = "onboarding-tile-title";
    title.textContent = item.title;
    meta.append(obj, title);

    tile.append(img, grad, check, meta);
    tile.addEventListener("click", () => {
      const idx = selectedOnboardingIds.indexOf(item.id);
      if (idx >= 0) selectedOnboardingIds.splice(idx, 1);
      else selectedOnboardingIds.push(item.id);
      renderOnboarding();
    });
    els.onboardingGrid.appendChild(tile);
  }
}

els.skipOnboardingBtn.addEventListener("click", async () => {
  const snap = await invoke("skip_taste_onboarding");
  render(snap);
});

els.finishOnboardingBtn.addEventListener("click", async () => {
  if (selectedOnboardingIds.length < 3) return;
  const deck = tasteRecs?.starterDeck || [];
  const chosen = selectedOnboardingIds
    .map((id) => deck.find((item) => item.id === id))
    .filter(Boolean);
  els.finishOnboardingBtn.disabled = true;
  els.finishOnboardingBtn.textContent = "Setting up…";
  const snap = await invoke("complete_taste_onboarding", { selected: chosen });
  selectedOnboardingIds = [];
  render(snap);
});

// ---- Netflix Horizontal Browse Rails ----

async function refreshRecommendations() {
  try {
    tasteRecs = await invoke("get_taste_recommendations");
    if (latestState?.needsTasteOnboarding) {
      renderOnboarding();
      return;
    }
    renderHomeRails();
  } catch {
    // non-fatal
  }
}

function buildCatalogCard(item, matchPct = null) {
  const isCurrent = latestState?.currentImage?.id?.toLowerCase() === item.id.toLowerCase();
  const card = document.createElement("article");
  card.className = `rail-card${isCurrent ? " is-current" : ""}`;
  card.dataset.id = item.id;

  const thumb = document.createElement("div");
  thumb.className = "rail-thumb";

  const img = document.createElement("img");
  img.src = item.thumbUrl || item.src || `https://cdn.esahubble.org/archives/images/thumb300y/${item.id}.jpg`;
  img.alt = item.title;
  img.loading = "lazy";
  thumb.appendChild(img);

  if (isCurrent) {
    const badge = document.createElement("span");
    badge.className = "rail-badge rail-badge--desktop";
    badge.textContent = "ON DESKTOP";
    thumb.appendChild(badge);
  } else if (matchPct) {
    const badge = document.createElement("span");
    badge.className = "rail-badge";
    badge.textContent = `${matchPct}% Match`;
    thumb.appendChild(badge);
  }

  const hover = document.createElement("div");
  hover.className = "rail-hover-actions";
  if (!isCurrent) {
    const setBtn = document.createElement("button");
    setBtn.type = "button";
    setBtn.className = "btn btn-white-pill btn-compact";
    setBtn.textContent = "Set";
    setBtn.addEventListener("click", async (e) => {
      e.stopPropagation();
      if (latestState?.isLoading) return;
      const snap = await invoke("apply_catalog_wallpaper", { wallpaper: item });
      render(snap);
    });
    hover.appendChild(setBtn);
  }

  const infoBtn = document.createElement("button");
  infoBtn.type = "button";
  infoBtn.className = "circle-btn";
  infoBtn.title = "View galaxy details & description";
  infoBtn.innerHTML = `<svg viewBox="0 0 16 16" width="13" height="13" fill="none" stroke="currentColor" stroke-width="1.7"><circle cx="8" cy="8" r="6.25"/><path d="M8 7v4M8 4.8h.01" stroke-linecap="round"/></svg>`;
  infoBtn.addEventListener("click", (e) => {
    e.stopPropagation();
    openDetailModalFromCatalog(item, matchPct);
  });
  hover.appendChild(infoBtn);
  thumb.appendChild(hover);
  thumb.addEventListener("click", () => openDetailModalFromCatalog(item, matchPct));

  const meta = document.createElement("div");
  meta.className = "rail-meta";
  const title = document.createElement("div");
  title.className = "rail-title";
  title.textContent = item.title;
  title.title = item.title;

  const obj = document.createElement("div");
  obj.className = "rail-obj";
  const parts = [item.objects?.[0], formatObjectType(item.objectType) || item.categories?.[0], item.constellation].filter(Boolean);
  obj.textContent = parts.join(" · ") || item.year || item.id;
  meta.append(title, obj);

  card.append(thumb, meta);
  return card;
}

function renderHomeRails() {
  if (!tasteRecs) return;
  const matchMap = tasteRecs.matchById || {};

  // Picked for You
  const picked = tasteRecs.pickedForYou || [];
  els.pickedRail.hidden = picked.length === 0;
  els.pickedRailTitle.textContent = latestState?.hasTasteSignals
    ? "Picked for You"
    : "Featured Hubble Observations";
  els.pickedRailSub.hidden = !latestState?.hasTasteSignals;
  els.pickedTrack.replaceChildren(...picked.map((w) => buildCatalogCard(w, matchMap[w.id])));

  // Because You Like <Category>
  const because = tasteRecs.becauseYouLiked || [];
  if (tasteRecs.becauseYouLikedTitle && because.length > 0) {
    els.becauseRail.hidden = false;
    els.becauseRailTitle.textContent = `Because You Like ${tasteRecs.becauseYouLikedTitle}`;
    els.becauseTrack.replaceChildren(...because.map((w) => buildCatalogCard(w, matchMap[w.id])));
  } else {
    els.becauseRail.hidden = true;
  }

  // Explore Something New (25% discovery spirit)
  const explore = tasteRecs.exploreNew || [];
  els.exploreRail.hidden = explore.length === 0;
  els.exploreTrack.replaceChildren(...explore.map((w) => buildCatalogCard(w, matchMap[w.id])));
}

// ---- My List (Favorites) ----

async function loadFavorites() {
  try {
    favoritesCache = await invoke("list_favorites");
    renderMyListHomeRail();
    renderFavoritesGrid();
  } catch {
    // ignore
  }
}

function buildFavoriteCard(fav) {
  const imgData = fav.image;
  const isCurrent = latestState?.currentImage?.id === fav.id;
  const card = document.createElement("article");
  card.className = `rail-card${isCurrent ? " is-current" : ""}`;

  const thumb = document.createElement("div");
  thumb.className = "rail-thumb";
  const img = document.createElement("img");
  img.src = fav.thumbnailDataUrl || `https://cdn.esahubble.org/archives/images/thumb300y/${fav.id}.jpg`;
  img.alt = imgData.title;
  thumb.appendChild(img);

  if (isCurrent) {
    const badge = document.createElement("span");
    badge.className = "rail-badge rail-badge--desktop";
    badge.textContent = "ON DESKTOP";
    thumb.appendChild(badge);
  }

  const hover = document.createElement("div");
  hover.className = "rail-hover-actions";
  if (!isCurrent) {
    const setBtn = document.createElement("button");
    setBtn.type = "button";
    setBtn.className = "btn btn-white-pill btn-compact";
    setBtn.textContent = "Set";
    setBtn.addEventListener("click", async (e) => {
      e.stopPropagation();
      const snap = await invoke("apply_favorite", { id: fav.id });
      render(snap);
    });
    hover.appendChild(setBtn);
  }
  const infoBtn = document.createElement("button");
  infoBtn.type = "button";
  infoBtn.className = "circle-btn";
  infoBtn.title = "View details";
  infoBtn.innerHTML = `<svg viewBox="0 0 16 16" width="13" height="13" fill="none" stroke="currentColor" stroke-width="1.7"><circle cx="8" cy="8" r="6.25"/><path d="M8 7v4M8 4.8h.01" stroke-linecap="round"/></svg>`;
  infoBtn.addEventListener("click", (e) => {
    e.stopPropagation();
    openDetailModalFromImage(imgData, fav.thumbnailDataUrl, null, false);
  });
  hover.appendChild(infoBtn);
  thumb.appendChild(hover);
  thumb.addEventListener("click", () => openDetailModalFromImage(imgData, fav.thumbnailDataUrl, null, false));

  const meta = document.createElement("div");
  meta.className = "rail-meta";
  const title = document.createElement("div");
  title.className = "rail-title";
  title.textContent = imgData.title;
  const sub = document.createElement("div");
  sub.className = "rail-obj";
  sub.textContent = imgData.objects?.[0] || formatObjectType(imgData.objectType) || "Saved Favorite";
  meta.append(title, sub);

  card.append(thumb, meta);
  return card;
}

function renderMyListHomeRail() {
  els.myListHomeRail.hidden = favoritesCache.length === 0;
  els.myListHomeTrack.replaceChildren(...favoritesCache.slice(0, 12).map(buildFavoriteCard));
}

function renderFavoritesGrid() {
  const n = favoritesCache.length;
  els.gallerySubtitle.textContent =
    n === 0 ? "Wallpapers you save show up here" : n === 1 ? "1 saved wallpaper" : `${n} saved wallpapers`;
  els.galleryEmpty.hidden = n > 0;
  els.galleryGrid.hidden = n === 0;
  els.galleryGrid.replaceChildren(...favoritesCache.map(buildFavoriteCard));
}

// ---- Netflix Detail Modal ----

function openDetailModalFromImage(image, previewSrc, matchPct, isLocalCurrent) {
  activeModalItem = {
    id: image.id,
    title: image.title,
    summary: image.summary,
    credit: image.credit,
    year: image.dateCaptured,
    width: image.width,
    height: image.height,
    objects: image.objects || [],
    objectType: image.objectType,
    constellation: image.constellation,
    categories: image.categories || [],
    previewSrc: previewSrc || `https://cdn.esahubble.org/archives/images/wallpaper5/${image.id}.jpg`,
    detailsUrl: image.detailsUrl,
    isLocalCurrent,
    catalogWallpaper: null,
    matchPct,
  };
  renderDetailModal();
}

function openDetailModalFromCatalog(item, matchPct = null) {
  activeModalItem = {
    id: item.id,
    title: item.title,
    summary: item.description,
    credit: item.credit,
    year: item.year,
    width: item.width,
    height: item.height,
    objects: item.objects || [],
    objectType: item.objectType,
    constellation: item.constellation,
    categories: item.categories || [],
    previewSrc: item.src || item.thumbUrl || `https://cdn.esahubble.org/archives/images/wallpaper5/${item.id}.jpg`,
    detailsUrl: item.detailsUrl || `https://esahubble.org/images/${item.id}/`,
    isLocalCurrent: latestState?.currentImage?.id?.toLowerCase() === item.id.toLowerCase(),
    catalogWallpaper: item,
    matchPct,
  };
  renderDetailModal();
}

function renderDetailModal() {
  if (!activeModalItem) return;
  const item = activeModalItem;
  const isCurrent = latestState?.currentImage?.id?.toLowerCase() === item.id.toLowerCase();
  const isFav = (latestState?.favoriteIds || []).some((f) => f.toLowerCase() === item.id.toLowerCase());

  els.modalHeroImg.src = item.previewSrc;
  els.modalTitle.textContent = item.title;
  if (item.objects.length > 0) {
    els.modalObjectEyebrow.textContent = item.objects[0];
    els.modalObjectEyebrow.hidden = false;
  } else {
    els.modalObjectEyebrow.hidden = true;
  }

  els.modalApplyBtn.hidden = isCurrent;
  els.modalOnDesktopPill.hidden = !isCurrent;

  const canFavOrDownload = isCurrent && Boolean(latestState?.currentLocalFile);
  els.modalFavBtn.hidden = !canFavOrDownload;
  els.modalFavBtn.classList.toggle("is-active", isFav);
  els.modalDownloadBtn.hidden = !canFavOrDownload;
  els.modalRevealBtn.hidden = !canFavOrDownload;
  els.modalPostXBtn.hidden = false;

  els.modalMetaRow.replaceChildren();
  if (item.matchPct) {
    const m = document.createElement("span");
    m.className = "match-tag";
    m.textContent = `${item.matchPct}% Match`;
    els.modalMetaRow.appendChild(m);
  }
  if (item.year) {
    const y = document.createElement("span");
    y.textContent = item.year;
    els.modalMetaRow.appendChild(y);
  }
  const badge = qualityBadge(item.width, item.height);
  if (badge) {
    const q = document.createElement("span");
    q.className = "quality-tag";
    q.textContent = badge;
    els.modalMetaRow.appendChild(q);
  }
  if (item.width && item.height) {
    const r = document.createElement("span");
    r.textContent = `${item.width} × ${item.height}`;
    els.modalMetaRow.appendChild(r);
  }

  els.modalDescription.textContent =
    item.summary ||
    "Verified full-resolution Hubble Space Telescope observation from the official ESA/Hubble archive.";

  els.modalFacts.replaceChildren();
  const facts = [
    ["Object", item.objects.join(", ")],
    ["Type", formatObjectType(item.objectType)],
    ["Constellation", item.constellation],
    ["Categories", item.categories.join(", ")],
    ["Archive ID", item.id],
    ["Credit", item.credit],
  ];
  for (const [label, value] of facts) {
    if (!value) continue;
    const row = document.createElement("div");
    const l = document.createElement("span");
    l.className = "modal-fact-label";
    l.textContent = `${label}: `;
    const v = document.createElement("span");
    v.className = "modal-fact-value";
    v.textContent = value;
    row.append(l, v);
    els.modalFacts.appendChild(row);
  }

  els.detailModalBackdrop.hidden = false;
}

function closeDetailModal() {
  els.detailModalBackdrop.hidden = true;
  activeModalItem = null;
}

els.modalCloseBtn.addEventListener("click", closeDetailModal);
els.detailModalBackdrop.addEventListener("click", (e) => {
  if (e.target === els.detailModalBackdrop) closeDetailModal();
});
els.modalApplyBtn.addEventListener("click", async () => {
  if (!activeModalItem || latestState?.isLoading) return;
  const item = activeModalItem;
  closeDetailModal();
  const snap = item.catalogWallpaper
    ? await invoke("apply_catalog_wallpaper", { wallpaper: item.catalogWallpaper })
    : await invoke("apply_wallpaper_by_id", { id: item.id });
  render(snap);
});
els.modalFavBtn.addEventListener("click", async () => {
  const snap = await invoke("toggle_favorite");
  render(snap);
  renderDetailModal();
});
els.modalDownloadBtn.addEventListener("click", async () => {
  try {
    await invoke("download_current");
    showToast("Saved to Downloads", "Show", () => invoke("reveal_last_download"));
  } catch (err) {
    showToast(String(err));
  }
});
els.modalRevealBtn.addEventListener("click", () => invoke("reveal_current_file"));
els.modalOfficialBtn.addEventListener("click", () => {
  if (activeModalItem?.detailsUrl) {
    invoke("open_external_link", { url: activeModalItem.detailsUrl }).catch(() => {});
  }
});
els.modalPostXBtn.addEventListener("click", () => {
  if (activeModalItem) openPostOnX(activeModalItem);
});

// ---- Search / Explore ----

function extractDirectId(input) {
  const trimmed = (input || "").trim();
  if (!trimmed) return null;
  const m = /(?:https?:\/\/(?:www\.)?spacewall\.app\/w\/|spacewall:\/\/w\/|esahubble\.org\/images\/)([a-z0-9_-]{1,48})/i.exec(trimmed);
  if (m) return m[1];
  if (/^(?:heic|potw|potm|opo|ann|stsci-h-p|hubble)[a-z0-9_-]{2,40}$/i.test(trimmed)) return trimmed;
  return null;
}

function localSearchCatalog(query, category) {
  const all = catalogCache?.wallpapers || tasteRecs?.starterDeck || [];
  const catLower = (category || "").trim().toLowerCase();
  const filtered = catLower
    ? all.filter((w) => (w.categories || []).some((c) => c.toLowerCase() === catLower))
    : all;
  const q = (query || "").trim().toLowerCase();
  if (!q) return filtered.slice(0, 36);
  return filtered
    .filter((w) => {
      const hay = [
        w.id,
        w.title,
        w.constellation,
        w.objectType,
        w.description,
        ...(w.objects || []),
        ...(w.categories || []),
      ]
        .filter(Boolean)
        .join(" ")
        .toLowerCase();
      return hay.includes(q);
    })
    .slice(0, 36);
}

function renderSearchChips() {
  const cats = (catalogCache?.categories || []).slice(0, 8);
  els.searchChips.replaceChildren();
  const allChip = document.createElement("button");
  allChip.type = "button";
  allChip.className = "search-chip";
  allChip.textContent = "All";
  allChip.setAttribute("aria-selected", String(!searchCategory));
  allChip.addEventListener("click", () => {
    searchCategory = "";
    renderSearchChips();
    runDesktopSearch(els.searchInput.value, true);
  });
  els.searchChips.appendChild(allChip);

  for (const c of cats) {
    const chip = document.createElement("button");
    chip.type = "button";
    chip.className = "search-chip";
    chip.textContent = c.name;
    chip.setAttribute("aria-selected", String(searchCategory === c.name));
    chip.addEventListener("click", () => {
      searchCategory = searchCategory === c.name ? "" : c.name;
      renderSearchChips();
      runDesktopSearch(els.searchInput.value, true);
    });
    els.searchChips.appendChild(chip);
  }
}

function renderSearchGrid(items, statusText) {
  els.searchStatus.textContent = statusText;
  const directId = extractDirectId(els.searchInput.value);
  if (directId && !items.some((w) => w.id.toLowerCase() === directId.toLowerCase())) {
    currentDirectId = directId;
    els.searchDirectLabel.textContent = `Detected Hubble ID: ${directId}`;
    els.searchDirectBanner.hidden = false;
  } else {
    currentDirectId = null;
    els.searchDirectBanner.hidden = true;
  }

  els.searchEmpty.hidden = items.length > 0;
  els.searchGrid.hidden = items.length === 0;
  const matchMap = tasteRecs?.matchById || {};
  els.searchGrid.replaceChildren(...items.map((w) => buildCatalogCard(w, matchMap[w.id])));
}

async function ensureCatalogLoaded() {
  if (catalogCache || catalogLoading) return;
  catalogLoading = true;
  els.searchStatus.textContent = "Loading Hubble catalog…";
  try {
    catalogCache = await invoke("get_catalog", { forceRefresh: false });
    renderSearchChips();
  } catch {
    els.searchStatus.textContent = "Offline — paste a Hubble ID or try again";
  } finally {
    catalogLoading = false;
  }
}

function runDesktopSearch(rawQuery, immediateRemote = false) {
  const q = (rawQuery || "").trim();
  const localHits = localSearchCatalog(q, searchCategory);
  renderSearchGrid(localHits, q ? `${localHits.length} quick matches` : `${catalogCache?.count || localHits.length} Hubble observations`);

  clearTimeout(searchDebounceTimer);
  if (q.length < 2) {
    els.searchSpinner.hidden = true;
    return;
  }
  const seq = ++searchReqSeq;
  searchDebounceTimer = setTimeout(async () => {
    els.searchSpinner.hidden = false;
    try {
      const res = await invoke("search_wallpapers", { query: q, category: searchCategory || null, limit: 36 });
      if (seq !== searchReqSeq) return;
      const results = Array.isArray(res?.results) ? res.results : [];
      const label =
        res?.provider === "ceisium"
          ? `${results.length} results via Ceisium${res.latencyMs ? ` · ${res.latencyMs}ms` : ""}`
          : `${results.length} results`;
      renderSearchGrid(results, label);
    } catch {
      // keep local results
    } finally {
      if (seq === searchReqSeq) els.searchSpinner.hidden = true;
    }
  }, immediateRemote ? 0 : 260);
}

// ---- Sharing & Post on X ----

function openPostOnX(image) {
  if (!image?.id || !/^[a-z0-9_-]{1,48}$/i.test(image.id)) return;
  const name = (image.title || "").trim().replace(/\s+/g, " ");
  const heading = name && [...name].length <= 90 ? `“${name}”\n\n` : "";
  const composer = new URL("https://x.com/intent/tweet");
  composer.searchParams.set("text", heading + "A Hubble wallpaper from Space Wall 🔭");
  composer.searchParams.set(
    "url",
    `https://spacewall.app/w/${image.id}?utm_source=x&utm_medium=social&utm_campaign=wallpaper&utm_content=desktop`
  );
  invoke("open_external_link", { url: composer.href }).catch(() => showToast("Could not open X"));
}

async function shareImage(image) {
  if (!image?.detailsUrl) return;
  try {
    await navigator.clipboard.writeText(image.detailsUrl);
    showToast("Wallpaper link copied");
  } catch {
    showToast("Could not copy link");
  }
}

// ---- Event Wiring ----

els.brandHomeBtn.addEventListener("click", () => setActiveTab("home"));
els.navHomeBtn.addEventListener("click", () => setActiveTab("home"));
els.navMyListBtn.addEventListener("click", () => setActiveTab("myList"));
els.navSearchBtn.addEventListener("click", () => setActiveTab("search"));
els.openSearchBtn.addEventListener("click", () => setActiveTab("search"));
els.seeAllFavoritesBtn.addEventListener("click", () => setActiveTab("myList"));

els.scheduleMenuBtn.addEventListener("click", (e) => {
  e.stopPropagation();
  const nextOpen = els.settingsPopover.hidden;
  els.settingsPopover.hidden = !nextOpen;
  els.scheduleMenuBtn.setAttribute("aria-expanded", String(nextOpen));
});

document.addEventListener("click", (e) => {
  if (!els.settingsPopover.hidden && !els.settingsPopover.contains(e.target) && !els.scheduleMenuBtn.contains(e.target)) {
    els.settingsPopover.hidden = true;
    els.scheduleMenuBtn.setAttribute("aria-expanded", "false");
  }
});

els.frequencySelect.addEventListener("change", async (e) => {
  render(await invoke("set_frequency", { frequency: e.target.value }));
});
els.displaySelect.addEventListener("change", async (e) => {
  render(await invoke("set_display_scope", { scope: e.target.value }));
});
els.pauseBtn.addEventListener("click", async () => {
  render(await invoke("toggle_paused"));
});
els.refineTasteBtn.addEventListener("click", async () => {
  els.settingsPopover.hidden = true;
  selectedOnboardingIds = [];
  render(await invoke("reopen_taste_onboarding"));
});

els.nextBtn.addEventListener("click", async () => render(await invoke("next_wallpaper")));
els.retryBtn.addEventListener("click", async () => render(await invoke("next_wallpaper")));

els.heroMoreInfoBtn.addEventListener("click", () => {
  if (latestState?.currentImage) {
    openDetailModalFromImage(
      latestState.currentImage,
      latestState.previewDataUrl,
      latestState.currentMatchPercent,
      true
    );
  }
});

els.favoriteBtn.addEventListener("click", async () => render(await invoke("toggle_favorite")));
els.downloadBtn.addEventListener("click", async () => {
  try {
    await invoke("download_current");
    showToast("Saved to Downloads", "Show", () => invoke("reveal_last_download"));
  } catch (err) {
    showToast(String(err));
  }
});
els.shareHeroBtn.addEventListener("click", () => shareImage(latestState?.currentImage));
els.openDetailsBtn.addEventListener("click", () => {
  if (latestState?.currentImage?.detailsUrl) {
    invoke("open_external_link", { url: latestState.currentImage.detailsUrl }).catch(() => {});
  }
});
els.heroPostXBtn.addEventListener("click", () => openPostOnX(latestState?.currentImage));

els.searchInput.addEventListener("input", () => runDesktopSearch(els.searchInput.value));
els.searchInput.addEventListener("keydown", (e) => {
  if (e.key === "Enter") {
    e.preventDefault();
    runDesktopSearch(els.searchInput.value, true);
  }
});
els.searchDirectBtn.addEventListener("click", async () => {
  if (!currentDirectId || latestState?.isLoading) return;
  const id = currentDirectId;
  setActiveTab("home");
  render(await invoke("apply_wallpaper_by_id", { id }));
});
els.ceisiumLinkBtn.addEventListener("click", () => {
  invoke("open_external_link", { url: "https://ceisium.com" }).catch(() => {});
});

window.addEventListener("keydown", async (e) => {
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "k") {
    e.preventDefault();
    setActiveTab("search");
  } else if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "r") {
    e.preventDefault();
    if (!latestState?.isLoading && !latestState?.needsTasteOnboarding) {
      render(await invoke("next_wallpaper"));
    }
  } else if (e.key === "Escape") {
    if (!els.detailModalBackdrop.hidden) {
      closeDetailModal();
    } else if (!els.settingsPopover.hidden) {
      els.settingsPopover.hidden = true;
    }
  }
});

listen("state-changed", (e) => {
  if (e.payload) render(e.payload);
});
listen("favorites-changed", loadFavorites);
listen("open-favorites", () => setActiveTab("myList"));
listen("open-search", () => setActiveTab("search"));

// Auto-update wiring
async function runUpdateCheck(manual = false) {
  if (isInstallingUpdate) return;
  try {
    const info = await invoke("check_for_update");
    if (info?.version) {
      els.updateTitle.textContent = `Space Wall ${info.version} available`;
      els.updateSub.textContent = info.notes || "Signed update ready to install";
      els.updateBanner.hidden = false;
    } else if (manual) {
      showToast("Space Wall is up to date");
    }
  } catch {
    if (manual) showToast("Unable to check for updates right now");
  }
}

els.installUpdateBtn?.addEventListener("click", async () => {
  if (isInstallingUpdate) return;
  isInstallingUpdate = true;
  els.installUpdateBtn.disabled = true;
  els.installUpdateBtn.textContent = "Downloading…";
  try {
    await invoke("install_update");
  } catch (err) {
    isInstallingUpdate = false;
    els.installUpdateBtn.disabled = false;
    els.installUpdateBtn.textContent = "Retry";
    els.updateSub.textContent = typeof err === "string" ? err : "Update failed";
  }
});

listen("trigger-update-check", () => runUpdateCheck(true));
setInterval(() => {
  if (latestState) els.statusText.textContent = formatStatus(latestState);
}, 30_000);
setTimeout(() => runUpdateCheck(false), 4_000);

// Initial boot
Promise.all([invoke("get_state"), invoke("get_taste_recommendations")])
  .then(([state, recs]) => {
    tasteRecs = recs;
    render(state);
  })
  .catch(() => {
    invoke("get_state").then(render);
  });
