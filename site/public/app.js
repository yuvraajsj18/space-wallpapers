import featured from "./wallpapers.js";

(() => {
  // First-party /api/pulse analytics collector (no third-party SDK or client token)
  const PULSE_ENDPOINT = "/api/pulse";
  const pageviewId =
    typeof crypto?.randomUUID === "function"
      ? crypto.randomUUID()
      : `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`;
  const pageStartedAtMs = Date.now();
  let pageleaveSent = false;

  function commonPulseProperties() {
    const props = {
      $pathname: window.location.pathname || "/",
      $pageview_id: pageviewId,
      $viewport_width: window.innerWidth,
      $viewport_height: window.innerHeight,
      $screen_width: window.screen?.width || 0,
      $screen_height: window.screen?.height || 0,
      $timezone_offset: new Date().getTimezoneOffset(),
    };
    try {
      const tz = Intl.DateTimeFormat().resolvedOptions().timeZone;
      if (tz) props.$timezone = tz;
    } catch {
      // ignore Intl errors
    }
    try {
      const params = new URLSearchParams(window.location.search);
      for (const key of ["utm_source", "utm_medium", "utm_campaign", "utm_content", "utm_term"]) {
        const val = params.get(key);
        if (val) props[key] = val;
      }
    } catch {
      // ignore query parse errors
    }
    return props;
  }

  function dispatchPulse(event, properties = {}, delivery = "regular") {
    try {
      const body = JSON.stringify({
        event,
        sent_at: new Date().toISOString(),
        properties: {
          ...commonPulseProperties(),
          ...properties,
        },
      });
      if (delivery === "page_exit" && typeof navigator.sendBeacon === "function") {
        try {
          if (navigator.sendBeacon(PULSE_ENDPOINT, new Blob([body], { type: "application/json" }))) {
            return;
          }
        } catch {
          // fall through
        }
      }
      void fetch(PULSE_ENDPOINT, {
        method: "POST",
        credentials: "same-origin",
        headers: { "content-type": "application/json" },
        keepalive: true,
        body,
      }).catch(() => {});
    } catch {
      // analytics must never interrupt user interaction
    }
  }

  function track(event, properties = {}, delivery = "regular") {
    dispatchPulse(event, properties, delivery);
  }

  function initAnalytics() {
    const props = {};
    if (document.referrer) {
      try {
        const refUrl = new URL(document.referrer);
        if (refUrl.protocol === "http:" || refUrl.protocol === "https:") {
          props.$referrer = `${refUrl.protocol}//${refUrl.host}${refUrl.pathname}`;
          props.$referring_domain = refUrl.hostname;
        }
      } catch {
        // ignore invalid referrer
      }
    }
    if (!props.$referring_domain) {
      props.$referring_domain = "$direct";
    }
    dispatchPulse("$pageview", props, "regular");

    const sendPageleave = () => {
      if (pageleaveSent) return;
      pageleaveSent = true;
      dispatchPulse(
        "$pageleave",
        {
          $prev_pageview_id: pageviewId,
          $prev_pageview_pathname: window.location.pathname || "/",
          $prev_pageview_duration: Math.max(0, (Date.now() - pageStartedAtMs) / 1000),
        },
        "page_exit"
      );
    };
    window.addEventListener("pagehide", sendPageleave, { once: true });
  }

  // Format raw ESA/Hubble colon-separated objectType into clean human-readable labels
  function formatObjectType(raw) {
    if (!raw || typeof raw !== "string") return "";
    const trimmed = raw.trim();
    if (!trimmed) return "";
    if (!trimmed.includes(":")) return trimmed;

    const domainSkip = new Set(["local universe", "early universe", "milky way", "unspecified", "solar system"]);
    const structuralSkip = new Set(["type", "appearance", "activity", "grouping", "circumstellar material"]);

    const parts = trimmed
      .split(":")
      .map((s) => s.trim())
      .filter(Boolean);

    const domainTokens = [];
    for (const rawPart of parts) {
      let cleaned = rawPart;
      for (const prefix of ["Local Universe", "Early Universe", "Milky Way", "Solar System", "Unspecified"]) {
        if (cleaned.length > prefix.length && cleaned.endsWith(prefix)) {
          cleaned = cleaned.slice(0, -prefix.length).trim();
        }
      }
      if (!cleaned) continue;
      const lower = cleaned.toLowerCase();
      if (domainSkip.has(lower) || structuralSkip.has(lower)) continue;
      if (!domainTokens.some((t) => t.toLowerCase() === lower)) {
        domainTokens.push(cleaned);
      }
      if (domainTokens.length >= 2) break;
    }

    if (domainTokens.length === 2) {
      const [base, modifier] = domainTokens;
      if (["galaxy", "nebula", "star", "planet"].includes(base.toLowerCase())) {
        if (modifier.toLowerCase().includes(base.toLowerCase())) return modifier;
        return `${modifier} ${base}`;
      }
      return `${base} · ${modifier}`;
    }
    return domainTokens[0] || trimmed;
  }

  function formatQuality(width, height) {
    const longest = Math.max(width || 0, height || 0);
    if (longest >= 7680) return "8K";
    if (longest >= 5120) return "5K";
    if (longest >= 3840) return "4K";
    if (longest >= 2560) return "QHD";
    if (longest >= 1920) return "HD";
    return "";
  }

  function primaryObjectLabel(item) {
    if (Array.isArray(item.objects) && item.objects.length > 0) {
      return item.objects[0];
    }
    return "";
  }

  // Start with the shared image (on /w/<id>), including photos outside the built-in set.
  const pool = featured.map((w) => ({ ...w }));
  const shared = document.body.dataset.wallpaper;
  if (shared) {
    try {
      const photo = JSON.parse(decodeURIComponent(shared));
      const index = pool.findIndex((item) => item.id === photo.id);
      if (index >= 0) {
        pool.splice(index, 1);
      }
      pool.unshift(photo);
    } catch {
      // ignore malformed shared data
    }
  }

  // Local on-device taste persistence for interactive web preview
  const MY_LIST_KEY = "spacewall-web-mylist-v1";
  function loadSavedIds() {
    try {
      const raw = JSON.parse(localStorage.getItem(MY_LIST_KEY) || "[]");
      if (Array.isArray(raw)) return new Set(raw.filter((x) => typeof x === "string"));
    } catch {
      // ignore storage errors
    }
    return new Set();
  }

  function persistSavedIds(set) {
    try {
      localStorage.setItem(MY_LIST_KEY, JSON.stringify([...set]));
    } catch {
      // ignore storage errors
    }
  }

  const state = {
    pool,
    seenIds: new Set(pool.map((w) => w.id)),
    index: 0,
    activeLayer: "A",
    isSwitching: false,
    isPaused: false,
    frequency: "hourly",
    windowHidden: false,
    activeTab: "home",
    exploreCategory: "",
    savedIds: loadSavedIds(),
    detailItem: null,
    archivePage: 1,
    loadingArchive: false,
    autoTimer: null,
  };

  // Lightweight on-device taste scorer mirroring Space Wall's Swift/Rust TasteProfile
  function computeTasteWeights() {
    const weights = { categories: new Map(), objects: new Map(), constellations: new Map(), types: new Map() };
    const savedItems = getAllKnownWallpapers().filter((w) => state.savedIds.has(w.id));
    for (const item of savedItems) {
      for (const c of item.categories || []) {
        const k = c.toLowerCase();
        weights.categories.set(k, (weights.categories.get(k) || 0) + 3.0);
      }
      for (const o of item.objects || []) {
        const k = o.toLowerCase();
        weights.objects.set(k, (weights.objects.get(k) || 0) + 2.5);
      }
      if (item.constellation) {
        const k = item.constellation.toLowerCase();
        weights.constellations.set(k, (weights.constellations.get(k) || 0) + 1.5);
      }
      const cleanType = formatObjectType(item.objectType).toLowerCase();
      if (cleanType) {
        weights.types.set(cleanType, (weights.types.get(cleanType) || 0) + 2.5);
      }
    }
    return { weights, count: savedItems.length };
  }

  function scoreWallpaper(item, taste) {
    if (!taste || taste.count === 0) return null;
    let raw = 0;
    for (const c of item.categories || []) {
      raw += taste.weights.categories.get(c.toLowerCase()) || 0;
    }
    for (const o of item.objects || []) {
      raw += taste.weights.objects.get(o.toLowerCase()) || 0;
    }
    if (item.constellation) {
      raw += taste.weights.constellations.get(item.constellation.toLowerCase()) || 0;
    }
    const cleanType = formatObjectType(item.objectType).toLowerCase();
    if (cleanType) {
      raw += taste.weights.types.get(cleanType) || 0;
    }
    if (raw <= 0) return 68;
    const normalized = Math.min(98, Math.round(74 + 24 * (1 - Math.exp(-raw / 5.5))));
    return normalized;
  }

  function getAllKnownWallpapers() {
    const byId = new Map();
    for (const item of state.pool) {
      if (item?.id) byId.set(item.id, item);
    }
    if (catalogData?.wallpapers) {
      for (const item of catalogData.wallpapers) {
        if (!item?.id) continue;
        const existing = byId.get(item.id);
        if (existing) {
          byId.set(item.id, {
            ...item,
            ...existing,
            description: existing.description || item.description,
            objects: existing.objects?.length ? existing.objects : item.objects,
            objectType: existing.objectType || item.objectType,
            constellation: existing.constellation || item.constellation,
            categories: existing.categories?.length ? existing.categories : item.categories,
          });
        } else {
          byId.set(item.id, item);
        }
      }
    }
    return [...byId.values()];
  }

  // Preload cache
  const preloadCache = new Map();

  function preloadImage(src) {
    if (preloadCache.has(src)) return preloadCache.get(src);
    const p = new Promise((resolve, reject) => {
      const img = new Image();
      img.decoding = "async";
      img.onload = () => {
        if (img.naturalWidth > 0 && img.naturalHeight > 0) {
          if (typeof img.decode === "function") {
            img.decode().then(resolve, resolve);
          } else {
            resolve();
          }
        } else {
          preloadCache.delete(src);
          reject(new Error("Empty image dimensions"));
        }
      };
      img.onerror = () => {
        preloadCache.delete(src);
        reject(new Error(`Failed to load ${src}`));
      };
      img.src = src;
    });
    preloadCache.set(src, p);
    return p;
  }

  function warmUpcoming(count = 3) {
    for (let offset = 1; offset <= count; offset++) {
      const item = state.pool[(state.index + offset) % state.pool.length];
      if (item) preloadImage(item.src).catch(() => {});
    }
    if (!state.loadingArchive && state.pool.length - state.index <= 5 && state.archivePage <= 4) {
      fetchMoreWallpapers();
    }
  }

  async function fetchMoreWallpapers() {
    if (state.loadingArchive) return;
    state.loadingArchive = true;
    const page = state.archivePage++;
    try {
      const res = await fetch(`/api/wallpapers?page=${page}`);
      if (!res.ok) return;
      const data = await res.json();
      let added = 0;
      for (const item of data.wallpapers || []) {
        if (!item?.id || state.seenIds.has(item.id)) continue;
        state.seenIds.add(item.id);
        state.pool.push(item);
        added++;
      }
      if (added > 0) {
        warmUpcoming(3);
        renderHomeRails();
      }
    } catch {
      // ignore network error; local pool stays ready
    } finally {
      state.loadingArchive = false;
    }
  }

  // DOM refs
  const bgLayerA = document.getElementById("bgLayerA");
  const bgLayerB = document.getElementById("bgLayerB");
  const previewImg = document.getElementById("previewImg");
  const imageTitle = document.getElementById("imageTitle");
  const metaRow = document.getElementById("metaRow");
  const creditRow = document.getElementById("creditRow");
  const detailsLink = document.getElementById("detailsLink");
  const fullImageLink = document.getElementById("fullImageLink");
  const setInAppLink = document.getElementById("setInAppLink");
  const postOnX = document.getElementById("postOnX");

  const heroMatchBadge = document.getElementById("heroMatchBadge");
  const heroObjectBadge = document.getElementById("heroObjectBadge");
  const heroObjectType = document.getElementById("heroObjectType");
  const heroConstDot = document.getElementById("heroConstDot");
  const heroConstellation = document.getElementById("heroConstellation");
  const heroQuality = document.getElementById("heroQuality");
  const heroDescription = document.getElementById("heroDescription");
  const heroMyListBtn = document.getElementById("heroMyListBtn");
  const moreInfoBtn = document.getElementById("moreInfoBtn");

  const statusText = document.getElementById("statusText");
  const nextBtn = document.getElementById("nextBtn");
  const nextSpinner = document.getElementById("nextSpinner");
  const nextIcon = document.getElementById("nextIcon");
  const nextBtnLabel = document.getElementById("nextBtnLabel");
  const updatingPill = document.getElementById("updatingPill");
  const pauseBtn = document.getElementById("pauseBtn");
  const pauseBtnLabel = document.getElementById("pauseBtnLabel");
  const heroPauseBtn = document.getElementById("heroPauseBtn");
  const frequencySelect = document.getElementById("frequencySelect");
  const displaySelect = document.getElementById("displaySelect");
  const scheduleMenuBtn = document.getElementById("scheduleMenuBtn");
  const schedulePopover = document.getElementById("schedulePopover");
  const scheduleBtnLabel = document.getElementById("scheduleBtnLabel");
  const scheduleDot = document.getElementById("scheduleDot");

  const pickedCarousel = document.getElementById("pickedCarousel");
  const pickedSubtitle = document.getElementById("pickedSubtitle");
  const exploreCarousel = document.getElementById("exploreCarousel");
  const navMyList = document.getElementById("navMyList");
  const myListGrid = document.getElementById("myListGrid");
  const myListCountLabel = document.getElementById("myListCountLabel");
  const exploreChips = document.getElementById("exploreChips");
  const exploreGrid = document.getElementById("exploreGrid");

  const detailOverlay = document.getElementById("detailOverlay");
  const detailImg = document.getElementById("detailImg");
  const detailMatch = document.getElementById("detailMatch");
  const detailObjectBadge = document.getElementById("detailObjectBadge");
  const detailQuality = document.getElementById("detailQuality");
  const detailTitle = document.getElementById("detailTitle");
  const detailDescription = document.getElementById("detailDescription");
  const detailSetPreviewBtn = document.getElementById("detailSetPreviewBtn");
  const detailSetInAppLink = document.getElementById("detailSetInAppLink");
  const detailMyListBtn = document.getElementById("detailMyListBtn");
  const detailMyListLabel = document.getElementById("detailMyListLabel");
  const detailEsaLink = document.getElementById("detailEsaLink");
  const detailObjectsVal = document.getElementById("detailObjectsVal");
  const detailTypeVal = document.getElementById("detailTypeVal");
  const detailConstVal = document.getElementById("detailConstVal");
  const detailResVal = document.getElementById("detailResVal");
  const detailIdVal = document.getElementById("detailIdVal");

  const appToast = document.getElementById("appToast");
  const appToastText = document.getElementById("appToastText");
  const appToastDownloadBtn = document.getElementById("appToastDownloadBtn");
  let toastTimer = null;

  function showAppToast(message) {
    if (!appToast) return;
    if (appToastText) appToastText.textContent = message;
    appToast.hidden = false;
    if (toastTimer) clearTimeout(toastTimer);
    toastTimer = setTimeout(() => {
      appToast.hidden = true;
    }, 5200);
  }

  appToastDownloadBtn?.addEventListener("click", () => {
    if (appToast) appToast.hidden = true;
    toggleDownloadsSheet(true);
  });

  function triggerOpenInApp(imageId, source = "preview") {
    track("open_in_app_clicked", { image_id: imageId, source });
    showAppToast("Opening in Space Wall…");
  }

  setInAppLink?.addEventListener("click", () => {
    const current = state.pool[state.index];
    if (current?.id) triggerOpenInApp(current.id, "preview");
  });

  postOnX?.addEventListener("click", () => {
    track("x_post_clicked", { image_id: state.pool[state.index].id });
  });

  function applyMetadata(item) {
    const taste = computeTasteWeights();
    const matchPct = scoreWallpaper(item, taste);

    if (imageTitle) imageTitle.textContent = item.title;
    if (metaRow) {
      const parts = [];
      if (item.year) parts.push(item.year);
      if (item.width && item.height) parts.push(`${item.width} × ${item.height}`);
      metaRow.textContent = parts.join(" · ");
    }

    if (heroMatchBadge) {
      if (matchPct) {
        heroMatchBadge.textContent = `${matchPct}% Match`;
        heroMatchBadge.hidden = false;
      } else {
        heroMatchBadge.hidden = true;
      }
    }

    const primaryObj = primaryObjectLabel(item);
    if (heroObjectBadge) {
      heroObjectBadge.textContent = primaryObj;
      heroObjectBadge.hidden = !primaryObj;
    }

    const cleanType = formatObjectType(item.objectType) || (item.categories?.[0] || "");
    if (heroObjectType) {
      heroObjectType.textContent = cleanType;
      heroObjectType.hidden = !cleanType;
    }

    const constellation = item.constellation || "";
    if (heroConstellation) {
      heroConstellation.textContent = constellation;
      heroConstellation.hidden = !constellation;
    }
    if (heroConstDot) {
      heroConstDot.hidden = !(cleanType && constellation);
    }

    const quality = formatQuality(item.width, item.height);
    if (heroQuality) {
      heroQuality.textContent = quality;
      heroQuality.hidden = !quality;
    }

    if (heroDescription) {
      const desc =
        item.description ||
        `Real Hubble Space Telescope observation${primaryObj ? ` of ${primaryObj}` : ""}${constellation ? ` in ${constellation}` : ""}.`;
      heroDescription.textContent = desc;
    }

    if (heroMyListBtn) {
      const saved = state.savedIds.has(item.id);
      heroMyListBtn.classList.toggle("is-saved", saved);
      heroMyListBtn.setAttribute("aria-pressed", String(saved));
      heroMyListBtn.title = saved ? "Remove from My List" : "Add to My List (tunes Picked for You)";
    }

    if (creditRow) creditRow.textContent = `Credit: ${item.credit || "ESA/Hubble & NASA"}`;
    if (detailsLink) detailsLink.href = item.detailsUrl || `https://esahubble.org/images/${item.id}/`;
    if (fullImageLink) {
      fullImageLink.href = item.fullUrl || `https://cdn.esahubble.org/archives/images/large/${item.id}.jpg`;
    }
    if (setInAppLink) setInAppLink.href = `spacewall://w/${item.id}`;

    if (postOnX) {
      const name = (item.title || "").trim().replace(/\s+/g, " ");
      const heading = name && [...name].length <= 90 ? `“${name}”\n\n` : "";
      const composer = new URL("https://x.com/intent/tweet");
      composer.searchParams.set("text", heading + "A Hubble wallpaper from Space Wall 🔭");
      composer.searchParams.set(
        "url",
        `https://spacewall.app/w/${item.id}?utm_source=x&utm_medium=social&utm_campaign=wallpaper&utm_content=web`
      );
      postOnX.href = composer.href;
      postOnX.hidden = false;
    }
  }

  function setLoadingUi(loading) {
    if (nextBtn) nextBtn.disabled = loading;
    if (nextSpinner) nextSpinner.hidden = !loading;
    if (nextIcon) nextIcon.hidden = loading;
    if (nextBtnLabel) nextBtnLabel.textContent = loading ? "Fetching…" : "Next Wallpaper";
    if (updatingPill) updatingPill.hidden = !loading;
  }

  async function selectWallpaper(item, trigger = "card", updateUrl = false) {
    if (!item?.id) return;
    const src = item.src || `https://cdn.esahubble.org/archives/images/wallpaper5/${item.id}.jpg`;
    const fullItem = {
      ...item,
      src,
      fullUrl: item.fullUrl || `https://cdn.esahubble.org/archives/images/large/${item.id}.jpg`,
      detailsUrl: item.detailsUrl || `https://esahubble.org/images/${item.id}/`,
      credit: item.credit || "ESA/Hubble & NASA",
    };

    let idx = state.pool.findIndex((p) => p.id === fullItem.id);
    if (idx === -1) {
      state.pool.unshift(fullItem);
      state.seenIds.add(fullItem.id);
      idx = 0;
    } else {
      state.pool[idx] = { ...state.pool[idx], ...fullItem };
    }

    const alreadyWarm = preloadCache.has(fullItem.src);
    let spinnerTimer = null;
    if (!alreadyWarm) {
      spinnerTimer = setTimeout(() => setLoadingUi(true), 120);
    }

    try {
      await preloadImage(fullItem.src);
      if (spinnerTimer) clearTimeout(spinnerTimer);

      const incoming = state.activeLayer === "A" ? bgLayerB : bgLayerA;
      const outgoing = state.activeLayer === "A" ? bgLayerA : bgLayerB;
      if (incoming && outgoing) {
        incoming.src = fullItem.src;
        incoming.alt = fullItem.title;
        requestAnimationFrame(() => {
          incoming.classList.add("is-visible");
          outgoing.classList.remove("is-visible");
        });
        state.activeLayer = state.activeLayer === "A" ? "B" : "A";
      }
      if (previewImg) {
        previewImg.src = fullItem.src;
        previewImg.alt = fullItem.title;
      }

      state.index = idx;
      applyMetadata(state.pool[idx]);
      renderHomeRails();
      warmUpcoming(3);

      if (updateUrl && window.history?.replaceState) {
        window.history.replaceState(null, "", `/w/${fullItem.id}`);
        document.title = `${fullItem.title} · Space Wall`;
      }
      track("preview_wallpaper_cycled", { image_id: fullItem.id, trigger });
      resetAutoTimer();
    } catch {
      if (spinnerTimer) clearTimeout(spinnerTimer);
    } finally {
      setLoadingUi(false);
    }
  }

  async function goNextWallpaper(trigger = "button") {
    if (state.isSwitching) return;
    state.isSwitching = true;

    const maxTries = Math.min(4, state.pool.length);
    for (let attempt = 0; attempt < maxTries; attempt++) {
      const nextIdx = (state.index + 1 + attempt) % state.pool.length;
      const candidate = state.pool[nextIdx];
      if (!candidate) continue;
      try {
        await selectWallpaper(candidate, trigger, false);
        break;
      } catch {
        continue;
      }
    }
    state.isSwitching = false;
  }

  // My List toggle (live on-device taste feedback)
  function toggleMyList(item) {
    if (!item?.id) return;
    if (state.savedIds.has(item.id)) {
      state.savedIds.delete(item.id);
    } else {
      state.savedIds.add(item.id);
    }
    persistSavedIds(state.savedIds);
    updateMyListUi();
    applyMetadata(state.pool[state.index]);
    renderHomeRails();
    if (state.activeTab === "mylist") renderMyListView();
    if (state.activeTab === "explore") renderExploreView();
    if (state.detailItem?.id === item.id) {
      updateDetailMyListButton(item);
    }
  }

  function updateMyListUi() {
    const count = state.savedIds.size;
    if (navMyList) {
      navMyList.textContent = count > 0 ? `My List (${count})` : "My List";
    }
    if (pickedSubtitle) {
      pickedSubtitle.textContent =
        count > 0
          ? `Tailored on-device to ${count} ${count === 1 ? "like" : "likes"} · 75% taste, 25% discovery`
          : "Tailored on-device to your likes · click + to tune";
    }
  }

  // Card builder for Picked for You / Explore / My List
  function createCinemaCard(item, taste, showMatch = true) {
    const currentId = state.pool[state.index]?.id;
    const saved = state.savedIds.has(item.id);
    const matchPct = showMatch ? scoreWallpaper(item, taste) : null;

    const card = document.createElement("div");
    card.className = "cinema-card" + (item.id === currentId ? " is-current" : "");
    card.setAttribute("role", "button");
    card.setAttribute("tabindex", "0");

    const media = document.createElement("div");
    media.className = "cinema-card-media";

    const img = document.createElement("img");
    img.loading = "lazy";
    img.decoding = "async";
    img.src = item.thumbUrl || item.src;
    img.alt = item.title;
    media.appendChild(img);

    if (matchPct) {
      const pill = document.createElement("span");
      pill.className = "card-match-pill";
      pill.textContent = `${matchPct}% Match`;
      media.appendChild(pill);
    }

    const actions = document.createElement("div");
    actions.className = "card-quick-actions" + (saved ? " has-saved" : "");

    const saveBtn = document.createElement("button");
    saveBtn.type = "button";
    saveBtn.className = "card-mini-btn" + (saved ? " is-saved" : "");
    saveBtn.title = saved ? "Remove from My List" : "Add to My List";
    saveBtn.setAttribute("aria-label", saveBtn.title);
    saveBtn.textContent = saved ? "✓" : "+";
    saveBtn.addEventListener("click", (e) => {
      e.stopPropagation();
      toggleMyList(item);
    });

    const infoBtn = document.createElement("button");
    infoBtn.type = "button";
    infoBtn.className = "card-mini-btn";
    infoBtn.title = "More Info";
    infoBtn.setAttribute("aria-label", "More Info");
    infoBtn.textContent = "i";
    infoBtn.addEventListener("click", (e) => {
      e.stopPropagation();
      openDetailModal(item);
    });

    actions.appendChild(saveBtn);
    actions.appendChild(infoBtn);
    media.appendChild(actions);

    const body = document.createElement("div");
    body.className = "cinema-card-body";

    const titleEl = document.createElement("div");
    titleEl.className = "cinema-card-title";
    titleEl.textContent = item.title;

    const metaEl = document.createElement("div");
    metaEl.className = "cinema-card-meta";
    const obj = primaryObjectLabel(item);
    const typeLabel = formatObjectType(item.objectType) || item.categories?.[0] || item.constellation || item.year || "";
    metaEl.textContent = [obj, typeLabel].filter(Boolean).join(" · ") || item.id;

    body.appendChild(titleEl);
    body.appendChild(metaEl);
    card.appendChild(media);
    card.appendChild(body);

    card.addEventListener("click", () => {
      selectWallpaper(item, "rail", false);
      switchTab("home");
    });
    card.addEventListener("keydown", (e) => {
      if (e.key === "Enter" || e.key === " ") {
        e.preventDefault();
        selectWallpaper(item, "rail", false);
        switchTab("home");
      }
    });

    return card;
  }

  function renderHomeRails() {
    const all = getAllKnownWallpapers();
    const currentId = state.pool[state.index]?.id;
    const taste = computeTasteWeights();

    // Picked for You: rank by on-device taste when likes exist, otherwise curated featured first
    let pickedList = all.filter((w) => w.id !== currentId);
    if (taste.count > 0) {
      pickedList = [...pickedList].sort((a, b) => (scoreWallpaper(b, taste) || 0) - (scoreWallpaper(a, taste) || 0));
    }
    const pickedSlice = pickedList.slice(0, 12);
    const pickedIds = new Set(pickedSlice.map((w) => w.id));

    if (pickedCarousel) {
      pickedCarousel.innerHTML = "";
      for (const item of pickedSlice) {
        pickedCarousel.appendChild(createCinemaCard(item, taste, taste.count > 0));
      }
    }

    // Explore Something New: fresh picks not in Picked for You
    let exploreList = all.filter((w) => w.id !== currentId && !pickedIds.has(w.id));
    if (exploreList.length < 6) {
      exploreList = [...all].reverse().filter((w) => w.id !== currentId);
    }
    if (exploreCarousel) {
      exploreCarousel.innerHTML = "";
      for (const item of exploreList.slice(0, 12)) {
        exploreCarousel.appendChild(createCinemaCard(item, taste, false));
      }
    }
  }

  function renderMyListView() {
    const all = getAllKnownWallpapers();
    const savedItems = all.filter((w) => state.savedIds.has(w.id));
    const taste = computeTasteWeights();
    if (myListCountLabel) {
      myListCountLabel.textContent = `${savedItems.length} saved`;
    }
    if (!myListGrid) return;
    myListGrid.innerHTML = "";
    if (savedItems.length === 0) {
      myListGrid.innerHTML =
        '<div class="subview-empty"><strong>Your list is empty</strong>Click <code>+</code> on any wallpaper to save it here and watch Picked for You adapt on-device.</div>';
      return;
    }
    for (const item of savedItems) {
      myListGrid.appendChild(createCinemaCard(item, taste, true));
    }
  }

  function renderExploreView() {
    const all = getAllKnownWallpapers();
    const taste = computeTasteWeights();

    // Build categories from catalog or featured
    const counts = new Map();
    for (const item of all) {
      for (const cat of item.categories || []) {
        counts.set(cat, (counts.get(cat) || 0) + 1);
      }
    }
    const topCats = [...counts.entries()]
      .sort((a, b) => b[1] - a[1])
      .slice(0, 7)
      .map(([name]) => name);

    if (exploreChips) {
      exploreChips.innerHTML = "";
      const entries = [{ name: "", label: "All" }, ...topCats.map((c) => ({ name: c, label: c }))];
      for (const entry of entries) {
        const btn = document.createElement("button");
        btn.type = "button";
        btn.className = "explore-chip";
        btn.setAttribute("role", "tab");
        btn.setAttribute("aria-selected", String(state.exploreCategory === entry.name));
        btn.textContent = entry.label;
        btn.addEventListener("click", () => {
          state.exploreCategory = entry.name;
          renderExploreView();
        });
        exploreChips.appendChild(btn);
      }
    }

    const filtered = state.exploreCategory
      ? all.filter((w) =>
          (w.categories || []).some((c) => c.toLowerCase() === state.exploreCategory.toLowerCase())
        )
      : all;

    if (exploreGrid) {
      exploreGrid.innerHTML = "";
      for (const item of filtered.slice(0, 24)) {
        exploreGrid.appendChild(createCinemaCard(item, taste, taste.count > 0));
      }
    }
  }

  // Navigation Tabs
  const viewHome = document.getElementById("viewHome");
  const viewMyList = document.getElementById("viewMyList");
  const viewExplore = document.getElementById("viewExplore");
  const cinemaMain = document.getElementById("cinemaMain");

  function switchTab(tab) {
    state.activeTab = tab;
    document.querySelectorAll(".nav-tab").forEach((btn) => {
      btn.classList.toggle("is-active", btn.dataset.nav === tab);
    });
    if (viewHome) viewHome.hidden = tab !== "home";
    if (viewMyList) viewMyList.hidden = tab !== "mylist";
    if (viewExplore) viewExplore.hidden = tab !== "explore";
    if (cinemaMain) cinemaMain.scrollTop = 0;

    if (tab === "mylist") renderMyListView();
    if (tab === "explore") {
      ensureCatalogLoaded().then(() => renderExploreView());
      renderExploreView();
    }
  }

  document.querySelectorAll(".nav-tab").forEach((btn) => {
    btn.addEventListener("click", () => switchTab(btn.dataset.nav || "home"));
  });
  document.getElementById("brandHomeBtn")?.addEventListener("click", () => switchTab("home"));
  document.getElementById("exploreSeeAllBtn")?.addEventListener("click", () => switchTab("explore"));

  // Detail / More Info Modal
  function isDetailOpen() {
    return detailOverlay?.dataset.open === "true";
  }

  function updateDetailMyListButton(item) {
    const saved = state.savedIds.has(item.id);
    if (detailMyListLabel) {
      detailMyListLabel.textContent = saved ? "✓ In My List" : "+ My List";
    }
  }

  function openDetailModal(item) {
    if (!detailOverlay || !item) return;
    closeSchedulePopover();
    state.detailItem = item;
    const taste = computeTasteWeights();
    const matchPct = scoreWallpaper(item, taste);

    if (detailImg) {
      detailImg.src = item.src || item.thumbUrl;
      detailImg.alt = item.title;
    }
    if (detailMatch) {
      if (matchPct) {
        detailMatch.textContent = `${matchPct}% Match`;
        detailMatch.hidden = false;
      } else {
        detailMatch.hidden = true;
      }
    }
    const objLabel = primaryObjectLabel(item);
    if (detailObjectBadge) {
      detailObjectBadge.textContent = objLabel;
      detailObjectBadge.hidden = !objLabel;
    }
    const quality = formatQuality(item.width, item.height);
    if (detailQuality) {
      detailQuality.textContent = quality;
      detailQuality.hidden = !quality;
    }
    if (detailTitle) detailTitle.textContent = item.title;
    if (detailDescription) {
      detailDescription.textContent =
        item.description ||
        `Verified Hubble Space Telescope observation${objLabel ? ` featuring ${objLabel}` : ""}.`;
    }
    if (detailSetInAppLink) {
      detailSetInAppLink.href = `spacewall://w/${item.id}`;
    }
    if (fullImageLink) {
      fullImageLink.href = item.fullUrl || `https://cdn.esahubble.org/archives/images/large/${item.id}.jpg`;
    }
    if (detailEsaLink) {
      detailEsaLink.href = item.detailsUrl || `https://esahubble.org/images/${item.id}/`;
    }
    if (detailObjectsVal) {
      detailObjectsVal.textContent = item.objects?.length ? item.objects.join(", ") : "Deep-sky observation";
    }
    if (detailTypeVal) {
      detailTypeVal.textContent = formatObjectType(item.objectType) || item.categories?.[0] || "Hubble Observation";
    }
    if (detailConstVal) {
      detailConstVal.textContent = item.constellation || "—";
    }
    if (detailResVal) {
      detailResVal.textContent =
        item.width && item.height ? `${item.width} × ${item.height} px` : "Full HD+";
    }
    if (detailIdVal) {
      detailIdVal.textContent = item.id;
    }
    if (creditRow) {
      creditRow.textContent = `Credit: ${item.credit || "ESA/Hubble & NASA"}`;
    }
    updateDetailMyListButton(item);

    detailOverlay.dataset.open = "true";
    detailOverlay.setAttribute("aria-hidden", "false");
    detailOverlay.inert = false;
  }

  function closeDetailModal() {
    if (!detailOverlay) return;
    detailOverlay.dataset.open = "false";
    detailOverlay.setAttribute("aria-hidden", "true");
    detailOverlay.inert = true;
    state.detailItem = null;
  }

  moreInfoBtn?.addEventListener("click", () => openDetailModal(state.pool[state.index]));
  heroMyListBtn?.addEventListener("click", () => toggleMyList(state.pool[state.index]));
  document.getElementById("detailCloseBtn")?.addEventListener("click", closeDetailModal);
  detailOverlay?.addEventListener("click", (e) => {
    if (e.target === detailOverlay) closeDetailModal();
  });
  detailSetPreviewBtn?.addEventListener("click", () => {
    const item = state.detailItem;
    closeDetailModal();
    if (item) {
      selectWallpaper(item, "detail", false);
      switchTab("home");
    }
  });
  detailSetInAppLink?.addEventListener("click", () => {
    if (state.detailItem?.id) triggerOpenInApp(state.detailItem.id, "detail");
  });
  detailMyListBtn?.addEventListener("click", () => {
    if (state.detailItem) toggleMyList(state.detailItem);
  });

  // Schedule Popover & Frequency Logic
  function setSchedulePopoverOpen(open) {
    if (!schedulePopover) return;
    schedulePopover.dataset.open = String(open);
    schedulePopover.setAttribute("aria-hidden", String(!open));
    schedulePopover.inert = !open;
    scheduleMenuBtn?.setAttribute("aria-expanded", String(open));
  }

  function closeSchedulePopover() {
    setSchedulePopoverOpen(false);
  }

  scheduleMenuBtn?.addEventListener("click", (e) => {
    e.stopPropagation();
    const isOpen = schedulePopover?.dataset.open === "true";
    setSchedulePopoverOpen(!isOpen);
  });

  function updateScheduleUi() {
    const isManual = state.frequency === "manual";
    if (pauseBtn) pauseBtn.disabled = isManual;
    if (pauseBtnLabel) pauseBtnLabel.textContent = state.isPaused ? "Resume" : "Pause";
    if (heroPauseBtn) {
      heroPauseBtn.hidden = isManual;
      heroPauseBtn.title = state.isPaused ? "Resume auto-change" : "Pause auto-change";
      heroPauseBtn.innerHTML = state.isPaused
        ? '<svg viewBox="0 0 16 16" width="10" height="10" fill="currentColor" aria-hidden="true"><polygon points="4,3 13,8 4,13"></polygon></svg>'
        : '<svg viewBox="0 0 16 16" width="10" height="10" fill="currentColor" aria-hidden="true"><rect x="3.5" y="3" width="3" height="10" rx="0.8"></rect><rect x="9.5" y="3" width="3" height="10" rx="0.8"></rect></svg>';
    }

    const shortLabels = {
      manual: "Manual",
      every5Minutes: "5 min",
      every15Minutes: "15 min",
      hourly: "Hourly",
      daily: "Daily",
    };
    if (scheduleBtnLabel) {
      scheduleBtnLabel.textContent = state.isPaused && !isManual ? "Paused" : shortLabels[state.frequency] || "Hourly";
    }
    if (scheduleDot) {
      scheduleDot.classList.toggle("is-paused", state.isPaused && !isManual);
      scheduleDot.classList.toggle("is-manual", isManual);
    }

    const statusLabels = {
      manual: "Manual mode",
      every5Minutes: state.isPaused ? "Paused" : "Next in 5 min",
      every15Minutes: state.isPaused ? "Paused" : "Next in 15 min",
      hourly: state.isPaused ? "Paused" : "Next in 1 hr",
      daily: state.isPaused ? "Paused" : "Next in 24 hr",
    };
    if (statusText) statusText.textContent = statusLabels[state.frequency] || "Scheduled";
  }

  function resetAutoTimer() {
    if (state.autoTimer) {
      clearInterval(state.autoTimer);
      state.autoTimer = null;
    }
    const intervalsMs = {
      every5Minutes: 5 * 60 * 1000,
      every15Minutes: 15 * 60 * 1000,
      hourly: 60 * 60 * 1000,
      daily: 24 * 60 * 60 * 1000,
    };
    const ms = intervalsMs[state.frequency];
    if (ms && !state.isPaused) {
      state.autoTimer = setInterval(() => {
        goNextWallpaper("auto");
      }, ms);
    }
  }

  frequencySelect?.addEventListener("change", () => {
    state.frequency = frequencySelect.value;
    if (state.frequency !== "manual") state.isPaused = false;
    updateScheduleUi();
    resetAutoTimer();
    track("preview_setting_changed", { setting: "frequency", value: state.frequency });
  });

  displaySelect?.addEventListener("change", () => {
    track("preview_setting_changed", { setting: "displays", value: displaySelect.value });
  });

  function togglePause() {
    if (state.frequency === "manual") return;
    state.isPaused = !state.isPaused;
    updateScheduleUi();
    resetAutoTimer();
    track("preview_setting_changed", { setting: "paused", value: state.isPaused });
  }

  pauseBtn?.addEventListener("click", togglePause);
  heroPauseBtn?.addEventListener("click", togglePause);
  nextBtn?.addEventListener("click", () => goNextWallpaper("button"));

  // Show / Hide floating Space Wall window
  const appWindow = document.getElementById("appWindow");
  const dockAppBtn = document.getElementById("dockAppBtn");

  let tx = 0;
  let ty = 0;
  let activePointerId = null;

  function applyWindowTransform() {
    if (!appWindow) return;
    if (state.windowHidden) {
      appWindow.style.transform = `translate3d(${tx}px, ${ty + 20}px, 0) scale(0.95)`;
    } else {
      appWindow.style.transform = `translate3d(${tx}px, ${ty}px, 0) scale(1)`;
    }
  }

  function setWindowHidden(hidden, instant = false) {
    state.windowHidden = hidden;
    if (instant) appWindow?.classList.add("is-instant");
    else appWindow?.classList.remove("is-instant");
    appWindow?.classList.toggle("is-hidden", hidden);
    dockAppBtn?.classList.toggle("is-open", !hidden);
    applyWindowTransform();
    if (instant) {
      requestAnimationFrame(() => appWindow?.classList.remove("is-instant"));
    }
  }

  document.getElementById("winCloseBtn")?.addEventListener("click", () => setWindowHidden(true));
  document.getElementById("winMinBtn")?.addEventListener("click", () => setWindowHidden(true));
  dockAppBtn?.addEventListener("click", () => setWindowHidden(!state.windowHidden));

  // Draggable & Resizable macOS window
  const dragHandle = document.getElementById("windowDragHandle");
  let isExpanded = false;
  let savedBounds = null;

  function clearCustomWindowSize() {
    if (!appWindow) return;
    appWindow.style.width = "";
    appWindow.style.height = "";
  }

  function toggleExpandWindow() {
    if (!appWindow) return;
    appWindow.classList.add("is-animating");
    setTimeout(() => appWindow.classList.remove("is-animating"), 240);
    if (!isExpanded) {
      savedBounds = {
        width: appWindow.style.width,
        height: appWindow.style.height,
        tx,
        ty,
      };
      isExpanded = true;
      tx = 0;
      ty = 0;
      appWindow.style.width = `${Math.max(720, window.innerWidth - 32)}px`;
      appWindow.style.height = `${Math.max(480, window.innerHeight - 104)}px`;
      applyWindowTransform();
    } else {
      isExpanded = false;
      if (savedBounds) {
        appWindow.style.width = savedBounds.width;
        appWindow.style.height = savedBounds.height;
        tx = savedBounds.tx;
        ty = savedBounds.ty;
      } else {
        clearCustomWindowSize();
        tx = 0;
        ty = 0;
      }
      savedBounds = null;
      applyWindowTransform();
    }
  }

  document.getElementById("winCenterBtn")?.addEventListener("click", toggleExpandWindow);

  dragHandle?.addEventListener("dblclick", (e) => {
    if (e.target.closest("button, select, input, a, .schedule-popover")) return;
    toggleExpandWindow();
  });

  dragHandle?.addEventListener("pointerdown", (e) => {
    if (e.target.closest("button, select, input, a, .schedule-popover") || activePointerId !== null) return;
    e.preventDefault();
    activePointerId = e.pointerId;
    dragHandle.setPointerCapture?.(e.pointerId);

    const startX = e.clientX - tx;
    const startY = e.clientY - ty;
    appWindow?.classList.add("is-dragging");

    const onMove = (ev) => {
      if (ev.pointerId !== activePointerId) return;
      const winW = appWindow?.offsetWidth || 1040;
      const winH = appWindow?.offsetHeight || 660;
      const maxX = Math.max(24, (window.innerWidth - winW) / 2 + 120);
      const maxY = Math.max(16, (window.innerHeight - winH) / 2 + 40);
      tx = Math.max(-maxX, Math.min(maxX, ev.clientX - startX));
      ty = Math.max(-maxY, Math.min(maxY, ev.clientY - startY));
      applyWindowTransform();
    };

    const onEnd = (ev) => {
      if (ev.pointerId !== activePointerId) return;
      activePointerId = null;
      dragHandle.releasePointerCapture?.(ev.pointerId);
      appWindow?.classList.remove("is-dragging");
      dragHandle.removeEventListener("pointermove", onMove);
      dragHandle.removeEventListener("pointerup", onEnd);
      dragHandle.removeEventListener("pointercancel", onEnd);
    };

    dragHandle.addEventListener("pointermove", onMove);
    dragHandle.addEventListener("pointerup", onEnd);
    dragHandle.addEventListener("pointercancel", onEnd);
  });

  // Native 8-way edge & corner resizing (opposite edge stays pinned cleanly)
  document.querySelectorAll(".resize-handle[data-resize]").forEach((handle) => {
    handle.addEventListener("pointerdown", (e) => {
      if (!appWindow || activePointerId !== null) return;
      e.preventDefault();
      e.stopPropagation();

      const dir = handle.dataset.resize || "";
      const hasE = dir.includes("e");
      const hasW = dir.includes("w");
      const hasS = dir.includes("s");
      const hasN = dir.includes("n");

      activePointerId = e.pointerId;
      handle.setPointerCapture?.(e.pointerId);
      isExpanded = false;
      savedBounds = null;

      const rect = appWindow.getBoundingClientRect();
      const startW = rect.width;
      const startH = rect.height;
      const startX = e.clientX;
      const startY = e.clientY;
      const startTx = tx;
      const startTy = ty;

      appWindow.classList.add("is-resizing");

      const onMove = (ev) => {
        if (ev.pointerId !== activePointerId) return;
        const dx = ev.clientX - startX;
        const dy = ev.clientY - startY;

        const minW = Math.min(680, window.innerWidth - 32);
        const maxW = Math.max(minW, window.innerWidth - 28);
        const minH = Math.min(460, window.innerHeight - 108);
        const maxH = Math.max(minH, window.innerHeight - 100);

        let nextW = startW;
        let nextH = startH;

        if (hasE) nextW = Math.max(minW, Math.min(maxW, startW + dx));
        if (hasW) nextW = Math.max(minW, Math.min(maxW, startW - dx));
        if (hasS) nextH = Math.max(minH, Math.min(maxH, startH + dy));
        if (hasN) nextH = Math.max(minH, Math.min(maxH, startH - dy));

        const dw = nextW - startW;
        const dh = nextH - startH;

        appWindow.style.width = `${Math.round(nextW)}px`;
        appWindow.style.height = `${Math.round(nextH)}px`;

        if (hasE) tx = startTx + dw / 2;
        else if (hasW) tx = startTx - dw / 2;

        if (hasS) ty = startTy + dh / 2;
        else if (hasN) ty = startTy - dh / 2;

        applyWindowTransform();
      };

      const onEnd = (ev) => {
        if (ev.pointerId !== activePointerId) return;
        activePointerId = null;
        handle.releasePointerCapture?.(ev.pointerId);
        appWindow.classList.remove("is-resizing");
        handle.removeEventListener("pointermove", onMove);
        handle.removeEventListener("pointerup", onEnd);
        handle.removeEventListener("pointercancel", onEnd);
      };

      handle.addEventListener("pointermove", onMove);
      handle.addEventListener("pointerup", onEnd);
      handle.addEventListener("pointercancel", onEnd);
    });
  });

  window.addEventListener("resize", () => {
    if (!appWindow || (!appWindow.style.width && !appWindow.style.height)) return;
    const maxW = window.innerWidth - 28;
    const maxH = window.innerHeight - 100;
    if (appWindow.offsetWidth > maxW) appWindow.style.width = `${maxW}px`;
    if (appWindow.offsetHeight > maxH) appWindow.style.height = `${maxH}px`;
  });

  // Origin-aware Downloads popover sheet
  const downloadsSheet = document.getElementById("downloadsSheet");
  const allPlatformsBtn = document.getElementById("allPlatformsBtn");

  function setSheetOpen(open) {
    if (!downloadsSheet) return;
    const wasOpen = downloadsSheet.dataset.open === "true";
    downloadsSheet.dataset.open = String(open);
    downloadsSheet.setAttribute("aria-hidden", String(!open));
    downloadsSheet.inert = !open;
    allPlatformsBtn?.setAttribute("aria-expanded", String(open));
    if (!wasOpen && open) {
      track("downloads_sheet_opened", { detected_os: detected });
    }
  }

  function closeDownloadsSheet() {
    setSheetOpen(false);
  }

  function toggleDownloadsSheet(forceOpen) {
    const isOpen = downloadsSheet?.dataset.open === "true";
    const willOpen = typeof forceOpen === "boolean" ? forceOpen : !isOpen;
    setSheetOpen(willOpen);
  }

  allPlatformsBtn?.addEventListener("click", (e) => {
    e.stopPropagation();
    closeSchedulePopover();
    toggleDownloadsSheet();
  });
  document.getElementById("sheetCloseBtn")?.addEventListener("click", closeDownloadsSheet);

  document.addEventListener("click", (e) => {
    if (!e.target.closest("#downloadsSheet") && !e.target.closest("#allPlatformsBtn")) {
      closeDownloadsSheet();
    }
    if (!e.target.closest("#schedulePopover") && !e.target.closest("#scheduleMenuBtn")) {
      closeSchedulePopover();
    }
  });

  // Keyboard shortcuts
  document.addEventListener("keydown", (e) => {
    if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") {
      e.preventDefault();
      if (isSearchOpen()) closeSearch();
      else openSearch("shortcut");
      return;
    }
    if (e.key === "Escape") {
      if (isSearchOpen()) {
        closeSearch();
        return;
      }
      if (isDetailOpen()) {
        closeDetailModal();
        return;
      }
      closeSchedulePopover();
      closeDownloadsSheet();
      return;
    }
    if (isSearchOpen() || isDetailOpen()) return;
    if (e.target.tagName === "SELECT" || e.target.tagName === "INPUT") return;
    if (e.key === "/" && !e.metaKey && !e.ctrlKey && !e.altKey) {
      e.preventDefault();
      openSearch("slash");
      return;
    }
    if (e.code === "Space" || e.key === "ArrowRight") {
      e.preventDefault();
      goNextWallpaper("keyboard");
    } else if (e.key.toLowerCase() === "h" && !e.metaKey && !e.ctrlKey) {
      setWindowHidden(!state.windowHidden, true);
    } else if (e.key.toLowerCase() === "r" && (e.metaKey || e.ctrlKey)) {
      e.preventDefault();
      goNextWallpaper("keyboard");
    }
  });

  // Search Modal (instant local catalog + debounced Ceisium /api/search)
  const openSearchBtn = document.getElementById("openSearchBtn");
  const searchKbdHint = document.getElementById("searchKbdHint");
  const searchOverlay = document.getElementById("searchOverlay");
  const searchInput = document.getElementById("searchInput");
  const searchCloseBtn = document.getElementById("searchCloseBtn");
  const searchChips = document.getElementById("searchChips");
  const searchResults = document.getElementById("searchResults");
  const searchStatus = document.getElementById("searchStatus");
  const searchSpinner = document.getElementById("searchSpinner");

  let catalogData = null;
  let catalogPromise = null;
  let activeCategory = "";
  let searchDebounce = null;
  let searchSeq = 0;

  function isSearchOpen() {
    return searchOverlay?.dataset.open === "true";
  }

  async function ensureCatalogLoaded() {
    if (catalogData) return catalogData;
    if (!catalogPromise) {
      catalogPromise = fetch("/api/catalog.json")
        .then((res) => (res.ok ? res.json() : null))
        .then((data) => {
          if (data && Array.isArray(data.wallpapers)) {
            catalogData = data;
            renderCategoryChips();
            renderHomeRails();
            if (state.activeTab === "explore") renderExploreView();
          }
          return catalogData;
        })
        .catch(() => null);
    }
    return catalogPromise;
  }

  function renderCategoryChips() {
    if (!searchChips) return;
    let topCategories = (catalogData?.categories || []).slice(0, 8).map((c) => c.name);
    if (topCategories.length === 0) {
      const seen = new Set();
      for (const item of state.pool) {
        for (const c of item.categories || []) seen.add(c);
      }
      topCategories = [...seen].slice(0, 8);
    }
    const chips = [{ name: "", label: "All" }, ...topCategories.map((name) => ({ name, label: name }))];
    searchChips.innerHTML = "";
    for (const chip of chips) {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "search-chip";
      btn.setAttribute("role", "tab");
      btn.setAttribute("aria-selected", String(activeCategory === chip.name));
      btn.textContent = chip.label;
      btn.addEventListener("click", () => {
        activeCategory = chip.name;
        searchChips.querySelectorAll(".search-chip").forEach((el) => {
          el.setAttribute("aria-selected", String(el === btn));
        });
        runSearch(searchInput?.value || "", true);
      });
      searchChips.appendChild(btn);
    }
  }

  function extractDirectId(raw) {
    const trimmed = raw.trim();
    const urlMatch = /(?:https?:\/\/(?:www\.)?spacewall\.app\/w\/|spacewall:\/\/w\/|esahubble\.org\/images\/)([a-z0-9_-]{1,48})/i.exec(
      trimmed
    );
    if (urlMatch) return urlMatch[1];
    if (/^(?:heic|potw|potm|opo|ann|stsci-h-p|hubble)[a-z0-9_-]{2,40}$/i.test(trimmed)) return trimmed;
    return null;
  }

  function localSearchCatalog(query, category) {
    const list = catalogData?.wallpapers || state.pool;
    const catLower = category.trim().toLowerCase();
    const filtered = catLower
      ? list.filter((w) => (w.categories || []).some((c) => c.toLowerCase() === catLower))
      : list;
    const trimmed = query.trim().toLowerCase();
    if (!trimmed) return filtered.slice(0, 24);
    const directId = extractDirectId(trimmed);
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
    return scored.slice(0, 24).map((s) => s.item);
  }

  async function selectWallpaperFromSearch(item) {
    closeSearch();
    if (!item?.id) return;
    track("search_result_selected", { image_id: item.id, query: (searchInput?.value || "").trim().slice(0, 80) });
    await selectWallpaper(item, "search", true);
    switchTab("home");
    setWindowHidden(false);
  }

  function renderSearchResults(items, metaText) {
    if (!searchResults) return;
    if (searchStatus && metaText) searchStatus.textContent = metaText;
    if (!items || items.length === 0) {
      searchResults.innerHTML =
        '<div class="search-empty">No matching Hubble observations found. Try a nebula, galaxy, NGC ID, or paste a spacewall.app link.</div>';
      return;
    }
    const grid = document.createElement("div");
    grid.className = "search-grid";
    for (const item of items) {
      const tile = document.createElement("div");
      tile.className = "search-tile";
      tile.setAttribute("role", "button");
      tile.setAttribute("tabindex", "0");

      const thumbWrap = document.createElement("div");
      thumbWrap.className = "search-tile-thumb";
      const img = document.createElement("img");
      img.loading = "lazy";
      img.decoding = "async";
      img.src = item.thumbUrl || item.src;
      img.alt = item.title;
      thumbWrap.appendChild(img);

      const body = document.createElement("div");
      body.className = "search-tile-body";

      const titleEl = document.createElement("div");
      titleEl.className = "search-tile-title";
      titleEl.textContent = item.title;

      const metaEl = document.createElement("div");
      metaEl.className = "search-tile-meta";
      const metaParts = [
        item.objects?.[0],
        formatObjectType(item.objectType) || item.constellation,
        item.year,
      ].filter(Boolean);
      metaEl.textContent = metaParts.join(" · ") || item.id;

      const actions = document.createElement("div");
      actions.className = "search-tile-actions";
      const idSpan = document.createElement("span");
      idSpan.className = "search-tile-meta";
      idSpan.textContent = item.id;

      const appLink = document.createElement("a");
      appLink.className = "search-tile-app-link";
      appLink.href = `spacewall://w/${item.id}`;
      appLink.textContent = "Set in App";
      appLink.addEventListener("click", (ev) => {
        ev.stopPropagation();
        triggerOpenInApp(item.id, "search");
      });

      actions.appendChild(idSpan);
      actions.appendChild(appLink);
      body.appendChild(titleEl);
      body.appendChild(metaEl);
      body.appendChild(actions);

      tile.appendChild(thumbWrap);
      tile.appendChild(body);
      tile.addEventListener("click", () => selectWallpaperFromSearch(item));
      tile.addEventListener("keydown", (ev) => {
        if (ev.key === "Enter" || ev.key === " ") {
          ev.preventDefault();
          selectWallpaperFromSearch(item);
        }
      });
      grid.appendChild(tile);
    }
    searchResults.innerHTML = "";
    searchResults.appendChild(grid);
  }

  function runSearch(rawQuery, immediateRemote = false) {
    const q = (rawQuery || "").trim();
    const localHits = localSearchCatalog(q, activeCategory);
    const totalCount = catalogData?.count || state.pool.length;
    renderSearchResults(
      localHits,
      q
        ? `${localHits.length} quick matches`
        : `${activeCategory ? `${activeCategory} · ` : ""}${totalCount} Hubble observations`
    );

    if (searchDebounce) clearTimeout(searchDebounce);
    if (!q || q.length < 2) {
      if (searchSpinner) searchSpinner.hidden = true;
      return;
    }

    const seq = ++searchSeq;
    const delay = immediateRemote ? 0 : 260;
    searchDebounce = setTimeout(async () => {
      if (searchSpinner) searchSpinner.hidden = false;
      try {
        const params = new URLSearchParams({ q, limit: "24" });
        if (activeCategory) params.set("category", activeCategory);
        const res = await fetch(`/api/search?${params.toString()}`);
        if (!res.ok || seq !== searchSeq) return;
        const data = await res.json();
        if (seq !== searchSeq) return;
        const results = Array.isArray(data.results) ? data.results : [];
        const providerLabel =
          data.provider === "ceisium"
            ? `${results.length} results via Ceisium${data.latencyMs ? ` · ${data.latencyMs}ms` : ""}`
            : `${results.length} results`;
        renderSearchResults(results, providerLabel);
        track("search_queried", {
          query_length: q.length,
          result_count: results.length,
          provider: data.provider || "catalog",
          category: activeCategory || "all",
        });
      } catch {
        // keep instant local hits
      } finally {
        if (seq === searchSeq && searchSpinner) searchSpinner.hidden = true;
      }
    }, delay);
  }

  async function openSearch(trigger = "button") {
    if (!searchOverlay) return;
    closeDownloadsSheet();
    closeSchedulePopover();
    closeDetailModal();
    searchOverlay.dataset.open = "true";
    searchOverlay.setAttribute("aria-hidden", "false");
    searchOverlay.inert = false;
    track("search_opened", { trigger });
    requestAnimationFrame(() => searchInput?.focus());
    renderCategoryChips();
    await ensureCatalogLoaded();
    runSearch(searchInput?.value || "");
  }

  function closeSearch() {
    if (!searchOverlay) return;
    searchOverlay.dataset.open = "false";
    searchOverlay.setAttribute("aria-hidden", "true");
    searchOverlay.inert = true;
  }

  openSearchBtn?.addEventListener("click", () => openSearch("button"));
  searchCloseBtn?.addEventListener("click", closeSearch);
  searchOverlay?.addEventListener("click", (e) => {
    if (e.target === searchOverlay) closeSearch();
  });
  searchInput?.addEventListener("input", () => runSearch(searchInput.value));
  searchInput?.addEventListener("keydown", (e) => {
    if (e.key === "Enter") {
      e.preventDefault();
      runSearch(searchInput.value, true);
    }
  });

  // OS detection & real release metadata hydration
  function detectPlatform() {
    const ua = (navigator.userAgent || "").toLowerCase();
    const platform = (navigator.platform || "").toLowerCase();
    if (platform.includes("mac") || ua.includes("mac os")) return "macos";
    if (platform.includes("win") || ua.includes("windows")) return "windows";
    if (platform.includes("linux") || ua.includes("linux")) return "linux";
    return "macos";
  }

  function formatBytes(bytes) {
    if (typeof bytes !== "number" || !Number.isFinite(bytes) || bytes <= 0) return "";
    if (bytes < 1024 * 1024) return `${Math.round(bytes / 1024)} KB`;
    return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  }

  const detected = detectPlatform();
  if (searchKbdHint && detected !== "macos") {
    searchKbdHint.textContent = "Ctrl K";
  }
  document
    .querySelector(`.platform-group[data-platform="${detected}"]`)
    ?.classList.add("is-detected");

  const PRIMARY_BY_OS = {
    macos: { id: "macos", label: "Download for macOS" },
    windows: { id: "windows-exe", label: "Download for Windows" },
    linux: { id: "linux-deb", label: "Download for Linux" },
  };

  const RELEASE_META = {
    macos: { platform: "macos", format: ".dmg" },
    "windows-exe": { platform: "windows", format: ".exe" },
    "windows-msi": { platform: "windows", format: ".msi" },
    "linux-deb": { platform: "linux", format: ".deb" },
    "linux-appimage": { platform: "linux", format: ".AppImage" },
  };
  let releasesById = new Map();

  function trackDownloadClick(releaseId, source) {
    const hydrated = releasesById.get(releaseId);
    const fallback = RELEASE_META[releaseId] || {};
    track(
      "download_clicked",
      {
        release_id: releaseId,
        platform: hydrated?.platform || fallback.platform || detected,
        format: hydrated?.format || fallback.format || "",
        source,
        detected_os: detected,
      },
      "page_exit"
    );
  }

  document.getElementById("primaryDownloadBtn")?.addEventListener("click", () => {
    const primarySpec = PRIMARY_BY_OS[detected] || PRIMARY_BY_OS.macos;
    trackDownloadClick(primarySpec.id, "dock");
  });

  document.querySelectorAll("#downloadsSheet .dl-row[data-release-id]").forEach((el) => {
    el.addEventListener("click", () => {
      const id = el.getAttribute("data-release-id");
      if (id) trackDownloadClick(id, "sheet");
    });
  });

  async function loadReleases() {
    try {
      const res = await fetch("/api/releases");
      if (!res.ok) return;
      const data = await res.json();

      const byId = new Map((data.releases || []).map((r) => [r.id, r]));
      releasesById = byId;
      const primarySpec = PRIMARY_BY_OS[detected] || PRIMARY_BY_OS.macos;
      const primaryRelease = byId.get(primarySpec.id);
      const version = primaryRelease?.version || data.version;
      const sub = document.getElementById("sheetVersion");
      if (sub && version) sub.textContent = `v${version} · Free · No account required`;
      const primaryBtn = document.getElementById("primaryDownloadBtn");
      const primaryLabel = document.getElementById("primaryDownloadLabel");
      const primaryMeta = document.getElementById("primaryDownloadMeta");

      if (primaryBtn && primaryLabel) {
        primaryLabel.textContent = primarySpec.label;
        if (primaryRelease?.available) {
          primaryBtn.href = primaryRelease.url;
          if (primaryMeta) {
            primaryMeta.textContent = `${primaryRelease.format} · ${formatBytes(primaryRelease.sizeBytes)}`;
          }
        }
      }

      for (const rel of data.releases || []) {
        const sizeEl = document.querySelector(`[data-size-for="${rel.id}"]`);
        const linkEl = document.querySelector(`[data-release-id="${rel.id}"]`);
        if (rel.available) {
          if (linkEl && rel.url) linkEl.href = rel.url;
          if (sizeEl) sizeEl.textContent = formatBytes(rel.sizeBytes);
          linkEl?.classList.remove("is-pending");
        } else {
          if (sizeEl) sizeEl.textContent = "Soon";
          linkEl?.classList.add("is-pending");
        }
      }
    } catch {
      // keep fallback links
    }
  }

  // Boot
  initAnalytics();
  updateMyListUi();
  applyMetadata(state.pool[0]);
  renderHomeRails();
  updateScheduleUi();
  preloadImage(state.pool[0].src).catch(() => {});
  warmUpcoming(3);
  setTimeout(() => ensureCatalogLoaded(), 400);
  setTimeout(() => fetchMoreWallpapers(), 1400);
  loadReleases();
})();
