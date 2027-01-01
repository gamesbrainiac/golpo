// The landing page of the project site (index.html). It follows the approved mockup "A, Evening": one dark page with
// galleries of app pictures. The pictures are the reference pictures of the golden tests in `app/test/landing/`
// (`make landing-shots` renews them), copied to `landing/pictures/` by the build, so there is one copy of each. The
// page loads nothing from outside: Sora and Inter come from `landing/fonts/`, its CSS is in the page, and its few lines of
// script are inline and named in its Content-Security-Policy by hash (check-site.ts checks both).
//
// When a screen on this page changes: run `make landing-shots`, look at the pictures, and read the words of the page
// again (docs/publishing-the-docs-site.md, "The landing page").
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { escapeHtml } from "./escape.js";
import { ICON_HREF, LOGO_SVG } from "./logo.js";

/** The folders the landing page is built from. */
export interface LandingSources {
  /** `app/test/landing/goldens`: the pictures. */
  readonly picturesDir: string;
  /** `app/assets/fonts`: Sora, Inter and their licences. */
  readonly fontsDir: string;
}

/** Where the landing assets are written, relative to the site root. */
export const LANDING_PICTURES_DIR = "landing/pictures";
export const LANDING_FONTS_DIR = "landing/fonts";

/** The files of the fonts folder the site serves: the two typefaces and their licences. */
export const LANDING_FONT_FILES = [
  "Sora.ttf",
  "Inter.ttf",
  "Sora-OFL.txt",
  "Inter-OFL.txt",
] as const;

export const GITHUB_URL = "https://github.com/gamesbrainiac/golpo";

/** Text and background colours the page sets together; the tests check each pair for a contrast of 4.5 to 1. */
export const LANDING_CONTRAST_PAIRS: readonly {
  readonly name: string;
  readonly fg: string;
  readonly bg: string;
}[] = [
  { name: "body text", fg: "#eef5f0", bg: "#07211e" },
  { name: "heading", fg: "#fff4dc", bg: "#07211e" },
  { name: "lead text", fg: "#c6d8d1", bg: "#07211e" },
  { name: "muted text", fg: "#a9c1b9", bg: "#07211e" },
  { name: "muted text on the band", fg: "#a9c1b9", bg: "#0b2f2a" },
  { name: "muted text on a card", fg: "#a9c1b9", bg: "#123f38" },
  { name: "light text on a card", fg: "#eef5f0", bg: "#123f38" },
  { name: "heading on the band", fg: "#fff4dc", bg: "#0b2f2a" },
  { name: "text on a lighter card", fg: "#fff4dc", bg: "#17544a" },
  { name: "link", fg: "#f9c367", bg: "#07211e" },
  { name: "button", fg: "#1b2233", bg: "#f7ae33" },
  { name: "text on the amber panel", fg: "#1b2233", bg: "#f7ae33" },
  { name: "code on the dark box", fg: "#fff4dc", bg: "#0b2f2a" },
  { name: "dark button on the amber panel", fg: "#fff4dc", bg: "#0b2f2a" },
  { name: "switch label", fg: "#eef5f0", bg: "#1c2333" },
  { name: "switch label, chosen", fg: "#1b2233", bg: "#f7ae33" },
  { name: "gallery button", fg: "#fff4dc", bg: "#1d4f47" },
  { name: "chapter table text", fg: "#fff4dc", bg: "#0b2f2a" },
  { name: "chapter table, corrected", fg: "#1b2233", bg: "#f7ae33" },
  { name: "chapter table head", fg: "#a9c1b9", bg: "#123f38" },
];

const CSS = `
@font-face { font-family: Sora; src: url("landing/fonts/Sora.ttf") format("truetype"); font-weight: 100 800; font-display: swap; }
@font-face { font-family: Inter; src: url("landing/fonts/Inter.ttf") format("truetype"); font-weight: 100 900; font-display: swap; }
* { box-sizing: border-box; }
html { color-scheme: dark; scroll-behavior: smooth; scroll-padding-top: 1rem; }
body { margin: 0; background: #07211e; color: #eef5f0; font-family: Inter, system-ui, sans-serif; font-size: 18px; line-height: 1.6; }
h1, h2 { font-family: Sora, system-ui, sans-serif; font-weight: 700; color: #fff4dc; text-wrap: balance; }
a { color: #f9c367; }
a:hover { color: #fff4dc; }
:focus-visible { outline: 3px solid #f7ae33; outline-offset: 3px; border-radius: 6px; }
img { display: block; width: 100%; height: auto; }
.skip { position: absolute; left: 16px; top: -80px; z-index: 5; padding: 10px 18px; background: #fff4dc; color: #1b2233; border-radius: 10px; }
.skip:focus { top: 12px; }
.wrap { max-width: 1160px; margin: 0 auto; padding-left: 24px; padding-right: 24px; }
.top { background: #0b2f2a; }
.top .wrap { padding-top: 14px; padding-bottom: 14px; display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 8px 32px; }
.brand { display: flex; align-items: center; gap: 12px; min-height: 44px; color: #fff4dc; text-decoration: none; font-family: Sora, system-ui, sans-serif; font-weight: 700; font-size: 24px; }
.brand svg { width: 44px; height: 44px; }
.menu { display: flex; flex-wrap: wrap; align-items: center; gap: 4px clamp(10px, 2vw, 24px); font-weight: 500; font-size: 17px; }
.menu a { color: #eef5f0; text-decoration: none; padding: 9px 0; }
.menu a:hover { text-decoration: underline; }
.menu a.pill, .pill { background: #f7ae33; color: #1b2233; text-decoration: none; font-weight: 600; border-radius: 24px; padding: 9px 24px; }
.menu a.pill { color: #1b2233; }
.hero { padding: 84px 24px 0; text-align: center; }
.hero h1 { margin: 0 auto; max-width: 900px; font-size: clamp(38px, 6vw, 80px); line-height: 1.06; letter-spacing: -0.035em; }
.hero .intro { margin: 24px auto 0; max-width: 640px; font-size: 21px; line-height: 1.55; color: #c6d8d1; }
.buttons { margin-top: 34px; display: flex; flex-wrap: wrap; justify-content: center; gap: 14px; }
.big { display: inline-block; font-weight: 600; font-size: 19px; border-radius: 30px; text-decoration: none; padding: 14px 32px; }
.big.fill { background: #f7ae33; color: #1b2233; }
.big.line { border: 2px solid #5f8f85; color: #fff4dc; padding: 12px 30px; }
.note { margin: 18px 0 0; font-size: 16px; color: #a9c1b9; }
.hero-art { position: relative; max-width: 1160px; margin: 64px auto 0; padding: 0 9% 5% 0; }
.hero-art .over { position: absolute; right: 0; bottom: 0; width: 23%; border: clamp(3px, 0.6vw, 8px) solid #2a3140; border-radius: clamp(14px, 3.2vw, 42px); overflow: hidden; background: #10131b; }
.tablet { border: 10px solid #2a3140; border-radius: 30px; overflow: hidden; background: #10131b; }
.phone { width: 300px; max-width: 100%; border: 7px solid #2a3140; border-radius: 42px; overflow: hidden; background: #10131b; flex: 0 0 auto; }
.phone.w296 { width: 296px; }
.phone.w310 { width: 310px; }
.phone.w320 { width: 320px; }
.phone.pull { margin-top: -190px; }
.phone.drop { margin-top: 56px; }
.band { margin-top: 150px; padding: 110px 0 100px; background: #0b2f2a; }
.chapter { padding-top: 150px; }
h2 { margin: 0; font-size: clamp(34px, 5vw, 64px); line-height: 1.08; letter-spacing: -0.03em; }
.lead { margin: 22px 0 0; max-width: 680px; font-size: 21px; line-height: 1.55; color: #a9c1b9; }
.lead strong, .caption strong, .trio strong { font-weight: 600; color: #fff4dc; }
.gallery { list-style: none; margin: 52px 0 0; padding: 4px max(24px, calc((100% - 1112px) / 2)) 14px; scroll-padding-left: max(24px, calc((100% - 1112px) / 2)); display: flex; gap: 20px; overflow-x: auto; scroll-snap-type: x mandatory; scrollbar-width: thin; scrollbar-color: #5f8f85 transparent; }
.slide { scroll-snap-align: start; }
.slide.hl { flex: 0 0 min(1112px, 88vw); height: 640px; border-radius: 32px; overflow: hidden; background: #07211e; padding: clamp(28px, 4vw, 48px) clamp(24px, 4vw, 48px) 0; }
.slide.hl p { margin: 0; max-width: 560px; font-family: Sora, system-ui, sans-serif; font-weight: 600; font-size: clamp(22px, 2.4vw, 30px); line-height: 1.25; color: #fff4dc; }
.devices { margin-top: 40px; display: flex; justify-content: safe center; align-items: flex-start; gap: 28px; }
.devices .tablet { width: 880px; flex: 0 0 auto; }
.slide.card { display: flex; flex-direction: column; gap: 18px; flex: 0 0 min(360px, 84vw); }
.slide.card.wide { flex-basis: min(640px, 84vw); }
.stage { height: 520px; border-radius: 28px; overflow: hidden; background: #123f38; padding: 44px 32px 0; display: flex; justify-content: center; align-items: flex-start; }
.stage.lighter { background: #17544a; }
.stage .tablet { width: 900px; flex: 0 0 auto; align-self: flex-start; margin-right: -330px; }
.caption { margin: 0; padding: 0 6px; font-size: 18px; line-height: 1.5; color: #a9c1b9; }
.gal-buttons { display: none; justify-content: flex-end; gap: 12px; margin-top: 22px; }
.js .gal-buttons { display: flex; }
.gal-buttons button { width: 48px; height: 48px; border: 0; border-radius: 50%; background: #1d4f47; color: #fff4dc; cursor: pointer; display: flex; align-items: center; justify-content: center; }
.gal-buttons button:hover { background: #2a6a5f; }
.gal-buttons svg { width: 22px; height: 22px; fill: none; stroke: currentColor; stroke-width: 2.5; stroke-linecap: round; stroke-linejoin: round; }
.chapters { width: 100%; font-size: 17px; line-height: 1.35; color: #fff4dc; display: grid; grid-template-columns: 1fr 1fr; gap: 12px 14px; }
.chapters span { background: #0b2f2a; border-radius: 10px; padding: 13px 14px; }
.chapters .head { background: none; padding: 0; color: #a9c1b9; }
.chapters .fixed { background: #f7ae33; color: #1b2233; }
.switch-section { padding: 150px 24px 0; text-align: center; }
.switch-section h2 { margin: 0 auto; max-width: 800px; }
.switch-stage { margin: 52px auto 0; max-width: 1112px; background: #123f38; border-radius: 34px; padding: clamp(14px, 4vw, 56px) clamp(14px, 4vw, 56px) 0; overflow: hidden; }
.switch-stage .tablet { border-bottom: 0; border-radius: 30px 30px 0 0; }
.pane + .pane { margin-top: 28px; }
.pane-label { margin: 0 0 12px; font-weight: 600; color: #fff4dc; text-align: left; }
.js .pane-label { display: none; }
.js .pane[hidden] { display: none; }
.switch { display: none; margin: 28px auto 0; background: #1c2333; border-radius: 30px; padding: 5px; }
.js .switch { display: inline-flex; }
.switch button { border: 0; border-radius: 26px; min-height: 48px; padding: 0 30px; font: inherit; font-weight: 600; cursor: pointer; background: transparent; color: #eef5f0; }
.switch button[aria-pressed="true"] { background: #f7ae33; color: #1b2233; }
.find-stage { margin-top: 56px; background: #123f38; border-radius: 34px; padding: 64px 32px 0; height: 700px; overflow: hidden; display: flex; flex-wrap: wrap; justify-content: center; gap: 32px; }
.trio { margin-top: 32px; display: grid; grid-template-columns: repeat(auto-fit, minmax(270px, 1fr)); gap: 24px 40px; color: #a9c1b9; }
.trio p { margin: 0; }
.build { padding-top: 150px; }
.panel { background: #f7ae33; color: #1b2233; border-radius: 34px; padding: clamp(36px, 5vw, 68px) clamp(24px, 5vw, 60px); display: flex; flex-wrap: wrap; gap: 44px 64px; }
.panel .text { flex: 1 1 430px; min-width: 0; }
.panel h2 { color: #1b2233; }
.panel p { margin: 20px 0 0; font-size: 20px; }
.panel pre { margin: 22px 0 0; background: #0b2f2a; color: #fff4dc; border-radius: 14px; padding: 18px 20px; overflow-x: auto; font-size: 15px; line-height: 1.7; }
.panel code { font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; }
.panel :focus-visible { outline-color: #1b2233; }
.dark-button { display: inline-block; margin-top: 28px; background: #0b2f2a; color: #fff4dc; text-decoration: none; font-weight: 600; font-size: 20px; border-radius: 30px; padding: 15px 36px; }
.panel nav { flex: 1 1 300px; display: flex; flex-direction: column; }
.panel nav a { color: #1b2233; font-weight: 600; font-size: 21px; padding: 17px 0; border-bottom: 2px solid #8a5200; }
.panel nav a:last-child { border-bottom: 0; }
.faq { padding-top: 140px; }
.faq .list { margin-top: 36px; }
details { border-top: 1px solid #5f8f85; }
summary { cursor: pointer; padding: 22px 0; font-family: Sora, system-ui, sans-serif; font-weight: 600; font-size: 21px; color: #fff4dc; }
details p { margin: 0 0 26px; max-width: 700px; color: #c6d8d1; }
.foot { padding-top: 100px; padding-bottom: 56px; display: flex; flex-wrap: wrap; justify-content: space-between; gap: 16px 40px; color: #a9c1b9; font-size: 16px; }
.foot span:last-child { display: flex; gap: 28px; }
@media (prefers-reduced-motion: reduce) { html { scroll-behavior: auto; } * { transition: none !important; animation: none !important; } }
@media (max-width: 480px) { .stage { padding: 32px 16px 0; } .find-stage { padding: 40px 12px 0; } .panel nav a { font-size: 19px; } }
`.trim();

const ARROW_LEFT = '<path d="M15 5 L8 12 L15 19"></path>';
const ARROW_RIGHT = '<path d="M9 5 L16 12 L9 19"></path>';

/** The script: marks the page as scripted, moves the galleries by buttons and switches Cover and Text. */
const SCRIPT = `
document.documentElement.classList.add("js");
document.addEventListener("DOMContentLoaded", function () {
  var calm = matchMedia("(prefers-reduced-motion: reduce)");
  document.querySelectorAll("[data-slide]").forEach(function (button) {
    button.addEventListener("click", function () {
      var row = document.getElementById(button.getAttribute("data-slide"));
      row.scrollBy({ left: Number(button.getAttribute("data-dir")) * row.clientWidth * 0.7, behavior: calm.matches ? "auto" : "smooth" });
    });
  });
  document.getElementById("pane-cover").hidden = true;
  var buttons = document.querySelectorAll("[data-pane]");
  buttons.forEach(function (button) {
    button.addEventListener("click", function () {
      buttons.forEach(function (other) {
        var on = other === button;
        other.setAttribute("aria-pressed", String(on));
        document.getElementById(other.getAttribute("data-pane")).hidden = !on;
      });
    });
  });
});
`.trim();

/** One picture of the page. */
interface Picture {
  readonly width: number;
  readonly height: number;
}

function pngSize(path: string): Picture {
  const head = readFileSync(path);
  if (head.length < 24 || head.toString("latin1", 1, 4) !== "PNG")
    throw new Error(`${path}: not a PNG picture`);
  return { width: head.readUInt32BE(16), height: head.readUInt32BE(20) };
}

function sha256Base64(text: string): string {
  return createHash("sha256").update(text).digest("base64");
}

/** The pictures the page shows, by name (the files of the golden folder). */
export const LANDING_PICTURE_NAMES = [
  "appearance",
  "bookmarks",
  "consent",
  "downloads",
  "library-tablet",
  "player-phone",
  "player-tablet",
  "recap-consent",
  "recap-person",
  "recap-phone",
  "recap-story",
  "recap-tablet",
  "search",
  "sleep",
  "text-found-phone",
  "text-found-tablet",
] as const;
export type PictureName = (typeof LANDING_PICTURE_NAMES)[number];

/** The page as one HTML text. Reads only the sizes of the pictures. */
export function renderLanding(sources: LandingSources): string {
  const sizes = new Map<PictureName, Picture>(
    LANDING_PICTURE_NAMES.map((name) => [
      name,
      pngSize(join(sources.picturesDir, `${name}.png`)),
    ]),
  );
  let shown = 0;
  /** The first two pictures are above the fold; the others load when they come near. */
  const img = (name: PictureName, alt: string): string => {
    const size = sizes.get(name);
    if (size === undefined) throw new Error(`no picture ${name}`);
    const lazy = shown++ >= 2 ? ' loading="lazy" decoding="async"' : "";
    return `<img src="${LANDING_PICTURES_DIR}/${name}.png" width="${size.width}" height="${size.height}" alt="${escapeHtml(alt)}"${lazy}>`;
  };
  const phone = (
    name: PictureName,
    alt: string,
    size: "" | "w296" | "w310" | "w320" = "",
    extra = "",
  ): string =>
    `<div class="phone${size ? ` ${size}` : ""}${extra ? ` ${extra}` : ""}">${img(name, alt)}</div>`;
  const tablet = (name: PictureName, alt: string): string =>
    `<div class="tablet">${img(name, alt)}</div>`;

  const gallery = (id: string, label: string, slides: string[]): string =>
    [
      `<ul class="gallery" id="${id}" tabindex="0" aria-label="${escapeHtml(label)}">`,
      ...slides,
      "</ul>",
      `<div class="wrap gal-buttons"><button type="button" data-slide="${id}" data-dir="-1" aria-controls="${id}" aria-label="Previous pictures"><svg aria-hidden="true" viewBox="0 0 24 24">${ARROW_LEFT}</svg></button><button type="button" data-slide="${id}" data-dir="1" aria-controls="${id}" aria-label="More pictures"><svg aria-hidden="true" viewBox="0 0 24 24">${ARROW_RIGHT}</svg></button></div>`,
    ].join("\n");
  const highlight = (text: string, devices: string): string =>
    `<li class="slide hl"><p>${text}</p><div class="devices">${devices}</div></li>`;
  const card = (
    head: string,
    text: string,
    inner: string,
    variant: "" | "wide" = "",
    lighter = false,
  ): string =>
    `<li class="slide card${variant ? ` ${variant}` : ""}"><div class="stage${lighter ? " lighter" : ""}">${inner}</div><p class="caption"><strong>${head}</strong> ${text}</p></li>`;
  const chapter = (id: string, h: string, lead: string): string =>
    `<div class="wrap"><h2 id="${id}-title">${h}</h2><p class="lead">${lead}</p></div>`;

  const docs = (page: string): string => page;
  const logo = LOGO_SVG.replace(
    "<svg ",
    '<svg aria-hidden="true" focusable="false" ',
  );

  const chapterRows = [
    ["Chapter 4", "Chapter 4", false],
    ["Chapter 5", "Chapter 5", false],
    ["Chapter 6", "Chapter 5.5", true],
    ["Chapter 7", "Chapter 6", false],
    ["Chapter 8", "Chapter 7", false],
  ] as const;

  const faq: readonly [string, string][] = [
    [
      "Can I install Golpo today?",
      `Not from a store or a download page yet. You can build it for Android yourself; the steps are in the <a href="${GITHUB_URL}">README on GitHub</a>.`,
    ],
    [
      "What do I need?",
      "Android 8 or later, or iOS 16.1 or later. Phones and tablets both work.",
    ],
    [
      "Where do the books come from?",
      "From you. Golpo plays files you already have, and plugins can add catalogues such as LibriVox, which has free public domain audiobooks.",
    ],
    [
      "Does Golpo send my audio anywhere to find my place?",
      "No. Your phone’s own speech recognition does it on the phone, from the sound of the book. Golpo asks you once before it starts, and you can turn it off in Settings. On Android it needs version 13 or later and the microphone permission, because Android demands that for speech recognition. Golpo records nothing. On some Android devices the microphone could open for up to 3 seconds, and Golpo then stops.",
    ],
    [
      "Where does the text go when I ask for a summary?",
      "To the AI you chose, and nowhere else: a server of your own, or an AI company that you use with your own key. You can save several, but all books use the one you pick, and Golpo never switches by itself. Golpo sends parts of the book’s text up to where you’ve listened, the people and places it found, the name you ask about, and instructions for the summary. It doesn’t send the title, the author, file names, your library or your position. With a company, the text goes over the internet, the company’s own terms apply, and it may charge you. Golpo asks you before it first sends text to each of them, and you can withdraw your consent in Settings. Until you set one up, nothing is sent.",
    ],
    [
      "Does Golpo ever send text without me asking?",
      "Only if you turn on “Prepare while charging”, which is off at first. Golpo then also sends the chapters you’ve finished, to the same AI, so a summary is ready sooner. It does that only while Golpo is still running, the device is charging and the network has no data limit. It needs an https address, unless the server runs on the device itself.",
    ],
    ["Is it free?", "Yes. Golpo is open source under the MIT licence."],
  ];

  const docLinks: readonly [string, string][] = [
    ["guides/getting-started.html", "Getting started"],
    ["guides/search.html", "Search guide"],
    ["guides/security.html", "Security, privacy and sandbox"],
    ["reference/manifest.html", "Manifest reference"],
    ["reference/host-api.html", "Host API reference"],
  ];

  const body = [
    '<a class="skip" href="#main">Skip to content</a>',
    '<header class="top"><div class="wrap">',
    `<a class="brand" href="#top">${logo}Golpo</a>`,
    `<nav class="menu" aria-label="Main"><a href="#read">Read</a><a href="#listen">Listen</a><a href="#find">Find</a><a href="${GITHUB_URL}">GitHub</a><a class="pill" href="${docs("README.html")}">Docs</a></nav>`,
    "</div></header>",
    '<main id="main">',
    '<section class="hero" id="top">',
    "<h1>Hear the story. Read the page it’s on.</h1>",
    '<p class="intro">Golpo is an open source audiobook player for Android and iPhone. It plays the books you already have and keeps the text beside them.</p>',
    `<div class="buttons"><a class="big fill" href="${docs("README.html")}">Read the docs</a><a class="big line" href="${GITHUB_URL}">Build it from GitHub</a></div>`,
    '<p class="note">Golpo is still being built. There’s no download yet.</p>',
    `<div class="hero-art">${tablet("text-found-tablet", "Golpo on a tablet: the text of Dracula with one sentence highlighted, and the player beside it")}<div class="over">${img("player-phone", "The player on a phone, with Dracula and its cover")}</div></div>`,
    "</section>",

    '<section class="band" aria-labelledby="know-title">',
    '<div class="wrap"><h2 id="know-title">Get to know Golpo</h2></div>',
    gallery("hl", "Highlights", [
      highlight(
        "All your audiobooks in one library, with your place in each.",
        tablet(
          "library-tablet",
          "The library on a tablet, with covers and progress",
        ),
      ),
      highlight(
        "The narrator’s sentence, found in the text.",
        phone(
          "text-found-phone",
          "The text page with a sentence highlighted",
          "w320",
        ) +
          phone(
            "appearance",
            "Text size, typeface, line spacing and margins",
            "w320",
          ),
      ),
      highlight(
        "The story so far, up to where you stopped.",
        phone(
          "recap-phone",
          "The Recap tab for Dracula: the story so far, and the people and places with a line about each",
          "w320",
        ) +
          phone("recap-person", "A summary about Renfield in Dracula", "w320"),
      ),
      highlight(
        "Falls asleep when you do.",
        phone("sleep", "The sleep timer", "w320") +
          phone("bookmarks", "Bookmarks with notes", "w320"),
      ),
      highlight(
        "New books come in while you listen.",
        phone(
          "search",
          "Search results for Dracula, from the library and LibriVox",
          "w320",
        ) +
          phone("downloads", "Books downloading and waiting for Wi-Fi", "w320"),
      ),
    ]),
    "</section>",

    '<section class="chapter" id="read" aria-labelledby="read-title">',
    chapter(
      "read",
      "Lose your place. Golpo finds it.",
      "Press play or pause and Golpo listens to a few seconds of the book, finds those words in the text and highlights them. <strong>The audio never leaves your phone.</strong> Golpo asks you once before it starts. It works on iPhone and on Android 13 or later.",
    ),
    gallery("rd", "Reading along", [
      card(
        "The right sentence.",
        "Highlighted for three seconds, so your eyes land on it.",
        phone("text-found-phone", "A highlighted sentence in Dracula", "w296"),
      ),
      card(
        "Page and player together.",
        "On a tablet, the text sits beside the controls.",
        tablet("text-found-tablet", "Text and player side by side on a tablet"),
        "wide",
        true,
      ),
      card(
        "Easy on the eyes.",
        "Choose the size, typeface, line spacing and margins.",
        phone("appearance", "The reading settings", "w296"),
      ),
      card(
        "Chapters that line up.",
        "Add an EPUB, MOBI or text file. If an interlude throws the count off, correct one chapter and the later ones follow.",
        `<div class="chapters" role="table" aria-label="Audio chapters beside text chapters"><span class="head" role="columnheader">Audio</span><span class="head" role="columnheader">Text</span>${chapterRows
          .map(
            ([a, b, fixed]) =>
              `<span role="cell">${a}</span><span role="cell"${fixed ? ' class="fixed"' : ""}>${b}</span>`,
          )
          .join("")}</div>`,
      ),
    ]),
    "</section>",

    '<section class="switch-section" aria-labelledby="switch-title">',
    '<h2 id="switch-title">One tap from cover to page</h2>',
    `<div class="switch-stage"><div class="pane" id="pane-text"><p class="pane-label">Text</p><div class="tablet">${img("text-found-tablet", "The Text page on a tablet")}</div></div><div class="pane" id="pane-cover"><p class="pane-label">Cover</p><div class="tablet">${img("player-tablet", "The Cover page on a tablet")}</div></div></div>`,
    '<div class="switch" role="group" aria-label="Choose the page"><button type="button" data-pane="pane-cover" aria-pressed="false">Cover</button><button type="button" data-pane="pane-text" aria-pressed="true">Text</button></div>',
    "</section>",

    '<section class="chapter" id="recap" aria-labelledby="recap-title">',
    chapter(
      "recap",
      "Been away from a book? Catch up.",
      "The Recap tab sums up the story so far, a chapter, or a person or place. It uses only the part you’ve heard. <strong>The summaries come from an AI server of your own</strong>, such as Ollama or LM Studio, or from an AI company with your own key, and they can be wrong. The tab appears once you’ve set one up, and the book needs a companion text.",
    ),
    gallery("rc", "The Recap tab", [
      card(
        "The story so far.",
        "Written by the AI you chose, up to where you stopped. Your device can read it aloud in its own voice, offline.",
        phone(
          "recap-story",
          "The story so far of Dracula, as far as chapter 6",
          "w296",
        ),
      ),
      card(
        "Chapter by chapter.",
        "Open a chapter you’ve heard to read a summary of just that one.",
        tablet(
          "recap-tablet",
          "The Recap tab on a tablet: “Someone missing?” and the chapters heard",
        ),
        "wide",
        true,
      ),
      card(
        "Who was Renfield?",
        "Golpo lists the people and places you’ve heard about, so you don’t have to type. Tap one to catch up. “Someone missing?” is there for a name the AI overlooked. Every summary says that an AI wrote it.",
        phone(
          "recap-person",
          "A summary about Renfield, with the note that an AI wrote it and can be wrong",
          "w296",
        ),
      ),
      card(
        "Golpo asks first.",
        "You see who gets the text and what is sent. Nothing goes out until you agree.",
        phone(
          "recap-consent",
          "The question before text is sent: the server, what is sent and what is not",
          "w296",
          "pull",
        ),
      ),
    ]),
    "</section>",

    '<section class="chapter" id="listen" aria-labelledby="listen-title">',
    chapter(
      "listen",
      "Made for thirty-hour books.",
      "Bring single files or whole folders and sort them your way. <strong>Golpo remembers where you stopped in every one</strong>, and a backup keeps it safe.",
    ),
    gallery("ls", "Listening", [
      card(
        "A library that fits.",
        "Folders, progress and finished books at a glance.",
        tablet("library-tablet", "The library on a tablet"),
        "wide",
        true,
      ),
      card(
        "Big, plain controls.",
        "Skip, change speed or jump to a chapter. You can pause from the lock screen too.",
        phone("player-phone", "The player with Dracula", "w296"),
      ),
      card(
        "Sleep timer.",
        "Stop after some minutes or at the end of the chapter.",
        phone("sleep", "The sleep timer", "w296", "pull"),
      ),
      card(
        "Bookmarks with notes.",
        "Mark a line you want to hear again.",
        phone("bookmarks", "Bookmarks", "w296", "pull"),
      ),
    ]),
    "</section>",

    '<section class="chapter" id="find" aria-labelledby="find-title">',
    // A sentence about Audnexus waits for a release: docs/publishing-the-docs-site.md, "Waiting for a release".
    chapter(
      "find",
      "Plugins go looking.",
      "One search asks your library and every plugin. LibriVox brings free audiobooks, and Open Library adds covers and details. <strong>Every plugin runs in a sandbox, and you see what it can access first.</strong>",
    ),
    `<div class="wrap"><div class="find-stage">${phone("search", "Search results from the library and from LibriVox", "w310")}${phone("consent", "The prompt before Open Library is installed: what it can access and the websites it connects to", "w310", "drop")}${phone("downloads", "Downloads: running, paused and waiting for Wi-Fi", "w310")}</div>`,
    '<div class="trio"><p><strong>Search once.</strong> Your own books show up while you’re still typing.</p><p><strong>Check first.</strong> Golpo names the maker, the permissions and the websites a plugin connects to.</p><p><strong>Download.</strong> Pause, resume or wait for Wi-Fi. On Android it carries on in the background.</p></div></div>',
    "</section>",

    '<section class="wrap build"><div class="panel">',
    '<div class="text"><h2>Write your own plugin</h2>',
    "<p>The docs take you from an empty folder to a tested plugin. The SDK is on npm. This creates your project:</p>",
    '<pre tabindex="0"><code>npx --yes --package @golpoaudio/plugin-sdk \\\n  golpo-plugin init books \\\n  --id org.example.books --name "Example Books"</code></pre>',
    `<a class="dark-button" href="${docs("README.html")}">Open the docs</a></div>`,
    `<nav aria-label="Documentation">${docLinks.map(([href, label]) => `<a href="${href}">${escapeHtml(label)}</a>`).join("")}</nav>`,
    "</div></section>",

    '<section class="wrap faq" aria-labelledby="faq-title"><h2 id="faq-title">Questions</h2><div class="list">',
    ...faq.map(
      ([q, a]) =>
        `<details><summary>${escapeHtml(q)}</summary><p>${a}</p></details>`,
    ),
    "</div></section>",
    "</main>",
    `<footer class="wrap foot"><span>Golpo means “story” in Bengali. MIT licence.</span><span><a href="${docs("README.html")}">Docs</a><a href="${GITHUB_URL}">GitHub</a></span></footer>`,
  ].join("\n");

  const style = `\n${CSS}\n`;
  const script = `\n${SCRIPT}\n`;
  const csp = [
    "default-src 'none'",
    "img-src 'self' data:",
    "font-src 'self'",
    `style-src 'sha256-${sha256Base64(style)}'`,
    `script-src 'sha256-${sha256Base64(script)}'`,
    "base-uri 'none'",
    "form-action 'none'",
  ].join("; ");

  return [
    "<!doctype html>",
    '<html lang="en">',
    "<head>",
    '<meta charset="utf-8">',
    '<meta name="viewport" content="width=device-width, initial-scale=1">',
    `<meta http-equiv="Content-Security-Policy" content="${csp}">`,
    "<title>Golpo: an open source audiobook player with the text beside it</title>",
    '<meta name="description" content="Golpo is an open source audiobook player for Android and iPhone. It plays the books you already have and keeps the text beside them.">',
    `<link rel="icon" type="image/svg+xml" href="${escapeHtml(ICON_HREF)}">`,
    `<style>${style}</style>`,
    `<script>${script}</script>`,
    "</head>",
    "<body>",
    body,
    "</body>",
    "</html>",
    "",
  ].join("\n");
}
