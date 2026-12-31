import { existsSync, readFileSync } from "node:fs";
import { defineConfig, fontProviders } from "astro/config";

const file = existsSync("./src/site.json") ? "./src/site.json" : "./src/site.example.json";
const site = JSON.parse(readFileSync(file, "utf8"));

// The fonts of each style: headlines, then text.
const fonts = {
  workshop: [["Young Serif", 400], "Work Sans"],
  poster: [["Familjen Grotesk", 700], "Figtree"],
  editorial: [["Newsreader", 500], "Source Sans 3"],
  night: [["Bricolage Grotesque", 700], "Figtree"],
};
const [[display, weight], text] = fonts[site.style] ?? fonts.workshop;
const provider = fontProviders.fontsource();

export default defineConfig({
  site: site.url || "https://example.com",
  devToolbar: { enabled: false },
  fonts: [
    { provider, name: display, cssVariable: "--font-display", weights: [weight], styles: ["normal"], fallbacks: ["Georgia", "serif"] },
    { provider, name: text, cssVariable: "--font-text", weights: [400, 600], styles: ["normal"], fallbacks: ["Segoe UI", "sans-serif"] },
  ],
});
