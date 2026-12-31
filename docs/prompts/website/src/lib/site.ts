import type { ImageMetadata } from "astro";

type Entry = { title: string; text: string | string[]; icon?: string; photo?: string };
type Service = Entry & { price: string; summary: string; includes: string[] };
type Tip = { title: string; photo: string; summary: string; sections: { heading: string; text: string | string[] }[] };
type Site = {
  style: string; name: string; icon: string; description: string; headline: string; intro: string; action: string;
  photo: string; address: string; closing: string; email?: string; phone?: string; formKey?: string; url?: string;
  facts: { value: string; label: string }[]; services: Service[]; steps: Entry[]; values: Entry[]; gallery: string[];
  tips: Tip[]; questions: { question: string; answer: string }[]; hours: { days: string; time: string }[]; story: Entry;
};
type Credit = { file: string; page: string; title: string; author: string; license: string; licenseUrl: string };

// src/site.json holds the content of the website. Until it exists, the example is shown.
const files = import.meta.glob<Site>("../site*.json", { eager: true, import: "default" });
const content = files["../site.json"] ?? files["../site.example.json"];

const slug = (title: string) => title.toLowerCase().normalize("NFKD").replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "") || "page";
const withSlugs = <T extends { title: string }>(entries: T[] = []) =>
  entries.map((entry, index) => {
    const name = slug(entry.title);
    return { ...entry, slug: entries.findIndex((other) => slug(other.title) === name) === index ? name : `${name}-${index + 1}` };
  });

export const site = {
  ...content,
  facts: content.facts ?? [], steps: content.steps ?? [], values: content.values ?? [], gallery: content.gallery ?? [],
  questions: content.questions ?? [], hours: content.hours ?? [],
  services: withSlugs(content.services), tips: withSlugs(content.tips),
};
export const paragraphs = (text: string | string[] = []) => (Array.isArray(text) ? text : [text]);
export const isPrice = (price = "") => /\d/.test(price);

const images = import.meta.glob<ImageMetadata>("../photos/*.{jpg,jpeg,png,webp,avif}", { eager: true, import: "default" });
const lists = import.meta.glob<Record<string, Credit>>("../photos/photos.json", { eager: true, import: "default" });
export const credits = lists["../photos/photos.json"] ?? {};
/** The picture for search words, or for the file name of an own photo in src/photos. */
export const photo = (words = "") => images[`../photos/${credits[words.trim()]?.file ?? words.trim()}`];

const icons = import.meta.glob<string>("/node_modules/@phosphor-icons/core/assets/{regular,duotone}/*.svg", { query: "?raw", import: "default" });
export async function icon(name: string, look: "regular" | "duotone" = "regular") {
  const load = icons[`/node_modules/@phosphor-icons/core/assets/${look}/${name}${look === "regular" ? "" : `-${look}`}.svg`];
  return load ? (await load()).replace("<svg ", '<svg aria-hidden="true" ') : "";
}
