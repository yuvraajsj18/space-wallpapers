#!/usr/bin/env node
import { mkdirSync, readFileSync, writeFileSync, existsSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = dirname(fileURLToPath(import.meta.url));
const ROOT_DIR = resolve(__dirname, "..");

const USER_AGENT = "SpaceWallCatalogBuilder/1.0 (https://spacewall.app)";
const MINIMUM_ORIGINAL_WIDTH = 2000;
const MINIMUM_ORIGINAL_HEIGHT = 1200;
const MINIMUM_ASPECT_RATIO = 1.15;
const MAXIMUM_ASPECT_RATIO = 2.6;
const MEGA_MOSAIC_WIDTH_THRESHOLD = 10_000;
const PUBLICATION_JPEG_MAX_EDGE = 4000;
const MAX_DESCRIPTION_CHARS = 650;

const EXCLUDED_TITLE_KEYWORDS = [
  "artist",
  "illustration",
  "impression",
  "diagram",
  "infographic",
  "comparison",
  "collage",
  "annotated",
  "labeled",
  "labelled",
  "compass",
  "poster",
  "calendar",
  "logo",
  "astronaut",
  "shuttle",
  "servicing mission",
  "telescope in orbit",
  "webb",
  "jwst",
  "eso 2.2-m",
  "spitzer",
  "chandra",
  "herschel",
  "ground-based",
];

const EXCLUDED_CREDIT_SOURCES = [
  "cfht",
  "canada-france-hawaii",
  "noao",
  "kpno",
  "kitt peak",
  "ctio",
  "cerro tololo",
  "subaru",
  "keck",
  "vlt",
  "very large telescope",
  "alma",
  "eso 2.2-m",
  "mpg/eso",
  "chandra",
  "spitzer",
  "herschel",
  "webb",
  "jwst",
  "digitized sky survey",
  "dss",
  "sdss",
  "sloan digital sky survey",
  "galex",
  "sofia",
  "gemini observatory",
  "ground-based",
];

function parseArgs(argv) {
  const args = {
    out: resolve(ROOT_DIR, "dist/catalog.json"),
    existing: null,
    maxPages: null,
    concurrency: 3,
    delayMs: 180,
  };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--out" && argv[i + 1]) {
      args.out = resolve(argv[++i]);
    } else if (arg === "--existing" && argv[i + 1]) {
      args.existing = argv[++i];
    } else if (arg === "--max-pages" && argv[i + 1]) {
      args.maxPages = Math.max(1, Number(argv[++i]) || 1);
    } else if (arg === "--concurrency" && argv[i + 1]) {
      args.concurrency = Math.max(1, Math.min(12, Number(argv[++i]) || 3));
    } else if (arg === "--delay-ms" && argv[i + 1]) {
      args.delayMs = Math.max(0, Number(argv[++i]) || 0);
    }
  }
  return args;
}

function escapeRegExp(str) {
  return str.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function decodeHtmlEntities(input) {
  return input
    .replace(/\\'/g, "'")
    .replace(/\\"/g, '"')
    .replace(/\\u([0-9a-fA-F]{4})/g, (_, hex) => String.fromCharCode(parseInt(hex, 16)))
    .replace(/&nbsp;/gi, " ")
    .replace(/&#39;|&#x27;|&apos;/gi, "'")
    .replace(/&quot;/gi, '"')
    .replace(/&amp;/gi, "&")
    .replace(/&lt;/gi, "<")
    .replace(/&gt;/gi, ">")
    .replace(/&ndash;/gi, "–")
    .replace(/&mdash;/gi, "—")
    .replace(/&lsquo;/gi, "‘")
    .replace(/&rsquo;/gi, "’")
    .replace(/&ldquo;/gi, "“")
    .replace(/&rdquo;/gi, "”")
    .replace(/&#(\d+);/g, (_, num) => {
      const code = Number(num);
      return Number.isFinite(code) && code > 0 ? String.fromCodePoint(code) : "";
    })
    .replace(/&#x([0-9a-fA-F]+);/g, (_, hex) => {
      const code = parseInt(hex, 16);
      return Number.isFinite(code) && code > 0 ? String.fromCodePoint(code) : "";
    });
}

function stripHtml(raw) {
  return decodeHtmlEntities(
    raw
      .replace(/<\/?(?:p|br|div|li|tr|td|th)[^>]*>/gi, " ")
      .replace(/<[^>]+>/g, "")
  )
    .replace(/\s+/g, " ")
    .trim();
}

function isSafeArchiveId(id) {
  return /^[a-z0-9_-]{1,48}$/i.test(id);
}

function isPureHubbleTitle(title) {
  const lower = title.toLowerCase();
  return !EXCLUDED_TITLE_KEYWORDS.some((kw) => lower.includes(kw));
}

function hasExcludedCredit(credit) {
  for (const source of EXCLUDED_CREDIT_SOURCES) {
    const re = new RegExp(`\\b${escapeRegExp(source)}\\b`, "i");
    if (re.test(credit)) return source;
  }
  return null;
}

function inferYear(releaseDate, potw, id) {
  for (const text of [releaseDate, potw]) {
    if (!text) continue;
    const match = /\b(19|20)\d{2}\b/.exec(text);
    if (match) return match[0];
  }
  const idMatch = /^(?:heic|potw|potm|opo|ann|stsci-h-p|hubble)(\d{2})/i.exec(id);
  if (idMatch) {
    const yy = Number(idMatch[1]);
    return yy >= 90 ? `19${idMatch[1]}` : `20${idMatch[1]}`;
  }
  return null;
}

let globalCooldownUntil = 0;

async function waitForCooldown(extraDelayMs = 0) {
  const now = Date.now();
  const wait = Math.max(0, globalCooldownUntil - now) + extraDelayMs;
  if (wait > 0) {
    await new Promise((r) => setTimeout(r, wait));
  }
}

async function fetchText(url, retries = 6, delayMs = 0) {
  let lastErr;
  for (let attempt = 1; attempt <= retries; attempt++) {
    await waitForCooldown(attempt === 1 ? delayMs : 0);
    try {
      const res = await fetch(url, {
        headers: {
          "User-Agent": USER_AGENT,
          Accept: "text/html,application/xhtml+xml,application/json",
        },
        signal: AbortSignal.timeout(20_000),
      });
      if (res.status === 404) return null;
      if (res.ok) return await res.text();
      if (res.status === 429 || res.status >= 500) {
        const retryAfter = Number(res.headers.get("retry-after"));
        const backoffMs = Number.isFinite(retryAfter) && retryAfter > 0
          ? retryAfter * 1000
          : Math.min(30_000, 1500 * Math.pow(2, attempt - 1));
        globalCooldownUntil = Math.max(globalCooldownUntil, Date.now() + backoffMs);
        lastErr = new Error(`HTTP ${res.status} for ${url}`);
        await new Promise((r) => setTimeout(r, backoffMs));
        continue;
      }
      throw new Error(`HTTP ${res.status} for ${url}`);
    } catch (err) {
      lastErr = err;
      if (attempt < retries) {
        await new Promise((r) => setTimeout(r, attempt * 1000));
      }
    }
  }
  throw lastErr;
}

function detectMaxPage(html) {
  let maxPage = 1;
  for (const match of html.matchAll(/\/images\/archive\/wallpapers\/page\/(\d+)\//g)) {
    const n = Number(match[1]);
    if (Number.isFinite(n) && n > maxPage) maxPage = n;
  }
  return maxPage;
}

function parseArchivePage(html) {
  const match = /var\s+images\s*=\s*(\[[\s\S]*?\]);/.exec(html);
  if (!match) return [];
  const body = match[1];
  const results = [];
  const seen = new Set();

  for (const objMatch of body.matchAll(/\{[^{}]*\}/g)) {
    const block = objMatch[0];
    const id = /\bid\s*:\s*'((?:\\.|[^'\\])*)'/.exec(block)?.[1]?.trim();
    const rawTitle = /\btitle\s*:\s*'((?:\\.|[^'\\])*)'/.exec(block)?.[1];
    const width = Number(/\bwidth\s*:\s*(\d+)/.exec(block)?.[1] || "0");
    const height = Number(/\bheight\s*:\s*(\d+)/.exec(block)?.[1] || "0");
    const potw = /\bpotw\s*:\s*'((?:\\.|[^'\\])*)'/.exec(block)?.[1] || "";

    if (!id || !rawTitle || seen.has(id) || !isSafeArchiveId(id)) continue;
    const title = decodeHtmlEntities(rawTitle).replace(/\s+/g, " ").trim();
    if (!title || !isPureHubbleTitle(title)) continue;
    if (width < MINIMUM_ORIGINAL_WIDTH || height < MINIMUM_ORIGINAL_HEIGHT) continue;
    const aspect = width / height;
    if (aspect < MINIMUM_ASPECT_RATIO || aspect > MAXIMUM_ASPECT_RATIO) continue;

    seen.add(id);
    results.push({ id, title, origWidth: width, origHeight: height, potw });
  }
  return results;
}

function extractSectionHtml(html, heading) {
  const re = new RegExp(`<h3>\\s*${escapeRegExp(heading)}\\s*<\\/h3>([\\s\\S]*?)(?:<hr|<h3>|<\\/div>\\s*<\\/div>)`, "i");
  return re.exec(html)?.[1] || "";
}

function extractTableCell(sectionHtml, label) {
  const re = new RegExp(
    `<(?:th|td)[^>]*class="title"[^>]*>\\s*${escapeRegExp(label)}\\s*<\\/(?:th|td)>\\s*<td[^>]*>([\\s\\S]*?)<\\/td>`,
    "i"
  );
  return re.exec(sectionHtml)?.[1] ?? null;
}

function extractListItems(cellHtml) {
  if (!cellHtml) return [];
  const anchors = [...cellHtml.matchAll(/<a[^>]*>([\s\S]*?)<\/a>/gi)]
    .map((m) => stripHtml(m[1]))
    .filter(Boolean);
  if (anchors.length > 0) {
    return Array.from(new Set(anchors));
  }
  return Array.from(
    new Set(
      cellHtml
        .split(/<br\s*\/?>|,/i)
        .map((part) => stripHtml(part))
        .filter(Boolean)
    )
  );
}

function extractDescription(html) {
  // ESA/Hubble detail pages place the image caption between the hero image and <strong>Credit:</strong>
  const creditIdx = html.search(/<strong>\s*Credit:\s*<\/strong>/i);
  const archiveIdx = html.indexOf('class="archive-image');
  if (archiveIdx === -1 || creditIdx === -1 || creditIdx <= archiveIdx) return "";
  const slice = html.slice(archiveIdx, creditIdx);
  const paragraphs = [...slice.matchAll(/<p[^>]*>([\s\S]*?)<\/p>/gi)]
    .map((m) => stripHtml(m[1]))
    .filter((p) => p.length > 20);
  if (paragraphs.length === 0) return "";
  let combined = paragraphs.join(" ").replace(/\s+/g, " ").trim();
  if (combined.length > MAX_DESCRIPTION_CHARS) {
    const cut = combined.slice(0, MAX_DESCRIPTION_CHARS);
    const sentenceEnd = Math.max(cut.lastIndexOf(". "), cut.lastIndexOf("! "), cut.lastIndexOf("? "));
    combined = sentenceEnd > 200 ? cut.slice(0, sentenceEnd + 1) : `${cut.replace(/\s+\S*$/, "")}…`;
  }
  return combined;
}

function extractAvailableVariants(html, id) {
  const re = new RegExp(
    `https://cdn\\.esahubble\\.org/archives/images/([a-z0-9_]+)/${escapeRegExp(id)}\\.jpg`,
    "gi"
  );
  const variants = new Set();
  for (const m of html.matchAll(re)) {
    variants.add(m[1].toLowerCase());
  }
  return variants;
}

function parseDetailPage(html, candidate, allowFeaturedShape = false) {
  const aboutImage = extractSectionHtml(html, "About the Image") || html;
  const aboutObject = extractSectionHtml(html, "About the Object");

  const imageTypeCell = extractTableCell(aboutImage, "Type:");
  const imageType = imageTypeCell ? stripHtml(imageTypeCell) : "";
  if (imageType.toLowerCase() !== "observation") {
    return null;
  }

  const creditMatch = /<div[^>]*class="credit"[^>]*>([\s\S]*?)<\/div>/i.exec(html);
  const credit = creditMatch ? stripHtml(creditMatch[1]) : "ESA/Hubble & NASA";
  if (hasExcludedCredit(credit)) {
    return null;
  }

  const h1 = /<h1[^>]*>([\s\S]*?)<\/h1>/i.exec(html)?.[1];
  const title = (h1 ? stripHtml(h1) : candidate.title || "").trim();
  if (!title || (!allowFeaturedShape && !isPureHubbleTitle(title))) {
    return null;
  }

  const sizeCell = extractTableCell(aboutImage, "Size:");
  const sizeMatch = sizeCell ? /(\d+)\s*x\s*(\d+)/i.exec(stripHtml(sizeCell)) : null;
  const origWidth = Number(sizeMatch?.[1] || candidate.origWidth || 0);
  const origHeight = Number(sizeMatch?.[2] || candidate.origHeight || 0);

  if (!allowFeaturedShape) {
    if (origWidth < MINIMUM_ORIGINAL_WIDTH || origHeight < MINIMUM_ORIGINAL_HEIGHT) return null;
    const aspect = origWidth / origHeight;
    if (aspect < MINIMUM_ASPECT_RATIO || aspect > MAXIMUM_ASPECT_RATIO) return null;
  }

  const isMegaMosaic = origWidth > MEGA_MOSAIC_WIDTH_THRESHOLD;
  let width = origWidth;
  let height = origHeight;
  if (isMegaMosaic && origWidth > 0 && origHeight > 0) {
    const scale = PUBLICATION_JPEG_MAX_EDGE / Math.max(origWidth, origHeight);
    width = Math.round(origWidth * scale);
    height = Math.round(origHeight * scale);
  }

  const variants = extractAvailableVariants(html, candidate.id);
  const cdn = (variant) => `https://cdn.esahubble.org/archives/images/${variant}/${candidate.id}.jpg`;

  let imageUrl;
  if (!isMegaMosaic && variants.has("large")) {
    imageUrl = cdn("large");
  } else if (variants.has("publicationjpg")) {
    imageUrl = cdn("publicationjpg");
  } else if (variants.has("wallpaper_uhd")) {
    imageUrl = cdn("wallpaper_uhd");
  } else if (variants.has("large")) {
    imageUrl = cdn("large");
  } else if (variants.has("wallpaper5")) {
    imageUrl = cdn("wallpaper5");
  } else {
    imageUrl = cdn("screen");
  }

  const fallbackVariant = ["wallpaper_uhd", "wallpaper_qhd", "wallpaper5", "wallpaper4", "screen"].find(
    (v) => variants.has(v) && !imageUrl.includes(`/${v}/`)
  );
  const fallbackImageUrl = fallbackVariant ? cdn(fallbackVariant) : cdn("wallpaper5");
  const thumbUrl = variants.has("thumb300y")
    ? cdn("thumb300y")
    : variants.has("thumb700x")
      ? cdn("thumb700x")
      : cdn("screen");
  const src = variants.has("wallpaper5") ? cdn("wallpaper5") : cdn("screen");
  const fullUrl = variants.has("large") ? cdn("large") : `https://esahubble.org/images/${candidate.id}/`;

  const releaseCell = extractTableCell(aboutImage, "Release date:");
  const releaseRaw = releaseCell ? stripHtml(releaseCell) : "";
  const releaseDate = releaseRaw ? releaseRaw.split(",")[0].trim() : null;
  const year = inferYear(releaseDate, candidate.potw, candidate.id);

  const objects = extractListItems(extractTableCell(aboutObject, "Name:"));
  const objectTypeCell = extractTableCell(aboutObject, "Type:");
  const objectType = objectTypeCell ? stripHtml(objectTypeCell) : null;
  const constellationCell = extractTableCell(aboutObject, "Constellation:");
  const constellation = constellationCell ? stripHtml(constellationCell) : null;
  const categories = extractListItems(extractTableCell(aboutObject, "Category:"));
  const description = extractDescription(html);

  return {
    id: candidate.id,
    title,
    description,
    credit,
    year,
    releaseDate,
    width,
    height,
    origWidth,
    origHeight,
    objects,
    objectType: objectType || null,
    constellation: constellation || null,
    categories,
    thumbUrl,
    src,
    imageUrl,
    fallbackImageUrl,
    fullUrl,
    detailsUrl: `https://esahubble.org/images/${candidate.id}/`,
  };
}

async function loadExistingCatalog(source) {
  if (!source) return new Map();
  try {
    let raw;
    if (/^https?:\/\//i.test(source)) {
      raw = await fetchText(source, 2);
    } else if (existsSync(source)) {
      raw = readFileSync(source, "utf8");
    }
    if (!raw) return new Map();
    const parsed = JSON.parse(raw);
    const items = Array.isArray(parsed?.wallpapers) ? parsed.wallpapers : [];
    const map = new Map();
    for (const item of items) {
      if (item?.id && typeof item.description === "string") {
        map.set(item.id, item);
      }
    }
    return map;
  } catch (err) {
    console.warn(`Warning: failed to load existing catalog from ${source}: ${err.message}`);
    return new Map();
  }
}

async function loadFeaturedIds() {
  try {
    const mod = await import(resolve(ROOT_DIR, "site/public/wallpapers.js"));
    return Array.isArray(mod.default) ? mod.default : [];
  } catch {
    return [];
  }
}

async function runPool(items, concurrency, worker) {
  const results = new Array(items.length);
  let cursor = 0;
  async function next() {
    while (cursor < items.length) {
      const idx = cursor++;
      results[idx] = await worker(items[idx], idx);
    }
  }
  await Promise.all(Array.from({ length: Math.min(concurrency, items.length) }, () => next()));
  return results;
}

function buildCatalogPayload(wallpapers) {
  const categoryCounts = new Map();
  for (const w of wallpapers) {
    for (const cat of w.categories || []) {
      categoryCounts.set(cat, (categoryCounts.get(cat) || 0) + 1);
    }
  }
  const categories = [...categoryCounts.entries()]
    .sort((a, b) => b[1] - a[1])
    .map(([name, count]) => ({ name, count }));

  return {
    version: 1,
    generatedAt: new Date().toISOString(),
    count: wallpapers.length,
    categories,
    wallpapers,
  };
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const existingMap = await loadExistingCatalog(args.existing ?? (existsSync(args.out) ? args.out : null));
  const featured = await loadFeaturedIds();
  const featuredIds = new Set(featured.map((f) => f.id));

  console.log("Fetching ESA/Hubble wallpaper archive page 1...");
  const page1Html = await fetchText("https://esahubble.org/images/archive/wallpapers/", 6, 0);
  if (!page1Html) throw new Error("Failed to fetch archive page 1");

  const detectedMax = detectMaxPage(page1Html);
  const totalPages = args.maxPages ? Math.min(args.maxPages, detectedMax) : detectedMax;
  console.log(`Detected ${detectedMax} archive pages (crawling ${totalPages}, delay=${args.delayMs}ms, concurrency=${args.concurrency})...`);

  const candidates = new Map();
  for (const item of parseArchivePage(page1Html)) {
    candidates.set(item.id, item);
  }

  const remainingPages = Array.from({ length: Math.max(0, totalPages - 1) }, (_, i) => i + 2);
  await runPool(remainingPages, Math.min(2, args.concurrency), async (page) => {
    const html = await fetchText(
      `https://esahubble.org/images/archive/wallpapers/page/${page}/`,
      6,
      args.delayMs
    );
    if (!html) return;
    for (const item of parseArchivePage(html)) {
      if (!candidates.has(item.id)) {
        candidates.set(item.id, item);
      }
    }
  });

  // Always include curated featured wallpapers so site & apps have full metadata for them.
  for (const item of featured) {
    if (!candidates.has(item.id)) {
      candidates.set(item.id, {
        id: item.id,
        title: item.title,
        origWidth: item.width || 0,
        origHeight: item.height || 0,
        potw: item.year || "",
      });
    }
  }

  const candidateList = Array.from(candidates.values());
  console.log(`Collected ${candidateList.length} candidate wallpapers (${existingMap.size} cached); verifying detail pages...`);

  let reused = 0;
  let fetched = 0;
  let rejected = 0;
  let failed = 0;
  let processed = 0;
  const collected = [];

  mkdirSync(dirname(args.out), { recursive: true });

  const verified = await runPool(candidateList, args.concurrency, async (candidate) => {
    let result = null;
    if (existingMap.has(candidate.id)) {
      reused++;
      result = existingMap.get(candidate.id);
    } else {
      try {
        const html = await fetchText(`https://esahubble.org/images/${candidate.id}/`, 6, args.delayMs);
        if (!html) {
          rejected++;
        } else {
          fetched++;
          const parsed = parseDetailPage(html, candidate, featuredIds.has(candidate.id));
          if (!parsed) {
            rejected++;
          } else {
            result = parsed;
          }
        }
      } catch (err) {
        failed++;
        console.warn(`  failed ${candidate.id}: ${err.message}`);
      }
    }

    if (result) collected.push(result);
    processed++;
    if (processed % 50 === 0) {
      console.log(
        `  progress: ${processed}/${candidateList.length} (kept=${collected.length}, fetched=${fetched}, reused=${reused}, rejected=${rejected}, failed=${failed})`
      );
      if (fetched > 0) {
        writeFileSync(args.out, JSON.stringify(buildCatalogPayload(collected)));
      }
    }
    return result;
  });

  const wallpapers = verified.filter(Boolean);
  const catalog = buildCatalogPayload(wallpapers);

  writeFileSync(args.out, JSON.stringify(catalog));
  const kb = (Buffer.byteLength(JSON.stringify(catalog)) / 1024).toFixed(1);
  console.log(
    `Done! Wrote ${wallpapers.length} verified Hubble wallpapers (${kb} KB) to ${args.out} ` +
      `(reused=${reused}, fetched=${fetched}, rejected=${rejected}, failed=${failed})`
  );
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
