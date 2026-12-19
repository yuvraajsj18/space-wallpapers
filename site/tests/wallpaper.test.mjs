import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { Miniflare, convertV4MiniflareOptions } from "miniflare";
import ts from "typescript";

const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");
const home = read("../public/index.html");
const script = ts.transpileModule(read("../src/index.ts"), {
  compilerOptions: { target: ts.ScriptTarget.ES2023, module: ts.ModuleKind.ESNext },
}).outputText;
const origin = "https://spacewall.app";
const preview = "https://cdn.esahubble.org/archives/images/wallpaper5/heic2501a.jpg";
const detail = `
  <h1>Stars &amp; dust</h1>
  <div class="credit"><a href="/">ESA</a> &amp; NASA</div>
  <table><tr><th>Size:</th><td>6000 x 4000</td></tr></table>
  <a href="${preview}">Wallpaper</a>
  <a href="${preview.replace("wallpaper5", "large")}">Original</a>`;

test("shared wallpapers serve the same photo to crawlers and the interactive preview", async (t) => {
  const worker = new Miniflare(convertV4MiniflareOptions({
    workers: [{
      name: "spacewall-test",
      modules: [
        { type: "ESModule", path: "src/index.js", contents: script },
        { type: "ESModule", path: "public/wallpapers.js", contents: read("../public/wallpapers.js") },
      ],
      compatibilityDate: "2026-11-01",
      serviceBindings: {
        ASSETS: () => new Response(home, { headers: { "content-type": "text/html", etag: "home" } }),
      },
      outboundService(request) {
        if (request.url === "https://esahubble.org/images/heic2501a/") return new Response(detail);
        if (request.url.endsWith("/outage/")) return new Response(null, { status: 503 });
        return new Response(null, { status: 404 });
      },
    }],
  }));
  t.after(() => worker.dispose());
  const get = (path, method = "GET") => worker.dispatchFetch(origin + path, { method });
  const featured = await get("/w/heic1501a");
  assert.equal(featured.status, 200);
  const page = await featured.text();
  assert.match(page, /Pillars of Creation/);
  assert.ok(page.includes('name="twitter:image" content="https://spacewall.app/previews/heic1501a.jpg"'));
  const response = await get("/w/heic2501a?utm_source=x");
  assert.equal(response.status, 200);
  assert.equal(response.headers.has("etag"), false);
  const html = await response.text();
  assert.ok(html.includes('property="og:url" content="https://spacewall.app/w/heic2501a"'));
  assert.ok(html.includes('name="twitter:card" content="summary_large_image"'));
  assert.ok(html.includes(`name="twitter:image" content="${preview}"`));
  assert.doesNotMatch(html, /heic0604a|utm_source/);
  const item = JSON.parse(decodeURIComponent(html.match(/data-wallpaper="([^"]+)"/)[1]));
  assert.equal(item.title, "Stars & dust");
  assert.equal(item.credit, "ESA & NASA");
  assert.equal(item.width, 6000);
  assert.equal(item.src, preview);
  assert.equal(item.fullUrl, preview.replace("wallpaper5", "large"));
  assert.equal(await (await get("/w/heic2501a", "HEAD")).text(), "");
  assert.equal((await get("/w/heic2501a", "POST")).status, 405);
  assert.equal((await get("/w/missing")).status, 404);
  assert.equal((await get("/w/bad%2Fpath")).status, 404);
  const fallback = await get("/w/outage");
  assert.equal(fallback.headers.get("cache-control"), "no-store");
  assert.match(await fallback.text(), /screen\/outage\.jpg/);
  assert.equal(await (await get("/")).text(), home);
});


test("catalog, sitemap, R2-backed /w/<id>, and Ceisium-backed /api/search work end-to-end", async (t) => {
  const catalogPayload = {
    version: 1,
    generatedAt: "2026-12-19T12:00:00.000Z",
    count: 2,
    categories: [
      { name: "Nebulae", count: 1 },
      { name: "Galaxies", count: 1 },
    ],
    wallpapers: [
      {
        id: "heic2007a",
        title: "Tapestry of Blazing Starbirth",
        description: "Giant nebula NGC 2014 and NGC 2020 in Dorado.",
        credit: "NASA, ESA, and STScI",
        year: "2020",
        releaseDate: "24 April 2020",
        width: 4000,
        height: 2748,
        objects: ["NGC 2014", "NGC 2020"],
        objectType: "Local Universe : Nebula",
        constellation: "Dorado",
        categories: ["Anniversary", "Nebulae"],
        thumbUrl: "https://cdn.esahubble.org/archives/images/thumb700x/heic2007a.jpg",
        src: "https://cdn.esahubble.org/archives/images/wallpaper5/heic2007a.jpg",
        imageUrl: "https://cdn.esahubble.org/archives/images/publicationjpg/heic2007a.jpg",
        fallbackImageUrl: "https://cdn.esahubble.org/archives/images/wallpaper5/heic2007a.jpg",
        fullUrl: "https://cdn.esahubble.org/archives/images/large/heic2007a.jpg",
        detailsUrl: "https://esahubble.org/images/heic2007a/",
      },
      {
        id: "heic0604a",
        title: "The magnificent starburst galaxy Messier 82",
        description: "Starburst galaxy M82.",
        credit: "NASA, ESA",
        year: "2006",
        width: 9500,
        height: 7400,
        objects: ["M82"],
        constellation: "Ursa Major",
        categories: ["Galaxies"],
        thumbUrl: "https://cdn.esahubble.org/archives/images/thumb700x/heic0604a.jpg",
        src: "https://cdn.esahubble.org/archives/images/wallpaper5/heic0604a.jpg",
        fullUrl: "https://cdn.esahubble.org/archives/images/large/heic0604a.jpg",
        detailsUrl: "https://esahubble.org/images/heic0604a/",
      },
    ],
  };

  let ceisiumRequests = 0;
  const worker = new Miniflare(convertV4MiniflareOptions({
    workers: [{
      name: "spacewall-search-test",
      modules: [
        { type: "ESModule", path: "src/index.js", contents: script },
        { type: "ESModule", path: "public/wallpapers.js", contents: read("../public/wallpapers.js") },
      ],
      compatibilityDate: "2026-11-01",
      r2Buckets: { RELEASES: "spacewall-releases-test" },
      bindings: {
        CEISIUM_PROJECT_ID: "prj_test",
        CEISIUM_SEARCH_KEY: "csm_test_key",
      },
      serviceBindings: {
        ASSETS: () => new Response(home, { headers: { "content-type": "text/html", etag: "home" } }),
      },
      outboundService(request) {
        if (request.url === "https://api.ceisium.com/v1/search") {
          ceisiumRequests++;
          return new Response(
            JSON.stringify({
              results: [
                {
                  url: "https://spacewall.app/w/heic2007a",
                  title: "Tapestry of Blazing Starbirth · Space Wall",
                  snippet: "Giant nebula NGC 2014 and NGC 2020",
                  score: 0.98,
                },
              ],
              latency_ms: 42,
              no_match: false,
            }),
            { headers: { "content-type": "application/json" } }
          );
        }
        return new Response(null, { status: 404 });
      },
    }],
  }));
  t.after(() => worker.dispose());

  const bucket = await worker.getR2Bucket("RELEASES");
  await bucket.put("catalog/v1/catalog.json", JSON.stringify(catalogPayload), {
    httpMetadata: { contentType: "application/json; charset=utf-8" },
  });

  const get = (path) => worker.dispatchFetch(origin + path);

  // 1. /api/catalog.json streams from R2
  const catRes = await get("/api/catalog.json");
  assert.equal(catRes.status, 200);
  const catJson = await catRes.json();
  assert.equal(catJson.count, 2);

  // 2. /sitemap.xml and /robots.txt list curated /w/<id> pages
  const sitemapXml = await (await get("/sitemap.xml")).text();
  assert.ok(sitemapXml.includes("<loc>https://spacewall.app/w/heic2007a</loc>"));
  const robotsTxt = await (await get("/robots.txt")).text();
  assert.ok(robotsTxt.includes("Sitemap: https://spacewall.app/sitemap.xml"));

  // 3. /w/heic2007a renders from R2 catalog (no ESA network call) with SEO summary and deep link
  const detailHtml = await (await get("/w/heic2007a")).text();
  assert.ok(detailHtml.includes("<title>Tapestry of Blazing Starbirth · Space Wall</title>"));
  assert.ok(detailHtml.includes('href="spacewall://w/heic2007a"'));
  assert.ok(detailHtml.includes("Objects: NGC 2014, NGC 2020"));

  // 4. /api/search proxies Ceisium and hydrates thumbnails/dimensions from catalog
  const searchJson = await (await get("/api/search?q=cosmic+reef")).json();
  assert.equal(ceisiumRequests, 1);
  assert.equal(searchJson.provider, "ceisium");
  assert.equal(searchJson.results[0].id, "heic2007a");
  assert.equal(searchJson.results[0].width, 4000);
  assert.equal(searchJson.results[0].snippet, "Giant nebula NGC 2014 and NGC 2020");

  // 5. Direct pasted Space Wall URL resolves immediately without calling Ceisium
  const directJson = await (await get("/api/search?q=https://spacewall.app/w/heic2007a")).json();
  assert.equal(directJson.provider, "direct");
  assert.equal(directJson.results[0].id, "heic2007a");
  assert.equal(ceisiumRequests, 1);
});
