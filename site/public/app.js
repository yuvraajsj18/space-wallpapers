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

  // Initial 8 verified pure-Hubble observations (2048x1536, hosted locally on Workers Assets)
  const INITIAL_WALLPAPERS = [
    {
      id: "heic0604a",
      title: "The magnificent starburst galaxy Messier 82",
      year: "2006",
      width: 9500,
      height: 7400,
      credit: "NASA, ESA and the Hubble Heritage Team (STScI/AURA)",
      src: "/previews/heic0604a.jpg",
      fullUrl: "https://cdn.esahubble.org/archives/images/large/heic0604a.jpg",
      detailsUrl: "https://esahubble.org/images/heic0604a/",
    },
    {
      id: "heic0706a",
      title: "Hubble's panoramic view of barred spiral galaxy NGC 1672",
      year: "2007",
      width: 5302,
      height: 3805,
      credit: "NASA, ESA, and The Hubble Heritage Team (STScI/AURA)",
      src: "/previews/heic0706a.jpg",
      fullUrl: "https://cdn.esahubble.org/archives/images/large/heic0706a.jpg",
      detailsUrl: "https://esahubble.org/images/heic0706a/",
    },
    {
      id: "heic0506a",
      title: "Out of this whirl: the Whirlpool Galaxy (M51) and companion",
      year: "2005",
      width: 11477,
      height: 7965,
      credit: "NASA, ESA, S. Beckwith (STScI), and The Hubble Heritage Team (STScI/AURA)",
      src: "/previews/heic0506a.jpg",
      fullUrl: "https://cdn.esahubble.org/archives/images/large/heic0506a.jpg",
      detailsUrl: "https://esahubble.org/images/heic0506a/",
    },
    {
      id: "heic1501a",
      title: "New view of the Pillars of Creation — visible light",
      year: "2015",
      width: 6780,
      height: 7071,
      credit: "NASA, ESA/Hubble and the Hubble Heritage Team",
      src: "/previews/heic1501a.jpg",
      fullUrl: "https://cdn.esahubble.org/archives/images/large/heic1501a.jpg",
      detailsUrl: "https://esahubble.org/images/heic1501a/",
    },
    {
      id: "heic0707a",
      title: "Star birth in the extreme — the Carina Nebula",
      year: "2007",
      width: 8000,
      height: 3900,
      credit: "NASA, ESA, N. Smith (UC Berkeley) and The Hubble Heritage Team",
      src: "/previews/heic0707a.jpg",
      fullUrl: "https://cdn.esahubble.org/archives/images/large/heic0707a.jpg",
      detailsUrl: "https://esahubble.org/images/heic0707a/",
    },
    {
      id: "heic0601a",
      title: "Hubble's sharpest view of the Orion Nebula",
      year: "2006",
      width: 18000,
      height: 18000,
      credit: "NASA, ESA, M. Robberto (STScI/ESA) and the Hubble Space Telescope Orion Treasury Project Team",
      src: "/previews/heic0601a.jpg",
      fullUrl: "https://cdn.esahubble.org/archives/images/large/heic0601a.jpg",
      detailsUrl: "https://esahubble.org/images/heic0601a/",
    },
    {
      id: "heic1107a",
      title: "A rose made of galaxies — Arp 273",
      year: "2011",
      width: 4000,
      height: 3770,
      credit: "NASA, ESA and the Hubble Heritage Team (STScI/AURA)",
      src: "/previews/heic1107a.jpg",
      fullUrl: "https://cdn.esahubble.org/archives/images/large/heic1107a.jpg",
      detailsUrl: "https://esahubble.org/images/heic1107a/",
    },
    {
      id: "heic0515a",
      title: "Most detailed image of the Crab Nebula",
      year: "2005",
      width: 3864,
      height: 3864,
      credit: "NASA, ESA, J. Hester and A. Loll (Arizona State University)",
      src: "/previews/heic0515a.jpg",
      fullUrl: "https://cdn.esahubble.org/archives/images/large/heic0515a.jpg",
      detailsUrl: "https://esahubble.org/images/heic0515a/",
    },
  ];

  // Start with the shared image, including photos outside the built-in set.
  const shared = document.body.dataset.wallpaper;
  if (shared) {
    const photo = JSON.parse(decodeURIComponent(shared));
    const index = INITIAL_WALLPAPERS.findIndex((item) => item.id === photo.id);
    if (index >= 0) INITIAL_WALLPAPERS.splice(index, 1);
    INITIAL_WALLPAPERS.unshift(photo);
  }

  const state = {
    pool: [...INITIAL_WALLPAPERS],
    seenIds: new Set(INITIAL_WALLPAPERS.map((w) => w.id)),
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
  const postOnX = document.getElementById("postOnX");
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
    if (e.target.tagName === "SELECT" || e.target.tagName === "INPUT") return;
    if (e.key === "Escape") {
      closeDownloadsSheet();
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

      if (data.version) {
        const sub = document.getElementById("sheetVersion");
        if (sub) sub.textContent = `v${data.version} · Free · No account required`;
      }

      const byId = new Map((data.releases || []).map((r) => [r.id, r]));
      releasesById = byId;
      const primarySpec = PRIMARY_BY_OS[detected] || PRIMARY_BY_OS.macos;
      const primaryRelease = byId.get(primarySpec.id);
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
