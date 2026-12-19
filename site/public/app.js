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
          // fall through to keepalive fetch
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

  // Start with the shared image, including photos outside the built-in set.
  const pool = [...featured];
  const shared = document.body.dataset.wallpaper;
  if (shared) {
    const photo = JSON.parse(decodeURIComponent(shared));
    const index = pool.findIndex((item) => item.id === photo.id);
    if (index >= 0) pool.splice(index, 1);
    pool.unshift(photo);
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
    archivePage: 1,
    loadingArchive: false,
    autoTimer: null,
  };

  // Preload cache: src -> Promise<void> (rejects cleanly & evicts on error)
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
      if (item) {
        preloadImage(item.src).catch(() => {});
      }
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
  const statusText = document.getElementById("statusText");
  const nextBtn = document.getElementById("nextBtn");
  const nextSpinner = document.getElementById("nextSpinner");
  const nextIcon = document.getElementById("nextIcon");
  const nextBtnLabel = document.getElementById("nextBtnLabel");
  const updatingPill = document.getElementById("updatingPill");
  const pauseBtn = document.getElementById("pauseBtn");
  const pauseBtnLabel = document.getElementById("pauseBtnLabel");
  const frequencySelect = document.getElementById("frequencySelect");
  const displaySelect = document.getElementById("displaySelect");

  function applyMetadata(item) {
    if (imageTitle) imageTitle.textContent = item.title;
    if (metaRow) {
      const parts = [];
      if (item.year) parts.push(item.year);
      if (item.width && item.height) parts.push(`${item.width} × ${item.height}`);
      metaRow.textContent = parts.join(" · ");
    }
    if (creditRow) creditRow.textContent = `Credit: ${item.credit}`;
    if (detailsLink) detailsLink.href = item.detailsUrl;
    if (fullImageLink) fullImageLink.href = item.fullUrl;
    if (setInAppLink) setInAppLink.href = `spacewall://w/${item.id}`;
    if (!postOnX) return;
    const name = item.title.trim().replace(/\s+/g, " ");
    const heading = name && [...name].length <= 90 ? `“${name}”\n\n` : "";
    const composer = new URL("https://x.com/intent/tweet");
    composer.searchParams.set("text", heading + "A Hubble wallpaper from Space Wall 🔭");
    composer.searchParams.set("url", `https://spacewall.app/w/${item.id}?utm_source=x&utm_medium=social&utm_campaign=wallpaper&utm_content=web`);
    postOnX.href = composer.href;
    postOnX.hidden = false;
  }

  function setLoadingUi(loading) {
    if (nextBtn) nextBtn.disabled = loading;
    if (nextSpinner) nextSpinner.hidden = !loading;
    if (nextIcon) nextIcon.hidden = loading;
    if (nextBtnLabel) nextBtnLabel.textContent = loading ? "Fetching…" : "Next Wallpaper";
    if (updatingPill) updatingPill.hidden = !loading;
  }

  async function goNextWallpaper(trigger = "button") {
    if (state.isSwitching) return;
    state.isSwitching = true;

    const maxTries = Math.min(4, state.pool.length);
    let loaded = false;

    for (let attempt = 0; attempt < maxTries; attempt++) {
      const nextIdx = (state.index + 1 + attempt) % state.pool.length;
      const candidate = state.pool[nextIdx];
      if (!candidate) continue;

      const alreadyWarm = preloadCache.has(candidate.src);
      let spinnerTimer = null;
      if (!alreadyWarm) {
        spinnerTimer = setTimeout(() => setLoadingUi(true), 120);
      }

      try {
        await preloadImage(candidate.src);
        if (spinnerTimer) clearTimeout(spinnerTimer);

        const incoming = state.activeLayer === "A" ? bgLayerB : bgLayerA;
        const outgoing = state.activeLayer === "A" ? bgLayerA : bgLayerB;

        if (incoming && outgoing) {
          incoming.src = candidate.src;
          incoming.alt = candidate.title;
          requestAnimationFrame(() => {
            incoming.classList.add("is-visible");
            outgoing.classList.remove("is-visible");
          });
          state.activeLayer = state.activeLayer === "A" ? "B" : "A";
        }

        if (previewImg) {
          previewImg.src = candidate.src;
          previewImg.alt = candidate.title;
        }

        state.index = nextIdx;
        applyMetadata(candidate);
        warmUpcoming(3);
        track("preview_wallpaper_cycled", { image_id: candidate.id, trigger });
        loaded = true;
        break;
      } catch {
        if (spinnerTimer) clearTimeout(spinnerTimer);
        continue;
      }
    }

    setLoadingUi(false);
    state.isSwitching = false;
    if (loaded) resetAutoTimer();
  }

  // Schedule / frequency logic
  function updateScheduleUi() {
    const isManual = state.frequency === "manual";
    if (pauseBtn) pauseBtn.hidden = isManual;
    if (pauseBtnLabel) pauseBtnLabel.textContent = state.isPaused ? "Resume" : "Pause";

    const labels = {
      manual: "Auto-change is off",
      every5Minutes: state.isPaused ? "Auto-change is paused" : "Next change in 5 min",
      every15Minutes: state.isPaused ? "Auto-change is paused" : "Next change in 15 min",
      hourly: state.isPaused ? "Auto-change is paused" : "Next change in 1 hr",
      daily: state.isPaused ? "Auto-change is paused" : "Next change tomorrow",
    };

    if (statusText) statusText.textContent = labels[state.frequency] || "Scheduled";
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

  pauseBtn?.addEventListener("click", () => {
    if (state.frequency === "manual") return;
    state.isPaused = !state.isPaused;
    updateScheduleUi();
    resetAutoTimer();
    track("preview_setting_changed", { setting: "paused", value: state.isPaused });
  });

  nextBtn?.addEventListener("click", () => goNextWallpaper("button"));

  // Theme toggle (switches Space Wall window + dock between Light parchment & Dark obsidian)
  const root = document.documentElement;
  const savedTheme = localStorage.getItem("spacewall-theme");
  if (savedTheme === "light" || savedTheme === "dark") {
    root.dataset.theme = savedTheme;
  }

  document.getElementById("themeToggle")?.addEventListener("click", () => {
    const currentlyDark =
      root.dataset.theme === "dark" ||
      (!root.dataset.theme && window.matchMedia("(prefers-color-scheme: dark)").matches);
    const next = currentlyDark ? "light" : "dark";
    root.dataset.theme = next;
    localStorage.setItem("spacewall-theme", next);
    track("preview_setting_changed", { setting: "theme", value: next });
  });

  // Show / Hide floating Space Wall window (instant on keyboard, smooth on click)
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
    if (instant) {
      appWindow?.classList.add("is-instant");
    } else {
      appWindow?.classList.remove("is-instant");
    }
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

  // Draggable macOS window via titlebar (pointer capture + direct transform, zero CSS-var cascade)
  const dragHandle = document.getElementById("windowDragHandle");

  document.getElementById("winCenterBtn")?.addEventListener("click", () => {
    tx = 0;
    ty = 0;
    applyWindowTransform();
  });

  dragHandle?.addEventListener("pointerdown", (e) => {
    if (e.target.closest("button") || activePointerId !== null) return;
    e.preventDefault();
    activePointerId = e.pointerId;
    dragHandle.setPointerCapture?.(e.pointerId);

    const startX = e.clientX - tx;
    const startY = e.clientY - ty;
    appWindow?.classList.add("is-dragging");

    const onMove = (ev) => {
      if (ev.pointerId !== activePointerId) return;
      const winW = appWindow?.offsetWidth || 416;
      const winH = appWindow?.offsetHeight || 580;
      const maxX = Math.max(24, (window.innerWidth - winW) / 2 - 12);
      const maxY = Math.max(16, (window.innerHeight - winH) / 2 - 48);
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
    toggleDownloadsSheet();
  });
  document.getElementById("sheetCloseBtn")?.addEventListener("click", closeDownloadsSheet);

  document.addEventListener("click", (e) => {
    if (!e.target.closest("#downloadsSheet") && !e.target.closest("#allPlatformsBtn")) {
      closeDownloadsSheet();
    }
  });

  // Keyboard shortcuts (instant window toggle — no sluggish animation on keyboard action)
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
      closeDownloadsSheet();
      return;
    }
    if (isSearchOpen()) return;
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
          }
          return catalogData;
        })
        .catch(() => null);
    }
    return catalogPromise;
  }

  function renderCategoryChips() {
    if (!searchChips || !catalogData) return;
    const topCategories = (catalogData.categories || []).slice(0, 8);
    const chips = [{ name: "", label: "All" }, ...topCategories.map((c) => ({ name: c.name, label: c.name }))];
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
    }

    setLoadingUi(true);
    try {
      await preloadImage(fullItem.src);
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
      applyMetadata(fullItem);
      if (window.history?.replaceState) {
        window.history.replaceState(null, "", `/w/${fullItem.id}`);
      }
      document.title = `${fullItem.title} · Space Wall`;
      setWindowHidden(false);
    } catch {
      // ignore failed image decode
    } finally {
      setLoadingUi(false);
    }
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
        item.year,
        item.constellation,
        item.objects?.[0],
        item.width && item.height ? `${item.width}×${item.height}` : null,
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
    searchOverlay.dataset.open = "true";
    searchOverlay.setAttribute("aria-hidden", "false");
    searchOverlay.inert = false;
    track("search_opened", { trigger });
    requestAnimationFrame(() => searchInput?.focus());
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
  applyMetadata(state.pool[0]);
  updateScheduleUi();
  preloadImage(state.pool[0].src).catch(() => {});
  warmUpcoming(3);
  setTimeout(() => fetchMoreWallpapers(), 1200);
  loadReleases();
})();
