const invoke = window.__TAURI__.core.invoke;
const listen = window.__TAURI__.event.listen;

const els = {
  previewImg: document.getElementById("previewImg"),
  previewPlaceholder: document.getElementById("previewPlaceholder"),
  placeholderSpinner: document.getElementById("placeholderSpinner"),
  placeholderText: document.getElementById("placeholderText"),
  updatingPill: document.getElementById("updatingPill"),
  imageTitle: document.getElementById("imageTitle"),
  metaRow: document.getElementById("metaRow"),
  creditRow: document.getElementById("creditRow"),
  metaActions: document.getElementById("metaActions"),
  openDetailsBtn: document.getElementById("openDetailsBtn"),
  revealFileBtn: document.getElementById("revealFileBtn"),
  nextBtn: document.getElementById("nextBtn"),
  nextSpinner: document.getElementById("nextSpinner"),
  nextBtnLabel: document.getElementById("nextBtnLabel"),
  pauseBtn: document.getElementById("pauseBtn"),
  frequencySelect: document.getElementById("frequencySelect"),
  displaySelect: document.getElementById("displaySelect"),
  errorBanner: document.getElementById("errorBanner"),
  errorText: document.getElementById("errorText"),
  retryBtn: document.getElementById("retryBtn"),
  updateBanner: document.getElementById("updateBanner"),
  updateTitle: document.getElementById("updateTitle"),
  updateSub: document.getElementById("updateSub"),
  installUpdateBtn: document.getElementById("installUpdateBtn"),
  statusText: document.getElementById("statusText"),
  favoriteBtn: document.getElementById("favoriteBtn"),
  downloadBtn: document.getElementById("downloadBtn"),
  openFavoritesBtn: document.getElementById("openFavoritesBtn"),
  favoritesCount: document.getElementById("favoritesCount"),
  gallery: document.getElementById("gallery"),
  closeGalleryBtn: document.getElementById("closeGalleryBtn"),
  galleryGrid: document.getElementById("galleryGrid"),
  galleryEmpty: document.getElementById("galleryEmpty"),
  gallerySubtitle: document.getElementById("gallerySubtitle"),
  galleryError: document.getElementById("galleryError"),
  toast: document.getElementById("toast"),
  toastText: document.getElementById("toastText"),
  toastAction: document.getElementById("toastAction"),
  openSearchBtn: document.getElementById("openSearchBtn"),
  searchPanel: document.getElementById("searchPanel"),
  closeSearchBtn: document.getElementById("closeSearchBtn"),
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
};

let latestState = null;
let isInstallingUpdate = false;

function formatStatus(state) {
  if (!state) return "";
  const { frequency, isPaused } = state.settings;
  if (frequency === "manual") return "Auto-change is off";
  if (isPaused) return "Auto-change is paused";
  if (!state.nextChangeEpochSecs) return "Scheduled";

  const remaining = state.nextChangeEpochSecs - Math.floor(Date.now() / 1000);
  if (remaining <= 45) return "Changing shortly…";
  const mins = Math.round(remaining / 60);
  if (mins < 60) return `Next change in ${mins} min`;
  const hrs = Math.round(mins / 60);
  return `Next change in ${hrs} hr`;
}

function render(state) {
  latestState = state;
  const img = state.currentImage;
  const hasPreview = Boolean(state.previewDataUrl);

  if (hasPreview) {
    els.previewImg.src = state.previewDataUrl;
    els.previewImg.hidden = false;
    els.previewPlaceholder.hidden = true;
    els.updatingPill.hidden = !state.isLoading;
  } else {
    els.previewImg.hidden = true;
    els.previewPlaceholder.hidden = false;
    els.updatingPill.hidden = true;
    els.placeholderSpinner.hidden = !state.isLoading;
    els.placeholderText.textContent = state.isLoading
      ? "Fetching Hubble image…"
      : "No wallpaper applied yet";
  }

  if (img) {
    els.imageTitle.textContent = img.title;
    const parts = [];
    if (img.dateCaptured) parts.push(img.dateCaptured);
    if (img.width && img.height) parts.push(`${img.width} × ${img.height}`);
    els.metaRow.textContent = parts.join(" · ");
    els.creditRow.textContent = `Credit: ${img.credit}`;
    els.creditRow.title = img.credit;
    els.creditRow.hidden = false;
    els.metaActions.hidden = false;
    els.revealFileBtn.hidden = !state.currentLocalFile;
    els.downloadBtn.hidden = !state.currentLocalFile;
    els.favoriteBtn.hidden = !state.currentLocalFile;
    const fav = Boolean(state.isCurrentFavorite);
    els.favoriteBtn.classList.toggle("is-active", fav);
    els.favoriteBtn.setAttribute("aria-pressed", String(fav));
    const favLabel = fav ? "Remove from Favorites" : "Save to Favorites";
    els.favoriteBtn.title = favLabel;
    els.favoriteBtn.setAttribute("aria-label", favLabel);
  } else {
    els.imageTitle.textContent = "Hubble Space Telescope";
    els.metaRow.textContent =
      "Real high-resolution photographs from the ESA/Hubble archive.";
    els.creditRow.hidden = true;
    els.metaActions.hidden = true;
  }

  els.nextBtn.disabled = state.isLoading;
  els.nextSpinner.hidden = !state.isLoading;
  els.nextBtnLabel.textContent = state.isLoading ? "Fetching…" : "Next Wallpaper";

  const isManual = state.settings.frequency === "manual";
  els.pauseBtn.hidden = isManual;
  els.pauseBtn.textContent = state.settings.isPaused ? "Resume" : "Pause";

  els.frequencySelect.value = state.settings.frequency;
  els.displaySelect.value = state.settings.displayScope;

  if (state.errorMessage) {
    els.errorText.textContent = state.errorMessage;
    els.errorBanner.hidden = false;
    els.retryBtn.disabled = state.isLoading;
  } else {
    els.errorBanner.hidden = true;
  }

  els.statusText.textContent = formatStatus(state);

  const favCount = (state.favoriteIds || []).length;
  els.favoritesCount.hidden = favCount === 0;
  els.favoritesCount.textContent = String(favCount);

  if (!els.gallery.hidden) {
    if (state.errorMessage) {
      els.galleryError.textContent = state.errorMessage;
      els.galleryError.hidden = false;
    } else {
      els.galleryError.hidden = true;
    }
    markCurrentTile();
  }

  if (!els.searchPanel.hidden) {
    markCurrentSearchTile();
  }
}

// ---- Sharing -----------------------------------------------------------

const SHARE_SVG =
  '<svg viewBox="0 0 16 16" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M8 10V1.75M5 4.75l3-3 3 3M4.5 7H3v7h10V7h-1.5"/></svg>';

function shareButton(getImage) {
  const label = navigator.share ? "Share wallpaper link" : "Copy wallpaper link";
  return iconButton(label, SHARE_SVG, () => {
    const image = getImage();
    if (!image?.detailsUrl?.startsWith("https://esahubble.org/images/")) {
      showToast("Wallpaper link unavailable");
      return;
    }
    shareWallpaper(image);
  });
}

function postOnXButton(getImage) {
  const button = document.createElement("button");
  button.type = "button";
  button.className = "text-link post-on-x";
  button.textContent = "Post on X";
  button.title = "Open an editable post on X";
  button.addEventListener("click", async () => {
    const image = getImage();
    if (!image?.id || !/^[a-z0-9_-]{1,48}$/i.test(image.id)) {
      showToast("Wallpaper link unavailable");
      return;
    }
    const name = image.title.trim().replace(/\s+/g, " ");
    const heading = name && [...name].length <= 90 ? `“${name}”\n\n` : "";
    const composer = new URL("https://x.com/intent/tweet");
    composer.searchParams.set("text", heading + "A Hubble wallpaper from Space Wall 🔭");
    composer.searchParams.set("url", `https://spacewall.app/w/${image.id}?utm_source=x&utm_medium=social&utm_campaign=wallpaper&utm_content=desktop`);
    try {
      await invoke("open_external_link", { url: composer.href });
    } catch {
      showToast("Could not open X");
    }
  });
  return button;
}

const currentImage = () => latestState?.currentImage;
els.downloadBtn.before(postOnXButton(currentImage), shareButton(currentImage));

async function shareWallpaper(image) {
  const data = { title: image.title, text: `Credit: ${image.credit}`, url: image.detailsUrl };
  try {
    if (navigator.share && (!navigator.canShare || navigator.canShare(data))) {
      await navigator.share(data);
      return;
    }
  } catch (error) {
    if (error.name === "AbortError" || error.name === "InvalidStateError") return;
  }

  const copied = await copyLink(data.url);
  showToast(copied ? "Wallpaper link copied" : "Could not copy wallpaper link");
}

async function copyLink(url) {
  try {
    await navigator.clipboard.writeText(url);
    return true;
  } catch {
    // Some desktop webviews only support copying a selected text field.
    const previous = document.activeElement;
    const field = document.createElement("textarea");
    field.value = url;
    field.readOnly = true;
    field.style.position = "fixed";
    document.body.append(field);
    field.select();
    try {
      return document.execCommand("copy");
    } catch {
      return false;
    } finally {
      field.remove();
      previous?.focus({ preventScroll: true });
    }
  }
}

// ---- Favorites gallery -------------------------------------------------

let favoritesCache = [];
let favoritesLoadToken = 0;

function formatSavedDate(epochSecs) {
  if (!epochSecs) return "";
  const date = new Date(epochSecs * 1000);
  const sameYear = date.getFullYear() === new Date().getFullYear();
  return date.toLocaleDateString(undefined, sameYear
    ? { month: "short", day: "numeric" }
    : { month: "short", day: "numeric", year: "numeric" });
}

function iconButton(label, svg, onClick) {
  const btn = document.createElement("button");
  btn.type = "button";
  btn.className = "icon-btn";
  btn.title = label;
  btn.setAttribute("aria-label", label);
  btn.innerHTML = svg;
  btn.addEventListener("click", (e) => {
    e.stopPropagation();
    onClick();
  });
  return btn;
}

const DOWNLOAD_SVG =
  '<svg viewBox="0 0 16 16" width="13" height="13" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M8 2.5v8M4.75 7.5 8 10.75 11.25 7.5M3 13.25h10"/></svg>';
const REMOVE_SVG =
  '<svg viewBox="0 0 16 16" width="13" height="13" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 4.5h10M6.5 4.5V3h3v1.5M4.5 4.5l.6 8.5h5.8l.6-8.5"/></svg>';

function renderGallery() {
  const count = favoritesCache.length;
  els.gallerySubtitle.textContent =
    count === 0
      ? "Wallpapers you save show up here"
      : count === 1
        ? "1 saved wallpaper"
        : `${count} saved wallpapers`;
  els.galleryEmpty.hidden = count > 0;
  els.galleryGrid.hidden = count === 0;
  els.galleryGrid.replaceChildren();

  for (const fav of favoritesCache) {
    const tile = document.createElement("article");
    tile.className = "fav-tile";
    tile.dataset.id = fav.id;

    const thumb = document.createElement("button");
    thumb.type = "button";
    thumb.className = "fav-thumb";
    thumb.setAttribute("aria-label", `Set ${fav.image.title} as wallpaper`);
    if (fav.thumbnailDataUrl) {
      const img = document.createElement("img");
      img.src = fav.thumbnailDataUrl;
      img.alt = "";
      img.loading = "lazy";
      thumb.appendChild(img);
    }
    const overlay = document.createElement("span");
    overlay.className = "fav-thumb-overlay";
    overlay.textContent = "Set as Wallpaper";
    thumb.appendChild(overlay);
    const badge = document.createElement("span");
    badge.className = "fav-badge";
    badge.textContent = "On desktop";
    badge.hidden = true;
    thumb.appendChild(badge);
    thumb.addEventListener("click", () => applyFavorite(fav.id));

    const meta = document.createElement("div");
    meta.className = "fav-meta";
    const copy = document.createElement("div");
    copy.className = "fav-copy";
    const title = document.createElement("div");
    title.className = "fav-title";
    title.textContent = fav.image.title;
    title.title = fav.image.title;
    const sub = document.createElement("div");
    sub.className = "fav-sub";
    const parts = [];
    if (fav.image.width && fav.image.height) parts.push(`${fav.image.width} × ${fav.image.height}`);
    parts.push(formatSavedDate(fav.savedAtEpochSecs));
    sub.textContent = parts.filter(Boolean).join(" · ");
    copy.append(title, sub);

    meta.append(
      copy,
      postOnXButton(() => fav.image),
      shareButton(() => fav.image),
      iconButton("Download full resolution", DOWNLOAD_SVG, () => downloadFavorite(fav.id)),
      removeButton(fav),
    );

    tile.append(thumb, meta);
    els.galleryGrid.appendChild(tile);
  }
  markCurrentTile();
}

function markCurrentTile() {
  const currentId = latestState?.currentImage?.id;
  const busy = Boolean(latestState?.isLoading);
  for (const tile of els.galleryGrid.children) {
    const isCurrent = tile.dataset.id === currentId;
    tile.classList.toggle("is-current", isCurrent);
    const thumb = tile.querySelector(".fav-thumb");
    thumb.disabled = isCurrent || busy;
    tile.querySelector(".fav-badge").hidden = !isCurrent;
    tile.querySelector(".fav-thumb-overlay").hidden = isCurrent;
  }
}

async function loadFavorites() {
  const token = ++favoritesLoadToken;
  try {
    const list = await invoke("list_favorites");
    if (token !== favoritesLoadToken) return;
    favoritesCache = list || [];
    renderGallery();
  } catch (err) {
    showGalleryError(err);
  }
}

function showGalleryError(err) {
  els.galleryError.textContent = typeof err === "string" ? err : "Something went wrong";
  els.galleryError.hidden = false;
}

function openGallery() {
  els.gallery.hidden = false;
  els.galleryError.hidden = true;
  loadFavorites();
  els.closeGalleryBtn.focus();
}

function closeGallery() {
  els.gallery.hidden = true;
  els.openFavoritesBtn.focus();
}

async function applyFavorite(id) {
  if (latestState?.isLoading) return;
  const snap = await invoke("apply_favorite", { id });
  render(snap);
}

// First click arms the button, a second click within 3 s removes. Avoids native confirm dialogs,
// which not every desktop webview supports.
function removeButton(fav) {
  let armedTimer = null;
  const btn = iconButton("Remove from Favorites", REMOVE_SVG, async () => {
    if (!btn.classList.contains("is-armed")) {
      btn.classList.add("is-armed");
      btn.title = "Click again to remove";
      btn.setAttribute("aria-label", `Click again to remove ${fav.image.title}`);
      armedTimer = setTimeout(() => {
        btn.classList.remove("is-armed");
        btn.title = "Remove from Favorites";
        btn.setAttribute("aria-label", "Remove from Favorites");
      }, 3000);
      return;
    }
    clearTimeout(armedTimer);
    btn.disabled = true;
    const snap = await invoke("remove_favorite", { id: fav.id });
    render(snap);
  });
  return btn;
}

async function downloadFavorite(id) {
  try {
    const name = await invoke("download_favorite", { id });
    showToast("Saved to Downloads", name);
  } catch (err) {
    showGalleryError(err);
  }
}

// ---- Notifications -----------------------------------------------------

let toastTimer = null;

function showToast(message, fileName) {
  els.toastText.textContent = message;
  els.toast.title = fileName || "";
  els.toastAction.hidden = !fileName;
  els.toast.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => {
    els.toast.hidden = true;
  }, 4000);
}

els.toastAction.addEventListener("click", () => {
  invoke("reveal_last_download");
  els.toast.hidden = true;
});

els.favoriteBtn.addEventListener("click", async () => {
  els.favoriteBtn.disabled = true;
  try {
    const snap = await invoke("toggle_favorite");
    render(snap);
  } finally {
    els.favoriteBtn.disabled = false;
  }
});

els.downloadBtn.addEventListener("click", async () => {
  els.downloadBtn.disabled = true;
  try {
    const name = await invoke("download_current");
    showToast("Saved to Downloads", name);
  } catch (err) {
    els.errorText.textContent = typeof err === "string" ? err : "Download failed";
    els.errorBanner.hidden = false;
  } finally {
    els.downloadBtn.disabled = false;
  }
});

els.openFavoritesBtn.addEventListener("click", openGallery);
els.closeGalleryBtn.addEventListener("click", closeGallery);

// ---- Search ------------------------------------------------------------

let catalogCache = null;
let catalogLoading = false;
let searchCategory = "";
let searchDebounceTimer = null;
let searchReqSeq = 0;
let currentDirectId = null;

function extractDirectWallpaperId(raw) {
  const trimmed = (raw || "").trim();
  const urlMatch = /(?:https?:\/\/(?:www\.)?spacewall\.app\/w\/|spacewall:\/\/w\/|esahubble\.org\/images\/)([a-z0-9_-]{1,48})/i.exec(
    trimmed
  );
  if (urlMatch) return urlMatch[1];
  if (/^(?:heic|potw|potm|opo|ann|stsci-h-p|hubble)[a-z0-9_-]{2,40}$/i.test(trimmed)) return trimmed;
  return null;
}

function localSearchCatalog(query, category) {
  const list = catalogCache?.wallpapers || [];
  const catLower = (category || "").trim().toLowerCase();
  const filtered = catLower
    ? list.filter((w) => (w.categories || []).some((c) => c.toLowerCase() === catLower))
    : list;
  const trimmed = (query || "").trim().toLowerCase();
  if (!trimmed) return filtered.slice(0, 30);

  const directId = extractDirectWallpaperId(trimmed);
  const tokens = trimmed.split(/\s+/).filter((t) => t.length >= 2 || /^\d+$/.test(t));
  const scored = [];
  for (const item of filtered) {
    const idL = (item.id || "").toLowerCase();
    if (directId && idL === directId.toLowerCase()) {
      scored.push({ item, score: 1000 });
      continue;
    }
    const titleL = (item.title || "").toLowerCase();
    const objsL = (item.objects || []).join(" ").toLowerCase();
    const catsL = (item.categories || []).join(" ").toLowerCase();
    const constL = (item.constellation || "").toLowerCase();
    const descL = (item.description || "").toLowerCase();
    let score = 0;
    if (idL === trimmed) score += 1000;
    if (titleL.includes(trimmed)) score += 220;
    if (objsL.includes(trimmed)) score += 260;
    if (constL === trimmed) score += 180;
    if (catsL.includes(trimmed)) score += 140;
    if (descL.includes(trimmed)) score += 90;
    let matched = 0;
    for (const tok of tokens.length ? tokens : [trimmed]) {
      let ts = 0;
      if (idL.includes(tok)) ts = Math.max(ts, 90);
      if (objsL.includes(tok)) ts = Math.max(ts, 85);
      if (titleL.includes(tok)) ts = Math.max(ts, 75);
      if (constL.includes(tok)) ts = Math.max(ts, 60);
      if (catsL.includes(tok)) ts = Math.max(ts, 55);
      if (descL.includes(tok)) ts = Math.max(ts, 28);
      if (ts > 0) {
        matched++;
        score += ts;
      }
    }
    if (score > 0 && matched > 0) {
      if (tokens.length > 1 && matched === tokens.length) score += 80;
      scored.push({ item, score });
    }
  }
  scored.sort((a, b) => b.score - a.score);
  return scored.slice(0, 30).map((s) => s.item);
}

function renderSearchChips() {
  if (!els.searchChips) return;
  const topCats = (catalogCache?.categories || []).slice(0, 8);
  const chips = [{ name: "", label: "All" }, ...topCats.map((c) => ({ name: c.name, label: c.name }))];
  els.searchChips.replaceChildren();
  for (const chip of chips) {
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "search-chip";
    btn.setAttribute("role", "tab");
    btn.setAttribute("aria-selected", String(searchCategory === chip.name));
    btn.textContent = chip.label;
    btn.addEventListener("click", () => {
      searchCategory = chip.name;
      for (const el of els.searchChips.children) {
        el.setAttribute("aria-selected", String(el === btn));
      }
      runDesktopSearch(els.searchInput.value, true);
    });
    els.searchChips.appendChild(btn);
  }
}

function renderSearchGrid(items, statusLabel) {
  els.searchStatus.textContent = statusLabel;
  const directId = extractDirectWallpaperId(els.searchInput.value);
  const hasDirectMatch = directId && items.some((w) => w.id.toLowerCase() === directId.toLowerCase());
  if (directId && !hasDirectMatch) {
    currentDirectId = directId;
    els.searchDirectLabel.textContent = `Detected Hubble ID: ${directId}`;
    els.searchDirectBanner.hidden = false;
  } else {
    currentDirectId = null;
    els.searchDirectBanner.hidden = true;
  }

  els.searchEmpty.hidden = items.length > 0;
  els.searchGrid.hidden = items.length === 0;
  els.searchGrid.replaceChildren();

  for (const item of items) {
    const tile = document.createElement("article");
    tile.className = "fav-tile";
    tile.dataset.id = item.id;

    const thumb = document.createElement("button");
    thumb.type = "button";
    thumb.className = "fav-thumb";
    thumb.setAttribute("aria-label", `Set ${item.title} as wallpaper`);

    const img = document.createElement("img");
    img.src = item.thumbUrl || item.src || `https://cdn.esahubble.org/archives/images/thumb300y/${item.id}.jpg`;
    img.alt = "";
    img.loading = "lazy";
    thumb.appendChild(img);

    const overlay = document.createElement("span");
    overlay.className = "fav-thumb-overlay";
    overlay.textContent = "Set as Wallpaper";
    thumb.appendChild(overlay);

    const badge = document.createElement("span");
    badge.className = "fav-badge";
    badge.textContent = "On desktop";
    badge.hidden = true;
    thumb.appendChild(badge);

    thumb.addEventListener("click", () => applyCatalogItem(item));

    const meta = document.createElement("div");
    meta.className = "fav-meta";
    const copy = document.createElement("div");
    copy.className = "fav-copy";
    const title = document.createElement("div");
    title.className = "fav-title";
    title.textContent = item.title;
    title.title = item.title;
    const sub = document.createElement("div");
    sub.className = "fav-sub";
    const parts = [item.year, item.constellation, item.objects?.[0], item.width && item.height ? `${item.width}×${item.height}` : null].filter(Boolean);
    sub.textContent = parts.join(" · ") || item.id;
    copy.append(title, sub);
    meta.append(copy);

    tile.append(thumb, meta);
    els.searchGrid.appendChild(tile);
  }
  markCurrentSearchTile();
}

function markCurrentSearchTile() {
  const currentId = latestState?.currentImage?.id;
  const busy = Boolean(latestState?.isLoading);
  for (const tile of els.searchGrid.children) {
    const isCurrent = tile.dataset.id === currentId;
    tile.classList.toggle("is-current", isCurrent);
    const thumb = tile.querySelector(".fav-thumb");
    if (thumb) thumb.disabled = isCurrent || busy;
    const badge = tile.querySelector(".fav-badge");
    if (badge) badge.hidden = !isCurrent;
    const overlay = tile.querySelector(".fav-thumb-overlay");
    if (overlay) overlay.hidden = isCurrent;
  }
}

async function applyCatalogItem(item) {
  if (latestState?.isLoading) return;
  closeSearchPanel();
  const snap = await invoke("apply_catalog_wallpaper", { wallpaper: item });
  render(snap);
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
  const totalCount = catalogCache?.count || 0;
  renderSearchGrid(
    localHits,
    q
      ? `${localHits.length} quick matches`
      : `${searchCategory ? `${searchCategory} · ` : ""}${totalCount} Hubble observations`
  );

  clearTimeout(searchDebounceTimer);
  if (!q || q.length < 2) {
    els.searchSpinner.hidden = true;
    return;
  }

  const seq = ++searchReqSeq;
  const delay = immediateRemote ? 0 : 260;
  searchDebounceTimer = setTimeout(async () => {
    els.searchSpinner.hidden = false;
    try {
      const res = await invoke("search_wallpapers", {
        query: q,
        category: searchCategory || null,
        limit: 30,
      });
      if (seq !== searchReqSeq) return;
      const results = Array.isArray(res?.results) ? res.results : [];
      const label =
        res?.provider === "ceisium"
          ? `${results.length} results via Ceisium${res.latencyMs ? ` · ${res.latencyMs}ms` : ""}`
          : `${results.length} results`;
      renderSearchGrid(results, label);
    } catch {
      // keep instant local matches
    } finally {
      if (seq === searchReqSeq) els.searchSpinner.hidden = true;
    }
  }, delay);
}

async function openSearchPanel() {
  els.gallery.hidden = true;
  els.searchPanel.hidden = false;
  els.searchInput.focus();
  await ensureCatalogLoaded();
  runDesktopSearch(els.searchInput.value);
}

function closeSearchPanel() {
  els.searchPanel.hidden = true;
  els.openSearchBtn.focus();
}

els.openSearchBtn.addEventListener("click", openSearchPanel);
els.closeSearchBtn.addEventListener("click", closeSearchPanel);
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
  closeSearchPanel();
  const snap = await invoke("apply_wallpaper_by_id", { id });
  render(snap);
});
els.ceisiumLinkBtn.addEventListener("click", () => {
  invoke("open_external_link", { url: "https://ceisium.com" }).catch(() => {});
});

listen("open-search", openSearchPanel);

window.addEventListener("keydown", (e) => {
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "k") {
    e.preventDefault();
    if (els.searchPanel.hidden) openSearchPanel();
    else closeSearchPanel();
    return;
  }
  if (e.key === "Escape") {
    if (!els.searchPanel.hidden) {
      e.preventDefault();
      closeSearchPanel();
      return;
    }
    if (!els.gallery.hidden) {
      e.preventDefault();
      closeGallery();
    }
  }
});

listen("favorites-changed", () => {
  if (!els.gallery.hidden) loadFavorites();
});

listen("open-favorites", openGallery);

els.nextBtn.addEventListener("click", async () => {
  const snap = await invoke("next_wallpaper");
  render(snap);
});

els.retryBtn.addEventListener("click", async () => {
  const snap = await invoke("next_wallpaper");
  render(snap);
});

els.pauseBtn.addEventListener("click", async () => {
  const snap = await invoke("toggle_paused");
  render(snap);
});

els.frequencySelect.addEventListener("change", async (e) => {
  const snap = await invoke("set_frequency", { frequency: e.target.value });
  render(snap);
});

els.displaySelect.addEventListener("change", async (e) => {
  const snap = await invoke("set_display_scope", { scope: e.target.value });
  render(snap);
});

els.openDetailsBtn.addEventListener("click", () => {
  if (latestState?.currentImage?.detailsUrl) {
    invoke("open_external_link", { url: latestState.currentImage.detailsUrl })
      .catch(() => showToast("Could not open ESA/Hubble"));
  }
});

els.revealFileBtn.addEventListener("click", () => {
  invoke("reveal_current_file");
});

window.addEventListener("keydown", async (e) => {
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "r") {
    e.preventDefault();
    if (!latestState?.isLoading) {
      const snap = await invoke("next_wallpaper");
      render(snap);
    }
  }
});

listen("state-changed", (event) => {
  if (event.payload) render(event.payload);
});

async function runUpdateCheck(manual = false) {
  if (isInstallingUpdate) return;
  try {
    const info = await invoke("check_for_update");
    if (info && info.version) {
      els.updateTitle.textContent = `Space Wall ${info.version} available`;
      els.updateSub.textContent = info.notes || "Signed update ready to install";
      els.installUpdateBtn.disabled = false;
      els.installUpdateBtn.textContent = "Install & Restart";
      els.updateBanner.hidden = false;
    } else if (manual) {
      els.statusText.textContent = "Space Wall is up to date";
    }
  } catch {
    if (manual) {
      els.statusText.textContent = "Unable to check for updates right now";
    }
  }
}

els.installUpdateBtn?.addEventListener("click", async () => {
  if (isInstallingUpdate) return;
  isInstallingUpdate = true;
  els.installUpdateBtn.disabled = true;
  els.installUpdateBtn.textContent = "Downloading…";
  els.updateSub.textContent = "Verifying signature and installing update…";
  try {
    await invoke("install_update");
  } catch (err) {
    isInstallingUpdate = false;
    els.installUpdateBtn.disabled = false;
    els.installUpdateBtn.textContent = "Retry";
    els.updateSub.textContent =
      typeof err === "string" ? err : "Update failed — please try again";
  }
});

listen("update-progress", (event) => {
  const { downloaded, total } = event.payload || {};
  if (total && total > 0) {
    const pct = Math.min(100, Math.round((downloaded / total) * 100));
    els.installUpdateBtn.textContent = `${pct}%`;
  }
});

listen("trigger-update-check", () => {
  runUpdateCheck(true);
});

setInterval(() => {
  if (latestState) {
    els.statusText.textContent = formatStatus(latestState);
  }
}, 30_000);

// Quiet background update check 4s after launch and every 6 hours
setTimeout(() => runUpdateCheck(false), 4_000);
setInterval(() => runUpdateCheck(false), 6 * 60 * 60 * 1000);

invoke("get_state").then(render);
