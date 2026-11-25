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
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    const version = env.APP_VERSION || "1.0.0";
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
        return handleTauriUpdater(env, parts[0], parts[1], parts[2]);
      }
      return new Response("Invalid updater path", { status: 400 });
    }

    // Sparkle 2 macOS appcast feed
    if (url.pathname === "/appcast.xml" && (request.method === "GET" || request.method === "HEAD")) {
      return handleSparkleAppcast(request, env);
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
      return handleDownload(request, env, version, id);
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

async function handleReleasesManifest(env: Env, version: string): Promise<Response> {
  const checksums = await readChecksums(env, version);
  const entries = await Promise.all(
    RELEASE_SPECS.map(async (spec) => {
      const key = spec.objectKey(version);
      try {
        const head = await env.RELEASES.head(key);
        const tag = head?.httpEtag?.replace(/[^a-zA-Z0-9]/g, "").slice(0, 10);
        return {
          id: spec.id,
          platform: spec.platform,
          label: spec.label,
          format: spec.format,
          arch: spec.arch,
          filename: spec.filename(version),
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
          label: spec.label,
          format: spec.format,
          arch: spec.arch,
          filename: spec.filename(version),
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
      version,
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

  const key = spec.objectKey(version);
  const filename = spec.filename(version);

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
  env: Env,
  target: string,
  arch: string,
  currentVersion: string
): Promise<Response> {
  try {
    const obj = await env.RELEASES.get("updater/latest.json");
    if (!obj) {
      return new Response(null, { status: 204 });
    }
    const manifest = (await obj.json()) as TauriLatestManifest;
    if (!manifest?.version || !manifest.platforms) {
      return new Response(null, { status: 204 });
    }
    if (compareSemver(manifest.version, currentVersion) <= 0) {
      return new Response(null, { status: 204 });
    }

    const platformKey = `${target.toLowerCase()}-${arch.toLowerCase()}`;
    const entry = manifest.platforms[platformKey];
    if (!entry?.url || !entry?.signature) {
      return new Response(null, { status: 204 });
    }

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

async function handleSparkleAppcast(request: Request, env: Env): Promise<Response> {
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
