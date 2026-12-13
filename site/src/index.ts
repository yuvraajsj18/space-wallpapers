import featured from "../public/wallpapers.js";

interface ReleaseSpec {
  id: string;
  platform: "macos" | "windows" | "linux";
  label: string;
  format: string;
  arch: string;
  objectKey: (version: string) => string;
  filename: (version: string) => string;
  contentType: string;
}

interface ArchiveWallpaper {
  id: string;
  title: string;
  year: string | null;
  width: number;
  height: number;
  src: string;
  fullUrl: string;
  detailsUrl: string;
  credit: string;
}

const RELEASE_SPECS: readonly ReleaseSpec[] = [
  {
    id: "macos",
    platform: "macos",
    label: "macOS",
    format: ".dmg",
    arch: "Apple Silicon (macOS 14+)",
    objectKey: (v) => `v${v}/SpaceWall-${v}-macOS-arm64.dmg`,
    filename: (v) => `SpaceWall-${v}-macOS-arm64.dmg`,
    contentType: "application/x-apple-diskimage",
  },
  {
    id: "windows-exe",
    platform: "windows",
    label: "Windows Installer",
    format: ".exe",
    arch: "Windows 10/11 (x64)",
    objectKey: (v) => `v${v}/SpaceWall-${v}-Windows-x64-setup.exe`,
    filename: (v) => `SpaceWall-${v}-Windows-x64-setup.exe`,
    contentType: "application/vnd.microsoft.portable-executable",
  },
  {
    id: "windows-msi",
    platform: "windows",
    label: "Windows MSI",
    format: ".msi",
    arch: "Windows 10/11 (x64)",
    objectKey: (v) => `v${v}/SpaceWall-${v}-Windows-x64.msi`,
    filename: (v) => `SpaceWall-${v}-Windows-x64.msi`,
    contentType: "application/x-msi",
  },
  {
    id: "linux-deb",
    platform: "linux",
    label: "Debian / Ubuntu",
    format: ".deb",
    arch: "Linux (amd64)",
    objectKey: (v) => `v${v}/SpaceWall-${v}-Linux-amd64.deb`,
    filename: (v) => `SpaceWall-${v}-Linux-amd64.deb`,
    contentType: "application/vnd.debian.binary-package",
  },
  {
    id: "linux-appimage",
    platform: "linux",
    label: "AppImage",
    format: ".AppImage",
    arch: "Linux (x86_64)",
    objectKey: (v) => `v${v}/SpaceWall-${v}-Linux-x86_64.AppImage`,
    filename: (v) => `SpaceWall-${v}-Linux-x86_64.AppImage`,
    contentType: "application/octet-stream",
  },
] as const;

const REDIRECT_HOSTS = new Set(["www.spacewall.app", "space.yuvraj.tech"]);
const POSTHOG_CAPTURE_URL = "https://us.i.posthog.com/i/v0/e/";

const PULSE_EVENTS = new Set([
  "$pageview",
  "$pageleave",
  "downloads_sheet_opened",
  "download_clicked",
  "preview_wallpaper_cycled",
  "x_post_clicked",
  "preview_setting_changed",
]);
const PULSE_SERVER_OWNED = new Set([
  "$geoip_city_name",
  "$geoip_continent_code",
  "$geoip_country_code",
  "$geoip_subdivision_1_code",
  "$geoip_subdivision_1_name",
  "$geoip_time_zone",
  "$geoip_disable",
  "$host",
  "$insert_id",
  "$ip",
  "$process_person_profile",
  "$session_id",
  "distinct_id",
  "event_source",
  "release",
]);
const PULSE_MAX_BODY_BYTES = 16_384;
const PULSE_SESSION_IDLE_SECONDS = 30 * 60;
const PULSE_SESSION_ABSOLUTE_MS = 24 * 60 * 60 * 1_000;
const PULSE_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/iu;
const PULSE_BOT_UA = /(?:bot|crawler|spider|headlesschrome|lighthouse|pagespeed|preview)/iu;

const EXCLUDED_KEYWORDS = [
  "artist's impression",
  "artist’s impression",
  "artist impression",
  "illustration",
  "diagram",
  "infographic",
  "chart",
  "comparison",
  "annotated",
  "labelled",
  "labeled",
  "compass",
  "ground-based",
  "webb",
  "jwst",
  "chandra",
  "spitzer",
  "vlt",
  "alma",
  "astronaut",
  "shuttle",
  "servicing mission",
  "telescope in orbit",
  "logo",
  "poster",
  "calendar",
];

export default {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const url = new URL(request.url);
    const version = env.APP_VERSION || "1.3.0";
    const canonicalOrigin = env.CANONICAL_ORIGIN || "https://spacewall.app";

    // Permanent 301 redirect from space.yuvraj.tech and www.spacewall.app -> https://spacewall.app
    const headerHost = (request.headers.get("host") || "").split(":")[0].toLowerCase();
    const requestHost = REDIRECT_HOSTS.has(url.hostname.toLowerCase())
      ? url.hostname.toLowerCase()
      : headerHost;
    if (REDIRECT_HOSTS.has(requestHost)) {
      const target = `${canonicalOrigin}${url.pathname}${url.search}`;
      console.log(
        JSON.stringify({
          event: "host_redirect",
          from: requestHost,
          to: target,
        })
      );
      return Response.redirect(target, 301);
    }

    // First-party browser analytics collector (no PostHog SDK or token exposed to browser)
    if (url.pathname === "/api/pulse") {
      return handlePulseRequest(request, env, ctx, version);
    }

    if (url.pathname.startsWith("/w/")) {
      if (request.method !== "GET" && request.method !== "HEAD") {
        return new Response(null, { status: 405, headers: { Allow: "GET, HEAD" } });
      }
      const id = /^\/w\/([a-z0-9_-]{1,48})\/?$/i.exec(url.pathname)?.[1];
      if (!id) return new Response("Wallpaper not found", { status: 404 });
      const page = await sharedWallpaperPage(env, canonicalOrigin, id);
      return request.method === "HEAD" ? new Response(null, page) : page;
    }

    // Release metadata API (reads real sizes & checksums from R2)
    if (url.pathname === "/api/releases" && request.method === "GET") {
      return handleReleasesManifest(env, version);
    }

    // Tauri v2 auto-updater endpoint (Windows & Linux)
    if (url.pathname.startsWith("/api/updater/") && request.method === "GET") {
      const parts = url.pathname
        .slice("/api/updater/".length)
        .split("/")
        .filter(Boolean);
      if (parts.length === 3) {
        return handleTauriUpdater(request, env, ctx, parts[0], parts[1], parts[2]);
      }
      return new Response("Invalid updater path", { status: 400 });
    }

    // Sparkle 2 macOS appcast feed
    if (url.pathname === "/appcast.xml" && (request.method === "GET" || request.method === "HEAD")) {
      return handleSparkleAppcast(request, env, ctx);
    }

    // Direct streaming updater artifacts (Sparkle .zip & signed Tauri bundles)
    if (url.pathname.startsWith("/download/updater/")) {
      const relKey = url.pathname.slice("/download/updater/".length).replace(/^\/+/, "");
      return handleUpdaterDownload(request, env, relKey);
    }

    // Lazy background Hubble wallpaper feed (cached at edge)
    if (url.pathname === "/api/wallpapers" && request.method === "GET") {
      const page = Math.max(1, Math.min(20, Number(url.searchParams.get("page") || "1") || 1));
      return handleWallpapersFeed(page);
    }

    // Direct streaming binary download from R2
    if (url.pathname.startsWith("/download/")) {
      const id = url.pathname.slice("/download/".length).replace(/\/+$/, "");
      return handleDownload(request, env, ctx, version, id);
    }

    // Serve static site assets from Workers Assets binding
    const assetResponse = await env.ASSETS.fetch(request);
    const headers = new Headers(assetResponse.headers);
    headers.set("X-Content-Type-Options", "nosniff");
    headers.set("Referrer-Policy", "strict-origin-when-cross-origin");
    return new Response(assetResponse.body, {
      status: assetResponse.status,
      statusText: assetResponse.statusText,
      headers,
    });
  },
} satisfies ExportedHandler<Env>;

// Serve the same wallpaper to visitors and link crawlers, even without JavaScript.
async function sharedWallpaperPage(env: Env, origin: string, id: string): Promise<Response> {
  const local = featured.find((image) => image.id === id);
  const [page, item] = await Promise.all([
    env.ASSETS.fetch(new URL("/", origin)),
    local ? { ...local, src: new URL(local.src, origin).href } : archiveWallpaper(id),
  ]);
  if (!page.ok) return page;
  if (!item) return new Response("Wallpaper not found", { status: 404 });

  const { title, credit, src, fullUrl, detailsUrl, width, height, year } = item;
  const meta = [year, width && height ? `${width} × ${height}` : null].filter(Boolean).join(" · ");
  const cardTitle = `${title} · Space Wall`;
  const cardUrl = `${origin}/w/${id}`;
  const attr = (name: string, value: string) => ({
    element(e: Element) { e.setAttribute(name, value); },
  });
  const text = (value: string) => ({
    element(e: Element) { e.setInnerContent(value); },
  });
  const photo = {
    element(e: Element) { e.setAttribute("src", src).setAttribute("alt", title); },
  };
  const result = new HTMLRewriter()
    .on("title", text(cardTitle))
    .on('meta[property="og:title"]', attr("content", cardTitle))
    .on('meta[property="og:url"]', attr("content", cardUrl))
    .on('meta[property="og:image"]', attr("content", src))
    .on('meta[name="twitter:image"]', attr("content", src))
    .on('meta[name="twitter:image:alt"]', attr("content", title))
    .on('link[rel="preload"][as="image"]', attr("href", src))
    .on("body", attr("data-wallpaper", encodeURIComponent(JSON.stringify(item))))
    .on("#bgLayerA", photo)
    .on("#previewImg", photo)
    .on("#imageTitle", text(title))
    .on("#creditRow", text(`Credit: ${credit}`))
    .on("#metaRow", text(meta))
    .on("#detailsLink", attr("href", detailsUrl))
    .on("#fullImageLink", attr("href", fullUrl))
    .transform(page);
  result.headers.delete("ETag");
  result.headers.set("Cache-Control", width && height ? "public, max-age=3600" : "no-store");
  result.headers.set("X-Content-Type-Options", "nosniff");
  result.headers.set("Referrer-Policy", "strict-origin-when-cross-origin");
  return result;
}

async function archiveWallpaper(id: string): Promise<ArchiveWallpaper | null> {
  const detailsUrl = `https://esahubble.org/images/${id}/`;
  const cdn = (variant: string) => `https://cdn.esahubble.org/archives/images/${variant}/${id}.jpg`;
  const detail = await fetch(detailsUrl, {
    redirect: "manual",
    signal: AbortSignal.timeout(3500),
    cf: { cacheTtl: 86400, cacheEverything: true },
  }).catch(() => null);
  if (detail?.status === 404) return null;

  // A temporary archive outage should not send visitors to a different photo.
  const html = detail?.ok ? await detail.text().catch(() => "") : "";
  const plainText = (s = "") => decodeJsString(s.replace(/<[^>]*>/g, "").replace(/\s+/g, " "));
  const title = plainText(/<h1[^>]*>([\s\S]*?)<\/h1>/i.exec(html)?.[1]) || `Hubble wallpaper · ${id}`;
  const credit = plainText(/<div class="credit">([\s\S]*?)<\/div>/i.exec(html)?.[1]) || "ESA/Hubble & NASA";
  const size = /Size:\s*<\/th>\s*<td>(\d+)\s*x\s*(\d+)/i.exec(html);
  const width = Number(size?.[1] || 0);
  const height = Number(size?.[2] || 0);
  const year = inferYearFromId(id);
  const src = cdn(html.includes(cdn("wallpaper5")) ? "wallpaper5" : "screen");
  const fullUrl = html.includes(cdn("large")) ? cdn("large") : detailsUrl;
  return { id, title, credit, year, width, height, src, fullUrl, detailsUrl };
}

async function handleWallpapersFeed(page: number): Promise<Response> {
  const archiveUrl = `https://esahubble.org/images/archive/wallpapers/page/${page}/`;
  try {
    const res = await fetch(archiveUrl, {
      headers: {
        "User-Agent": "SpaceWallWeb/1.0 (https://spacewall.app)",
        Accept: "text/html",
      },
      cf: { cacheTtl: 21600, cacheEverything: true },
    });

    if (!res.ok) {
      return new Response(JSON.stringify({ page, wallpapers: [] }), {
        headers: {
          "Content-Type": "application/json; charset=utf-8",
          "Cache-Control": "public, max-age=300",
        },
      });
    }

    const html = await res.text();
    const wallpapers = parseArchiveHtml(html);

    return new Response(JSON.stringify({ page, wallpapers }), {
      headers: {
        "Content-Type": "application/json; charset=utf-8",
        "Cache-Control": "public, max-age=3600",
        "X-Content-Type-Options": "nosniff",
      },
    });
  } catch (err) {
    console.error(
      JSON.stringify({
        event: "wallpapers_feed_error",
        page,
        error: err instanceof Error ? err.message : String(err),
      })
    );
    return new Response(JSON.stringify({ page, wallpapers: [] }), {
      headers: {
        "Content-Type": "application/json; charset=utf-8",
        "Cache-Control": "public, max-age=120",
      },
    });
  }
}

function parseArchiveHtml(html: string): ArchiveWallpaper[] {
  const marker = "var images = [";
  const start = html.indexOf(marker);
  if (start === -1) return [];
  const slice = html.slice(start + marker.length);
  const end = slice.indexOf("];");
  if (end === -1) return [];
  const block = slice.slice(0, end);

  const objectRe = /\{[\s\S]*?\}/g;
  const idRe = /id:\s*'([^']+)'/;
  const titleRe = /title:\s*'((?:\\'|[^'])*)'/;
  const widthRe = /width:\s*(\d+)/;
  const heightRe = /height:\s*(\d+)/;

  const items: ArchiveWallpaper[] = [];
  const seen = new Set<string>();

  for (const match of block.matchAll(objectRe)) {
    const obj = match[0];
    const id = idRe.exec(obj)?.[1]?.trim();
    const rawTitle = titleRe.exec(obj)?.[1];
    const width = Number(widthRe.exec(obj)?.[1] || "0");
    const height = Number(heightRe.exec(obj)?.[1] || "0");

    if (!id || !rawTitle || seen.has(id)) continue;
    if (!/^[a-z0-9_-]+$/i.test(id)) continue;
    if (width < 1920 || height < 1080) continue;

    const aspect = width / height;
    if (aspect < 1.15 || aspect > 2.45) continue;

    const title = decodeJsString(rawTitle);
    const lower = title.toLowerCase();
    if (EXCLUDED_KEYWORDS.some((kw) => lower.includes(kw))) continue;

    seen.add(id);
    items.push({
      id,
      title,
      year: inferYearFromId(id),
      width,
      height,
      src: `https://cdn.esahubble.org/archives/images/wallpaper5/${id}.jpg`,
      fullUrl: `https://cdn.esahubble.org/archives/images/large/${id}.jpg`,
      detailsUrl: `https://esahubble.org/images/${id}/`,
      credit: "ESA/Hubble & NASA",
    });
  }

  return items;
}

function decodeJsString(input: string): string {
  return input
    .replace(/\\'/g, "'")
    .replace(/\\"/g, '"')
    .replace(/\\u([0-9a-fA-F]{4})/g, (_, hex) => String.fromCharCode(parseInt(hex, 16)))
    .replace(/&amp;/g, "&")
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .trim();
}

function inferYearFromId(id: string): string | null {
  const m = /^(?:heic|potw|opo|stsci-h-p|hubble)(\d{2})/i.exec(id);
  if (!m) return null;
  const yy = Number(m[1]);
  if (!Number.isFinite(yy)) return null;
  return yy >= 90 ? `19${m[1]}` : `20${m[1]}`;
}

async function readChecksums(env: Env, version: string): Promise<Record<string, string>> {
  try {
    const obj = await env.RELEASES.get(`v${version}/checksums.json`);
    if (!obj) return {};
    const parsed: unknown = await obj.json();
    if (!parsed || typeof parsed !== "object") return {};
    const out: Record<string, string> = {};
    for (const [k, v] of Object.entries(parsed as Record<string, unknown>)) {
      if (typeof v === "string") out[k] = v;
    }
    return out;
  } catch {
    return {};
  }
}

function versionForSpec(spec: ReleaseSpec, env: Env, defaultVersion: string): string {
  if (spec.platform === "macos" && env.MACOS_APP_VERSION) {
    return env.MACOS_APP_VERSION;
  }
  return defaultVersion;
}

async function handleReleasesManifest(env: Env, version: string): Promise<Response> {
  const uniqueVersions = Array.from(
    new Set(RELEASE_SPECS.map((spec) => versionForSpec(spec, env, version)))
  );
  const checksumsByVersion = new Map<string, Record<string, string>>();
  await Promise.all(
    uniqueVersions.map(async (v) => {
      checksumsByVersion.set(v, await readChecksums(env, v));
    })
  );

  const entries = await Promise.all(
    RELEASE_SPECS.map(async (spec) => {
      const releaseVersion = versionForSpec(spec, env, version);
      const checksums = checksumsByVersion.get(releaseVersion) ?? {};
      const key = spec.objectKey(releaseVersion);
      try {
        const head = await env.RELEASES.head(key);
        const tag = head?.httpEtag?.replace(/[^a-zA-Z0-9]/g, "").slice(0, 10);
        return {
          id: spec.id,
          platform: spec.platform,
          version: releaseVersion,
          label: spec.label,
          format: spec.format,
          arch: spec.arch,
          filename: spec.filename(releaseVersion),
          url: tag ? `/download/${spec.id}?v=${tag}` : `/download/${spec.id}`,
          available: head !== null,
          sizeBytes: head?.size ?? null,
          sha256: checksums[spec.id] ?? head?.customMetadata?.sha256 ?? null,
        };
      } catch (err) {
        console.error(
          JSON.stringify({
            event: "r2_head_error",
            key,
            error: err instanceof Error ? err.message : String(err),
          })
        );
        return {
          id: spec.id,
          platform: spec.platform,
          version: releaseVersion,
          label: spec.label,
          format: spec.format,
          arch: spec.arch,
          filename: spec.filename(releaseVersion),
          url: `/download/${spec.id}`,
          available: false,
          sizeBytes: null,
          sha256: null,
        };
      }
    })
  );

  return new Response(
    JSON.stringify({
      app: "Space Wall",
      version: env.MACOS_APP_VERSION || version,
      releases: entries,
    }),
    {
      headers: {
        "Content-Type": "application/json; charset=utf-8",
        "Cache-Control": "public, max-age=60",
        "X-Content-Type-Options": "nosniff",
      },
    }
  );
}

async function handleDownload(
  request: Request,
  env: Env,
  ctx: ExecutionContext,
  version: string,
  id: string
): Promise<Response> {
  if (request.method !== "GET" && request.method !== "HEAD") {
    return new Response("Method Not Allowed", {
      status: 405,
      headers: { Allow: "GET, HEAD" },
    });
  }

  const normalizedId = id === "windows" ? "windows-exe" : id === "linux" ? "linux-deb" : id;
  const spec = RELEASE_SPECS.find((s) => s.id === normalizedId);
  if (!spec) {
    return new Response("Unknown download target", { status: 404 });
  }

  const releaseVersion = versionForSpec(spec, env, version);
  const key = spec.objectKey(releaseVersion);
  const filename = spec.filename(releaseVersion);

  if (request.method === "HEAD") {
    const head = await env.RELEASES.head(key);
    if (!head) {
      return new Response("Release installer not uploaded yet", { status: 404 });
    }
    const headers = buildDownloadHeaders(spec, filename, head);
    return new Response(null, { status: 200, headers });
  }

  const object = await env.RELEASES.get(key);
  if (!object) {
    console.log(JSON.stringify({ event: "download_missing", id: spec.id, key }));
    return new Response(`Installer ${filename} is not published yet.`, {
      status: 404,
      headers: { "Content-Type": "text/plain; charset=utf-8" },
    });
  }

  console.log(
    JSON.stringify({
      event: "download_stream",
      id: spec.id,
      filename,
      sizeBytes: object.size,
    })
  );

  capturePostHog(env, ctx, "installer_downloaded", computeAnonymousDistinctId(request), {
    release_id: spec.id,
    platform: spec.platform,
    format: spec.format,
    version: releaseVersion,
    country: getRequestCountry(request),
  });

  const headers = buildDownloadHeaders(spec, filename, object);
  return new Response(object.body, { status: 200, headers });
}

function buildDownloadHeaders(
  spec: ReleaseSpec,
  filename: string,
  meta: Pick<R2Object, "size" | "httpEtag" | "httpMetadata" | "customMetadata">
): Headers {
  const headers = new Headers();
  headers.set("Content-Type", meta.httpMetadata?.contentType || spec.contentType);
  headers.set("Content-Disposition", `attachment; filename="${filename}"`);
  headers.set("Content-Length", String(meta.size));
  headers.set("ETag", meta.httpEtag);
  headers.set("Cache-Control", "public, max-age=0, must-revalidate");
  headers.set("X-Content-Type-Options", "nosniff");
  if (meta.customMetadata?.sha256) {
    headers.set("X-Checksum-SHA256", meta.customMetadata.sha256);
  }
  return headers;
}

interface TauriPlatformEntry {
  url: string;
  signature: string;
}

interface TauriLatestManifest {
  version: string;
  notes?: string;
  pub_date?: string;
  platforms?: Record<string, TauriPlatformEntry>;
}

function compareSemver(a: string, b: string): number {
  const pa = a.replace(/^v/i, "").split("-")[0].split(".").map((n) => Number(n) || 0);
  const pb = b.replace(/^v/i, "").split("-")[0].split(".").map((n) => Number(n) || 0);
  for (let i = 0; i < 3; i++) {
    const diff = (pa[i] ?? 0) - (pb[i] ?? 0);
    if (diff !== 0) return diff;
  }
  return 0;
}

async function handleTauriUpdater(
  request: Request,
  env: Env,
  ctx: ExecutionContext,
  target: string,
  arch: string,
  currentVersion: string
): Promise<Response> {
  const normalizedTarget = target.toLowerCase();
  const normalizedArch = arch.toLowerCase();
  const trackUpdaterCheck = (updateAvailable: boolean) => {
    capturePostHog(env, ctx, "updater_checked", computeAnonymousDistinctId(request), {
      platform: normalizedTarget,
      arch: normalizedArch,
      current_version: currentVersion,
      update_available: updateAvailable,
      country: getRequestCountry(request),
    });
  };

  try {
    const obj = await env.RELEASES.get("updater/latest.json");
    if (!obj) {
      trackUpdaterCheck(false);
      return new Response(null, { status: 204 });
    }
    const manifest = (await obj.json()) as TauriLatestManifest;
    if (!manifest?.version || !manifest.platforms) {
      trackUpdaterCheck(false);
      return new Response(null, { status: 204 });
    }
    if (compareSemver(manifest.version, currentVersion) <= 0) {
      trackUpdaterCheck(false);
      return new Response(null, { status: 204 });
    }

    const platformKey = `${normalizedTarget}-${normalizedArch}`;
    const entry = manifest.platforms[platformKey];
    if (!entry?.url || !entry?.signature) {
      trackUpdaterCheck(false);
      return new Response(null, { status: 204 });
    }

    trackUpdaterCheck(true);
    return new Response(
      JSON.stringify({
        version: manifest.version,
        notes: manifest.notes || "Bug fixes and improvements.",
        pub_date: manifest.pub_date || new Date().toISOString(),
        url: entry.url,
        signature: entry.signature,
      }),
      {
        status: 200,
        headers: {
          "Content-Type": "application/json; charset=utf-8",
          "Cache-Control": "public, max-age=120",
          "X-Content-Type-Options": "nosniff",
        },
      }
    );
  } catch (err) {
    console.error(
      JSON.stringify({
        event: "tauri_updater_error",
        target,
        arch,
        currentVersion,
        error: err instanceof Error ? err.message : String(err),
      })
    );
    return new Response(null, { status: 204 });
  }
}

async function handleSparkleAppcast(
  request: Request,
  env: Env,
  ctx: ExecutionContext
): Promise<Response> {
  const key = "updater/appcast.xml";
  if (request.method === "HEAD") {
    const head = await env.RELEASES.head(key);
    if (!head) return new Response("Appcast not published yet", { status: 404 });
    return new Response(null, {
      status: 200,
      headers: {
        "Content-Type": "application/xml; charset=utf-8",
        "Content-Length": String(head.size),
        "Cache-Control": "public, max-age=300",
      },
    });
  }

  const obj = await env.RELEASES.get(key);
  if (!obj) {
    return new Response("Appcast not published yet", { status: 404 });
  }

  const ua = request.headers.get("user-agent") || "";
  const versionMatch = /Space\s*Wall\/([^\s/]+)/i.exec(ua);
  const currentVersion = versionMatch?.[1] ?? null;
  const latestVersion = env.MACOS_APP_VERSION || env.APP_VERSION || "1.3.0";
  const updateAvailable = currentVersion ? compareSemver(latestVersion, currentVersion) > 0 : null;

  capturePostHog(env, ctx, "updater_checked", computeAnonymousDistinctId(request), {
    platform: "macos",
    arch: "arm64",
    current_version: currentVersion,
    update_available: updateAvailable,
    country: getRequestCountry(request),
  });

  return new Response(obj.body, {
    status: 200,
    headers: {
      "Content-Type": "application/xml; charset=utf-8",
      "Content-Length": String(obj.size),
      "Cache-Control": "public, max-age=300",
      "X-Content-Type-Options": "nosniff",
    },
  });
}

type CloudflareGeo = {
  city?: string;
  continent?: string;
  country?: string;
  region?: string;
  regionCode?: string;
  timezone?: string;
};

function pulseNoStore(status: number, body: string | null = null): Response {
  return new Response(body, {
    status,
    headers: {
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff",
      ...(body ? { "Content-Type": "text/plain; charset=utf-8" } : {}),
    },
  });
}

function parseCookies(request: Request): Map<string, string> {
  const result = new Map<string, string>();
  for (const part of (request.headers.get("cookie") ?? "").split(";")) {
    const idx = part.indexOf("=");
    if (idx < 1) continue;
    try {
      result.set(part.slice(0, idx).trim(), decodeURIComponent(part.slice(idx + 1).trim()));
    } catch {
      // ignore malformed cookie
    }
  }
  return result;
}

function isSameOriginPulse(request: Request): boolean {
  const url = new URL(request.url);
  const site = request.headers.get("sec-fetch-site");
  const origin = request.headers.get("origin");
  if (site === "cross-site") return false;
  if (origin) return origin === url.origin && (!site || site === "same-origin");
  return site === "same-origin" || url.hostname === "localhost" || url.hostname === "127.0.0.1";
}

function makePulseCookie(name: string, value: string, maxAge: number, secure: boolean): string {
  return `${name}=${encodeURIComponent(value)}; Path=/; Max-Age=${maxAge}; HttpOnly; SameSite=Lax${secure ? "; Secure" : ""}`;
}

function validAnonCookie(value: string | undefined): value is string {
  return Boolean(value && value.startsWith("anon_") && PULSE_UUID.test(value.slice(5)));
}

function validSessionCookie(value: string | undefined): value is string {
  return Boolean(value && PULSE_UUID.test(value));
}

function validSessionStarted(value: string | undefined, nowMs: number): boolean {
  if (!value || !/^\d{1,16}$/u.test(value)) return false;
  const startedAt = Number(value);
  return Number.isSafeInteger(startedAt) && startedAt <= nowMs && nowMs - startedAt < PULSE_SESSION_ABSOLUTE_MS;
}

function parsePulseUserAgent(request: Request): Record<string, string> {
  const ua = request.headers.get("user-agent") ?? "";
  const props: Record<string, string> = {};
  const browsers: Array<[string, RegExp]> = [
    ["Edge", /Edg(?:A|iOS)?\/([0-9.]+)/u],
    ["Chrome", /(?:Chrome|CriOS)\/([0-9.]+)/u],
    ["Firefox", /(?:Firefox|FxiOS)\/([0-9.]+)/u],
    ["Safari", /Version\/([0-9.]+).*Safari\//u],
  ];
  for (const [name, re] of browsers) {
    const m = ua.match(re);
    if (m) {
      props.$browser = name;
      props.$browser_version = m[1].slice(0, 24);
      break;
    }
  }
  const oses: Array<[string, RegExp]> = [
    ["iOS", /(?:iPhone )?OS ([0-9_]+)/u],
    ["Android", /Android ([0-9.]+)/u],
    ["macOS", /Mac OS X ([0-9_]+)/u],
    ["Windows", /Windows NT ([0-9.]+)/u],
  ];
  for (const [name, re] of oses) {
    const m = ua.match(re);
    if (m) {
      props.$os = name;
      props.$os_version = m[1].replaceAll("_", ".").slice(0, 24);
      break;
    }
  }
  if (!props.$os && /Linux/u.test(ua)) props.$os = "Linux";
  props.$device_type = /iPad|Tablet|Android(?!.*Mobile)/u.test(ua)
    ? "Tablet"
    : /Mobi|iPhone|Android/u.test(ua)
      ? "Mobile"
      : "Desktop";
  return props;
}

function extractCloudflareGeo(request: Request): Record<string, string> {
  const cf = (request as Request & { cf?: CloudflareGeo }).cf;
  if (!cf) return {};
  const props: Record<string, string> = {};
  if (typeof cf.country === "string" && /^[A-Z]{2}$/u.test(cf.country)) props.$geoip_country_code = cf.country;
  if (typeof cf.continent === "string" && /^[A-Z]{2}$/u.test(cf.continent)) props.$geoip_continent_code = cf.continent;
  if (typeof cf.regionCode === "string" && cf.regionCode.length <= 16) props.$geoip_subdivision_1_code = cf.regionCode;
  if (typeof cf.region === "string" && cf.region.length <= 100) props.$geoip_subdivision_1_name = cf.region;
  if (typeof cf.city === "string" && cf.city.length <= 100) props.$geoip_city_name = cf.city;
  if (typeof cf.timezone === "string" && cf.timezone.length <= 100) props.$geoip_time_zone = cf.timezone;
  return props;
}

function sanitizePulseProperties(raw: unknown): Record<string, string | number | boolean> {
  const clean: Record<string, string | number | boolean> = {};
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return clean;
  for (const [key, value] of Object.entries(raw as Record<string, unknown>)) {
    if (PULSE_SERVER_OWNED.has(key) || key.length > 64) continue;
    if (typeof value === "string") {
      const trimmed = value.trim();
      if (trimmed.length > 0 && trimmed.length <= 500) clean[key] = trimmed;
    } else if (typeof value === "number" && Number.isFinite(value)) {
      clean[key] = value;
    } else if (typeof value === "boolean") {
      clean[key] = value;
    }
  }
  return clean;
}

async function handlePulseRequest(
  request: Request,
  env: Env,
  ctx: ExecutionContext,
  version: string
): Promise<Response> {
  if (request.method !== "POST") return pulseNoStore(405, "Method Not Allowed");
  if (!isSameOriginPulse(request)) return pulseNoStore(403, "Forbidden");
  if (!request.headers.get("content-type")?.toLowerCase().startsWith("application/json")) {
    return pulseNoStore(415, "Unsupported Media Type");
  }
  if (PULSE_BOT_UA.test(request.headers.get("user-agent") ?? "")) return pulseNoStore(204);

  const rawText = await request.text();
  if (rawText.length > PULSE_MAX_BODY_BYTES) return pulseNoStore(413, "Payload Too Large");

  let parsed: { event?: unknown; properties?: unknown; sent_at?: unknown };
  try {
    parsed = JSON.parse(rawText);
  } catch {
    return pulseNoStore(400, "Invalid JSON");
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    return pulseNoStore(400, "Invalid Payload");
  }
  if (typeof parsed.event !== "string" || !PULSE_EVENTS.has(parsed.event)) {
    return pulseNoStore(400, "Unsupported Event");
  }

  const reqUrl = new URL(request.url);
  const secure = reqUrl.protocol === "https:";
  const prefix = secure ? "__Host-" : "";
  const anonCookieName = `${prefix}sw_anon_id`;
  const sessionCookieName = `${prefix}sw_session_id`;
  const sessionStartedName = `${prefix}sw_session_started`;

  const reqCookies = parseCookies(request);
  const nowMs = Date.now();
  const setCookies: string[] = [];

  const existingAnon = reqCookies.get(anonCookieName);
  const distinctId = validAnonCookie(existingAnon) ? existingAnon : `anon_${crypto.randomUUID()}`;
  if (distinctId !== existingAnon) {
    setCookies.push(makePulseCookie(anonCookieName, distinctId, 365 * 24 * 60 * 60, secure));
  }

  let sessionId = reqCookies.get(sessionCookieName);
  if (!validSessionCookie(sessionId) || !validSessionStarted(reqCookies.get(sessionStartedName), nowMs)) {
    sessionId = crypto.randomUUID();
    setCookies.push(
      makePulseCookie(sessionStartedName, String(nowMs), PULSE_SESSION_ABSOLUTE_MS / 1_000, secure)
    );
  }
  setCookies.push(makePulseCookie(sessionCookieName, sessionId, PULSE_SESSION_IDLE_SECONDS, secure));

  const clientProps = sanitizePulseProperties(parsed.properties);
  const rawPathname = typeof clientProps.$pathname === "string" ? clientProps.$pathname : "/";
  const pathname = rawPathname.startsWith("/") ? rawPathname : "/";

  const properties: Record<string, unknown> = {
    ...clientProps,
    $current_url: `${reqUrl.origin}${pathname}`,
    $pathname: pathname,
    $host: reqUrl.host,
    $geoip_disable: true,
    $insert_id: crypto.randomUUID(),
    $process_person_profile: false,
    $session_id: sessionId,
    event_source: "browser_observer",
    release: version,
    ...parsePulseUserAgent(request),
    ...extractCloudflareGeo(request),
  };

  let timestamp: string | undefined;
  if (typeof parsed.sent_at === "string") {
    const ms = Date.parse(parsed.sent_at);
    if (Number.isFinite(ms) && ms >= nowMs - 24 * 60 * 60 * 1_000 && ms <= nowMs + 5 * 60 * 1_000) {
      timestamp = new Date(ms).toISOString();
    }
  }

  capturePostHog(env, ctx, parsed.event, distinctId, properties, timestamp);

  const response = pulseNoStore(202);
  for (const c of setCookies) response.headers.append("Set-Cookie", c);
  return response;
}

function getRequestCountry(request: Request): string | null {
  const cf = (request as Request & { cf?: { country?: unknown } }).cf;
  return typeof cf?.country === "string" ? cf.country : null;
}

async function computeAnonymousDistinctId(request: Request): Promise<string> {
  const day = new Date().toISOString().slice(0, 10);
  const ip = request.headers.get("cf-connecting-ip") || "unknown";
  const ua = request.headers.get("user-agent") || "unknown";
  const data = new TextEncoder().encode(`${day}|${ip}|${ua}`);
  const digest = await crypto.subtle.digest("SHA-256", data);
  const hex = Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
  return `anon_${hex.slice(0, 24)}`;
}

function capturePostHog(
  env: Env,
  ctx: ExecutionContext,
  event: string,
  distinctId: string | Promise<string>,
  properties: Record<string, unknown>,
  timestamp?: string
): void {
  const token = env.POSTHOG_PROJECT_TOKEN;
  if (!token) return;
  ctx.waitUntil(
    (async () => {
      try {
        const resolvedId = await distinctId;
        await fetch(POSTHOG_CAPTURE_URL, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            api_key: token,
            event,
            distinct_id: resolvedId,
            ...(timestamp ? { timestamp } : {}),
            properties: {
              ...properties,
              $process_person_profile: false,
            },
          }),
        });
      } catch {
        // never impact user request
      }
    })()
  );
}

async function handleUpdaterDownload(
  request: Request,
  env: Env,
  relKey: string
): Promise<Response> {
  if (request.method !== "GET" && request.method !== "HEAD") {
    return new Response("Method Not Allowed", { status: 405 });
  }
  if (!relKey || relKey.includes("..") || !/^[a-zA-Z0-9._/-]+$/.test(relKey)) {
    return new Response("Invalid updater artifact path", { status: 400 });
  }

  const key = `updater/${relKey}`;
  const filename = relKey.split("/").pop() || "update";

  if (request.method === "HEAD") {
    const head = await env.RELEASES.head(key);
    if (!head) return new Response("Not found", { status: 404 });
    return new Response(null, {
      status: 200,
      headers: {
        "Content-Type": head.httpMetadata?.contentType || "application/octet-stream",
        "Content-Disposition": `attachment; filename="${filename}"`,
        "Content-Length": String(head.size),
        ETag: head.httpEtag,
        "Cache-Control": "public, max-age=0, must-revalidate",
      },
    });
  }

  const obj = await env.RELEASES.get(key);
  if (!obj) return new Response("Not found", { status: 404 });

  return new Response(obj.body, {
    status: 200,
    headers: {
      "Content-Type": obj.httpMetadata?.contentType || "application/octet-stream",
      "Content-Disposition": `attachment; filename="${filename}"`,
      "Content-Length": String(obj.size),
      ETag: obj.httpEtag,
      "Cache-Control": "public, max-age=0, must-revalidate",
      "X-Content-Type-Options": "nosniff",
    },
  });
}
