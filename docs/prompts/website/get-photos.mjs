// Downloads one photo for each "photo" and "gallery" entry of src/site.json from Wikimedia Commons.
// Only pictures that people there marked as featured or quality, with a license that allows use on a website.
// Photos that are already there are kept. Delete one from src/photos and its entry in photos.json to get another.
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";

const folder = "src/photos";
const list = `${folder}/photos.json`;
const headers = { "User-Agent": "MyWebsiteKit/1.0 (https://github.com/murtazarang/ubuntu-PC-setup)" };
const wait = (seconds) => new Promise((done) => setTimeout(done, seconds * 1000));
const plain = (html) => (html ?? "").replace(/<[^>]*>/g, "").replace(/&amp;/g, "&").replace(/\s+/g, " ").trim();

const site = JSON.parse(readFileSync(existsSync("src/site.json") ? "src/site.json" : "src/site.example.json", "utf8"));
const photos = existsSync(list) ? JSON.parse(readFileSync(list, "utf8")) : {};
const wanted = new Set();
(function collect(value, key) {
  if (typeof value === "string" && (key === "photo" || key === "gallery")) wanted.add(value.trim());
  else if (value && typeof value === "object") for (const [name, child] of Object.entries(value)) collect(child, Array.isArray(value) ? key : name);
})(site, "");

async function request(url) {
  for (let attempt = 1; ; attempt++) {
    const response = await fetch(url, { headers, signal: AbortSignal.timeout(40_000) });
    if (response.ok) return response;
    if ((response.status !== 429 && response.status < 500) || attempt === 5) throw new Error(`answer ${response.status}`);
    await wait(Number(response.headers.get("retry-after")) || attempt * 3);
  }
}

// Shows something else than the thing itself: signs of other shops, buildings, streets, people, old pictures.
const elsewhere = /shop|store|restaurant|caf[eé]|\bsign|logo|brand|advert|building|fa[cç]ade|architecture|street|town|city|village|church|castle|museum|monument|factory|\bmills?\b|station|people|portrait|\b(wo)?m[ae]n\b|person|player|festival|\brac(e|es|ing)\b|championship|histor|black and white|painting|drawing|panorama|mountain|river|underwater|wreck|abandon|derelict|ruin|rust|waste|accident|protest|\bbox(es)?\b|container|parking/i;
const usual = /quality images|featured pictures|taken (with|in|on)|photographs? by|images by|uploaded|cc-|license|self-published/i;
const has = (text, word) => new RegExp(`\\b${word.replace(/s$/, "")}(s|es)?\\b`, "i").test(text);

/** Lower is better. Infinity: the picture does not show these words. */
function score(page, words) {
  const categories = (page.categories ?? []).map((category) => category.title.replace(/^Category:/, "")).filter((name) => !usual.test(name));
  const terms = words.split(/\s+/);
  if (!terms.every((term) => has(`${page.title} ${categories.join(" ")}`, term))) return Infinity;
  if (words.match(elsewhere)) return page.index;
  const bad = (elsewhere.test(page.title) ? 3 : 0) + categories.filter((name) => elsewhere.test(name)).length;
  const named = terms.every((term) => has(page.title, term));
  if (bad && !named) return Infinity;
  return page.index / 10 + bad * 3 - (named ? 4 : 0);
}

const found = new Map();
async function search(words) {
  if (found.has(words)) return found.get(words);
  const query = new URLSearchParams({
    action: "query", format: "json", generator: "search", gsrnamespace: "6", gsrlimit: "50",
    gsrsearch: `${words} haswbstatement:P6731=Q63348049|P6731=Q63348069`,
    prop: "imageinfo|categories", cllimit: "max", iiprop: "url|size|mime|extmetadata", iiurlwidth: "1920",
    iiextmetadatafilter: "LicenseShortName|LicenseUrl|Artist",
  });
  for (let attempt = 1; ; attempt++) {
    const answer = await (await request(`https://commons.wikimedia.org/w/api.php?${query}`)).json();
    if (!answer.error) {
      const pages = Object.values(answer.query?.pages ?? {}).map((page) => ({ ...page, score: score(page, words) }));
      found.set(words, pages.filter((page) => page.score < Infinity).sort((a, b) => a.score - b.score));
      return found.get(words);
    }
    if (attempt === 10) throw new Error(answer.error.code);
    await wait(Math.min(10, attempt * 2)); // The search is often busy for a few seconds.
  }
}

mkdirSync(folder, { recursive: true });
// The word that most of the searches share, for example "bicycle".
const count = {};
for (const words of wanted) for (const word of new Set(words.toLowerCase().split(/\s+/))) count[word] = (count[word] ?? 0) + 1;
const subject = Object.keys(count).sort((a, b) => count[b] - count[a])[0] ?? "";
const used = new Set(Object.values(photos).map((photo) => photo.page));
for (const words of wanted) {
  if (!words || /\.(jpe?g|png|webp|avif)$/i.test(words)) continue; // The name of an own photo.
  if (photos[words] && existsSync(`${folder}/${photos[words].file}`)) continue;
  process.stdout.write(`Photo: ${words} ... `);
  try {
    let page;
    // Without a good result, stay with the main subject: a single word alone finds "tube" radios for "inner tube".
    for (const terms of new Set([words, `${subject} ${words.split(/\s+/).at(-1)}`, subject, site.photo])) {
      page = (await search(terms)).find(({ imageinfo: [info] }) =>
        info.mime === "image/jpeg" && info.width >= 1600 && info.width > info.height * 1.2 && info.width < info.height * 2.2 &&
        !used.has(info.descriptionurl) && /^(CC0|CC BY|Public domain)/i.test(info.extmetadata?.LicenseShortName?.value ?? ""));
      if (page) break;
    }
    if (!page) { console.log("nothing found"); continue; }
    const [info] = page.imageinfo;
    const file = `${words.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "") || "photo"}.jpg`;
    writeFileSync(`${folder}/${file}`, Buffer.from(await (await request(info.thumburl)).arrayBuffer()));
    used.add(info.descriptionurl);
    photos[words] = {
      file, page: info.descriptionurl, title: page.title.replace(/^File:|\.\w+$/g, ""),
      author: plain(info.extmetadata.Artist?.value) || "Unknown", license: info.extmetadata.LicenseShortName.value,
      licenseUrl: info.extmetadata.LicenseUrl?.value ?? "",
    };
    writeFileSync(list, JSON.stringify(photos, null, 2) + "\n");
    console.log("ready");
  } catch (error) { console.log(`not loaded (${error.message})`); }
}
