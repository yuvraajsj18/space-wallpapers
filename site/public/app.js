(() => {
  const HUBBLE_SAMPLES = [
    {
      id: "heic0604a",
      title: "The magnificent starburst galaxy Messier 82",
      spec: "2006 · 9500 × 7400",
      credit: "Credit: NASA, ESA and the Hubble Heritage Team (STScI/AURA)",
      src: "/previews/heic0604a.jpg",
      url: "https://esahubble.org/images/heic0604a/",
    },
    {
      id: "heic0706a",
      title: "Hubble's panoramic view of barred spiral galaxy NGC 1672",
      spec: "2007 · 5302 × 3805",
      credit: "Credit: NASA, ESA, and The Hubble Heritage Team (STScI/AURA)",
      src: "/previews/heic0706a.jpg",
      url: "https://esahubble.org/images/heic0706a/",
    },
    {
      id: "heic0707a",
      title: "Star birth in the extreme — the Carina Nebula",
      spec: "2007 · 8000 × 3900",
      credit: "Credit: NASA, ESA, N. Smith (UC Berkeley) and The Hubble Heritage Team",
      src: "/previews/heic0707a.jpg",
      url: "https://esahubble.org/images/heic0707a/",
    },
  ];

  // Theme toggle (persists preference, defaults to OS prefers-color-scheme)
  const root = document.documentElement;
  const savedTheme = localStorage.getItem("spacewall-theme");
  if (savedTheme === "light" || savedTheme === "dark") {
    root.dataset.theme = savedTheme;
  }

  const themeToggle = document.getElementById("themeToggle");
  themeToggle?.addEventListener("click", () => {
    const currentlyDark =
      root.dataset.theme === "dark" ||
      (!root.dataset.theme && window.matchMedia("(prefers-color-scheme: dark)").matches);
    const next = currentlyDark ? "light" : "dark";
    root.dataset.theme = next;
    localStorage.setItem("spacewall-theme", next);
  });

  // Interactive Hubble showcase
  let sampleIdx = 0;
  const desktopWallpaper = document.getElementById("desktopWallpaper");
  const cardPreviewImg = document.getElementById("cardPreviewImg");
  const demoTitle = document.getElementById("demoTitle");
  const demoSpec = document.getElementById("demoSpec");
  const demoCredit = document.getElementById("demoCredit");
  const demoDetailsLink = document.getElementById("demoDetailsLink");
  const demoNextBtn = document.getElementById("demoNextBtn");

  function renderSample(idx) {
    const item = HUBBLE_SAMPLES[idx];
    if (!item) return;
    if (desktopWallpaper) {
      desktopWallpaper.src = item.src;
      desktopWallpaper.alt = item.title;
    }
    if (cardPreviewImg) {
      cardPreviewImg.src = item.src;
      cardPreviewImg.alt = item.title;
    }
    if (demoTitle) demoTitle.textContent = item.title;
    if (demoSpec) demoSpec.textContent = item.spec;
    if (demoCredit) demoCredit.textContent = item.credit;
    if (demoDetailsLink) demoDetailsLink.href = item.url;
  }

  demoNextBtn?.addEventListener("click", () => {
    sampleIdx = (sampleIdx + 1) % HUBBLE_SAMPLES.length;
    renderSample(sampleIdx);
  });

  // OS detection
  function detectPlatform() {
    const ua = (navigator.userAgent || "").toLowerCase();
    const platform = (navigator.platform || "").toLowerCase();
    if (platform.includes("mac") || ua.includes("mac os")) return "macos";
    if (platform.includes("win") || ua.includes("windows")) return "windows";
    if (platform.includes("linux") || ua.includes("linux")) return "linux";
    return "macos";
  }

  const detected = detectPlatform();
  const detectedCard = document.querySelector(`.download-card[data-platform="${detected}"]`);
  detectedCard?.classList.add("is-detected");

  const primaryBtn = document.getElementById("primaryDownloadBtn");
  const primaryLabel = document.getElementById("primaryDownloadLabel");
  const primaryMeta = document.getElementById("primaryDownloadMeta");

  const PRIMARY_BY_OS = {
    macos: { id: "macos", label: "Download for macOS" },
    windows: { id: "windows-exe", label: "Download for Windows" },
    linux: { id: "linux-deb", label: "Download for Linux" },
  };

  function formatBytes(bytes) {
    if (typeof bytes !== "number" || !Number.isFinite(bytes) || bytes <= 0) return "";
    if (bytes < 1024 * 1024) return `${Math.round(bytes / 1024)} KB`;
    return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  }

  // Hydrate live sizes & checksums from /api/releases
  async function loadReleases() {
    try {
      const res = await fetch("/api/releases");
      if (!res.ok) return;
      const data = await res.json();
      if (data.version) {
        const pill = document.getElementById("versionPill");
        if (pill) pill.textContent = `v${data.version}`;
      }

      const byId = new Map((data.releases || []).map((r) => [r.id, r]));
      const primarySpec = PRIMARY_BY_OS[detected] || PRIMARY_BY_OS.macos;
      const primaryRelease = byId.get(primarySpec.id);

      if (primaryBtn && primaryLabel) {
        primaryLabel.textContent = primarySpec.label;
        if (primaryRelease?.available) {
          primaryBtn.href = primaryRelease.url;
          if (primaryMeta) {
            primaryMeta.textContent = `${primaryRelease.format} · ${formatBytes(primaryRelease.sizeBytes)}`;
          }
        } else {
          primaryBtn.href = "#downloads";
          if (primaryMeta) primaryMeta.textContent = primarySpec.id === "macos" ? ".dmg" : "";
        }
      }

      for (const rel of data.releases || []) {
        const sizeEl = document.querySelector(`[data-size-for="${rel.id}"]`);
        const linkEl = document.querySelector(`[data-release-id="${rel.id}"]`);
        if (rel.available) {
          if (sizeEl) sizeEl.textContent = formatBytes(rel.sizeBytes);
          linkEl?.classList.remove("is-pending");
        } else {
          if (sizeEl) sizeEl.textContent = "Building…";
          linkEl?.classList.add("is-pending");
        }

        if (rel.sha256) {
          const shaRow = document.querySelector(`[data-sha-row="${rel.id}"]`);
          const shaVal = document.querySelector(`[data-sha-for="${rel.id}"]`);
          const copyBtn = document.querySelector(`[data-copy-sha="${rel.id}"]`);
          if (shaRow && shaVal) {
            shaRow.hidden = false;
            shaVal.textContent = rel.sha256;
          }
          copyBtn?.addEventListener("click", async () => {
            try {
              await navigator.clipboard.writeText(rel.sha256);
              copyBtn.textContent = "Copied";
              setTimeout(() => {
                copyBtn.textContent = "Copy";
              }, 1600);
            } catch {
              // ignore clipboard errors
            }
          });
        }
      }
    } catch {
      // keep static fallback links
    }
  }

  loadReleases();
})();
