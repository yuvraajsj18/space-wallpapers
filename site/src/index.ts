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

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    const version = env.APP_VERSION || "1.0.0";
    const canonicalOrigin = env.CANONICAL_ORIGIN || "https://spacewall.app";

    // Permanent 301 redirect from space.yuvraj.tech and www.spacewall.app -> https://spacewall.app
    if (REDIRECT_HOSTS.has(url.hostname.toLowerCase())) {
      const target = `${canonicalOrigin}${url.pathname}${url.search}`;
      console.log(
        JSON.stringify({
          event: "host_redirect",
          from: url.hostname,
          to: target,
        })
      );
      return Response.redirect(target, 301);
    }

    // Release metadata API (reads real sizes & checksums from R2)
    if (url.pathname === "/api/releases" && request.method === "GET") {
      return handleReleasesManifest(env, version);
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
        return {
          id: spec.id,
          platform: spec.platform,
          label: spec.label,
          format: spec.format,
          arch: spec.arch,
          filename: spec.filename(version),
          url: `/download/${spec.id}`,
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
  headers.set("Cache-Control", "public, max-age=3600");
  headers.set("X-Content-Type-Options", "nosniff");
  if (meta.customMetadata?.sha256) {
    headers.set("X-Checksum-SHA256", meta.customMetadata.sha256);
  }
  return headers;
}
