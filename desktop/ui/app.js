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
}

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
    invoke("open_external_link", { url: latestState.currentImage.detailsUrl });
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
