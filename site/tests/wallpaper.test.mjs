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
