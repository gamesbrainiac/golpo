import {
  copyFileSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { addressesOf, checkSite } from "../src/docs/check-site.js";
import {
  LANDING_CONTRAST_PAIRS,
  LANDING_PICTURE_NAMES,
} from "../src/docs/landing.js";
import { buildDocs, landingSourcesFor, listPages } from "../src/docs/site.js";
import { htmlNameOf } from "../src/docs/paths.js";
import { scanText } from "../scripts/public-text.mjs";

// The landing page (index.html) of the project site, built by `make docs-site` from the approved mockup. These tests
// build the real site once and each plants one failure in a copy of it.
const here = dirname(fileURLToPath(import.meta.url));
const repo = resolve(here, "../../..");
const docs = join(repo, "docs/plugins");
const sources = landingSourcesFor(repo);

let scratch: string;
let pristine: string;
let withoutLanding: string;
let site: string;

function filesUnder(dir: string, prefix = ""): string[] {
  return readdirSync(dir, { withFileTypes: true })
    .flatMap((e) =>
      e.isDirectory()
        ? filesUnder(join(dir, e.name), `${prefix}${e.name}/`)
        : [`${prefix}${e.name}`],
    )
    .sort();
}

function copyTree(from: string, to: string): void {
  for (const file of filesUnder(from)) {
    mkdirSync(dirname(join(to, file)), { recursive: true });
    copyFileSync(join(from, file), join(to, file));
  }
}

beforeAll(() => {
  scratch = mkdtempSync(join(tmpdir(), "golpo-landing-test-"));
  pristine = join(scratch, "pristine");
  withoutLanding = join(scratch, "plain");
  expect(
    buildDocs({ docsDir: docs, outDir: pristine, landing: sources })
      .diagnostics,
  ).toEqual([]);
  writeFileSync(join(pristine, ".nojekyll"), "");
  expect(
    buildDocs({ docsDir: docs, outDir: withoutLanding }).diagnostics,
  ).toEqual([]);
});

afterAll(() => rmSync(scratch, { recursive: true, force: true }));

beforeEach(() => {
  site = join(scratch, "site");
  rmSync(site, { recursive: true, force: true });
  copyTree(pristine, site);
});

const landing = (): string => readFileSync(join(site, "index.html"), "utf8");
const setLanding = (html: string): void =>
  writeFileSync(join(site, "index.html"), html);
const problems = (): string[] => [
  ...checkSite(site, docs, (n, t) => scanText(n, t)).problems,
];
const landingProblems = (): string[] =>
  problems().filter((p) => p.startsWith("index.html:"));

describe("the landing page", () => {
  it("is written as index.html and passes the site check", () => {
    const html = landing();
    expect(html).toContain("<h1>Hear the story. Read the page it’s on.</h1>");
    expect(problems()).toEqual([]);
  });

  it("keeps every docs address; the docs start page stays at README.html", () => {
    const expected = listPages(docs).map(htmlNameOf);
    for (const page of expected)
      expect(existsSync(join(site, page)), page).toBe(true);
    // The docs-only build (the docs inside the SDK package) has the same pages; the landing build adds only index.html
    // and the landing's own files.
    const plain = filesUnder(withoutLanding).filter((f) => f !== "index.html");
    const full = filesUnder(site).filter(
      (f) =>
        f !== "index.html" && f !== ".nojekyll" && !f.startsWith("landing/"),
    );
    expect(full).toEqual(plain);
    expect(readFileSync(join(site, "README.html"), "utf8")).toContain(
      "<title>Plugin author docs | Golpo plugin docs</title>",
    );
    // Without a landing page index.html is still a copy of the docs start page.
    expect(readFileSync(join(withoutLanding, "index.html"), "utf8")).toContain(
      "<title>Plugin author docs | Golpo plugin docs</title>",
    );
  });

  it("leads from the docs logo to the docs start and offers a way to the landing page", () => {
    const nested = readFileSync(join(site, "guides/search.html"), "utf8");
    expect(nested).toContain('<a class="brand" href="../README.html">');
    expect(nested).toContain('<a class="site-link" href="../index.html">');
    const start = readFileSync(join(site, "README.html"), "utf8");
    expect(start).toContain('<a class="brand" href="README.html">');
    expect(start).toContain('<a class="site-link" href="index.html">');
  });

  it("sends its Docs buttons to README.html with relative links", () => {
    const hrefs = addressesOf(landing()).map((a) => a.value);
    expect(
      hrefs.filter((h) => h === "README.html").length,
    ).toBeGreaterThanOrEqual(3);
    expect(hrefs.filter((h) => h.includes("nafiulis.me"))).toEqual([]);
  });

  it("loads nothing from outside", () => {
    const html = landing();
    // Only links lead out; every other address is inside the site (or the page's own tab icon).
    for (const tag of html.matchAll(/<(?!a\b)([a-z][a-z0-9-]*)\b[^>]*>/gi)) {
      for (const a of addressesOf(tag[0])) {
        expect(a.value, tag[0].slice(0, 80)).not.toMatch(
          /^(?:https?:|\/\/|\/)/i,
        );
      }
    }
    expect(html).not.toMatch(/url\(\s*["']?(?:https?:|\/\/)/i);
    expect(html).not.toMatch(/@import/i);
    expect(html).not.toMatch(/fonts\.googleapis|fonts\.gstatic/);
    expect(html).toContain("default-src 'none'");
    expect(html).not.toContain("unsafe-inline");
    expect(html).toMatch(/<script>[\s\S]*<\/script>/);
    expect(html.match(/<script\b/g)).toHaveLength(1);
  });

  it("serves its fonts itself, with their licences", () => {
    const files = filesUnder(site);
    for (const f of ["Sora.ttf", "Inter.ttf", "Sora-OFL.txt", "Inter-OFL.txt"])
      expect(files).toContain(`landing/fonts/${f}`);
    expect(landing()).toContain('url("landing/fonts/Sora.ttf")');
  });

  it("shows only pictures that exist and are the golden pictures", () => {
    const found = [...landing().matchAll(/<img [^>]*\bsrc="([^"]+)"/g)].map(
      (m) => m[1] ?? "",
    );
    expect(found.length).toBeGreaterThan(20);
    const used = new Set<string>();
    for (const src of found) {
      expect(src.startsWith("landing/pictures/"), src).toBe(true);
      const name = src.split("/").at(-1) ?? "";
      expect(existsSync(join(site, src)), src).toBe(true);
      expect(
        readFileSync(join(site, src)).equals(
          readFileSync(join(sources.picturesDir, name)),
        ),
        `${src} is not the golden picture`,
      ).toBe(true);
      used.add(name.replace(/\.png$/, ""));
    }
    for (const name of LANDING_PICTURE_NAMES)
      expect(used.has(name), name).toBe(true);
  });

  it("gives every image alt text, size and lazy loading below the fold", () => {
    const imgs = [...landing().matchAll(/<img [^>]*>/g)].map((m) => m[0]);
    for (const tag of imgs) {
      expect(tag).toMatch(/ alt="[^"]{8,}"/);
      expect(tag).toMatch(/ width="\d+" height="\d+"/);
    }
    expect(imgs.filter((t) => !t.includes('loading="lazy"'))).toHaveLength(2);
  });

  it("has none of the mockup tool's syntax", () => {
    const html = landing();
    for (const left of [
      "<x-dc",
      "<helmet",
      "<sc-if",
      "{{",
      "}}",
      "support.js",
      "_blob/",
      "hint-placeholder",
      "text/x-dc",
    ])
      expect(html, left).not.toContain(left);
  });

  it("uses classes, not repeated inline styles", () => {
    expect(landing()).not.toMatch(/\sstyle=/);
    expect(landing()).not.toMatch(/\sonclick=/i);
  });

  it("says nothing that is not true yet, and none of the words kept out", () => {
    const text = landing().replace(
      /<style>[\s\S]*?<\/style>|<script>[\s\S]*?<\/script>/g,
      " ",
    );
    expect(text).toContain("There’s no download yet.");
    expect(text).toContain("Android 13 or later");
    expect(text).toContain("Golpo asks you once before it starts");
    expect(text).not.toContain("off until you switch it on");
    // The summaries: who makes them, that it asks, and that they can be wrong.
    expect(text).toContain("an AI server of your own");
    expect(text).toContain("an AI company with your own key");
    expect(text).toContain("Golpo never switches by itself");
    expect(text).toContain("It needs an https address");
    expect(text).toContain("they can be wrong");
    expect(text).toContain("Nothing goes out until you agree");
    for (const word of [
      /Mock Store/i,
      /Example Author/i,
      /mockstore/i,
      /\.test\b/,
      /torrent/i,
      /debrid/i,
      /TorBox/i,
      /Premiumize/i,
      /chromecast/i,
      /\bcast(?:ing)?\b/i,
      /Gutenberg/i,
      // Waits for a release of Golpo Open that offers it (docs/publishing-the-docs-site.md).
      /Audnexus/i,
      /\bREF-\d/,
    ])
      expect(text, String(word)).not.toMatch(word);
    expect(text).toContain("LibriVox");
    expect(text).toContain("Open Library");
  });

  it("has text colours of at least 4.5 to 1", () => {
    const lum = (hex: string): number => {
      const [r = 0, g = 0, b = 0] = [1, 3, 5].map((i) => {
        const c = parseInt(hex.slice(i, i + 2), 16) / 255;
        return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
      });
      return 0.2126 * r + 0.7152 * g + 0.0722 * b;
    };
    for (const { name, fg, bg } of LANDING_CONTRAST_PAIRS) {
      const [a, b] = [lum(fg), lum(bg)].sort((x, y) => y - x);
      expect(
        ((a ?? 0) + 0.05) / ((b ?? 0) + 0.05),
        name,
      ).toBeGreaterThanOrEqual(4.5);
    }
    // The colours in the list are the ones the page really sets.
    const css = landing();
    for (const { fg, bg } of LANDING_CONTRAST_PAIRS) {
      expect(css).toContain(fg);
      expect(css).toContain(bg);
    }
  });

  it("works without JavaScript: galleries scroll by keyboard, the switch shows both pages, questions are details", () => {
    const html = landing();
    expect([...html.matchAll(/<ul class="gallery"[^>]*>/g)]).toHaveLength(4);
    for (const g of html.matchAll(/<ul class="gallery"[^>]*>/g))
      expect(g[0]).toMatch(
        /tabindex="0"[^>]*aria-label="[^"]+"|aria-label="[^"]+"[^>]*tabindex="0"/,
      );
    // Buttons and the switch exist only once the script marked the page.
    expect(html).toContain(".gal-buttons { display: none;");
    expect(html).toContain(".js .switch { display: inline-flex; }");
    expect(html).toContain(".js .pane-label { display: none; }");
    expect(html).toContain('id="pane-text"');
    expect(html).toContain('id="pane-cover"');
    expect(html.match(/<details>/g)).toHaveLength(6);
    expect(html).toContain("prefers-reduced-motion: reduce");
    expect(html).toContain(":focus-visible");
  });
});

describe("the check of the landing page", () => {
  it("fails on canvas syntax", () => {
    setLanding(
      landing().replace("<main", '<sc-if value="{{ x }}"></sc-if><main'),
    );
    expect(landingProblems().some((p) => p.includes("canvas syntax"))).toBe(
      true,
    );
  });

  it("fails on an image without alt text or size, and on too many eager images", () => {
    setLanding(
      landing().replace(
        /<img (src="landing\/pictures\/search\.png") width="\d+" height="\d+" alt="[^"]*" loading="lazy" decoding="async">/,
        "<img $1>",
      ),
    );
    const found = landingProblems();
    expect(found.some((p) => p.includes("no alt text"))).toBe(true);
    expect(found.some((p) => p.includes("no width and height"))).toBe(true);
    expect(found.some((p) => p.includes("load at once"))).toBe(true);
  });

  it("fails on a picture that is not the golden picture, or is missing", () => {
    writeFileSync(join(site, "landing/pictures/sleep.png"), "not the picture");
    rmSync(join(site, "landing/pictures/search.png"));
    const found = problems();
    expect(
      found.some((p) => p.includes("landing/pictures/sleep.png: differs")),
    ).toBe(true);
    expect(
      found.some((p) =>
        p.includes(
          "landing/pictures/search.png: file of the landing page missing",
        ),
      ),
    ).toBe(true);
  });

  it("fails on a script that the policy does not name, an external script and an event attribute", () => {
    setLanding(
      landing()
        .replace(
          "</body>",
          '<script>alert(1)</script><script src="x.js"></script></body>',
        )
        .replace('<a class="skip"', '<a onclick="x()" class="skip"'),
    );
    const found = landingProblems();
    expect(found.some((p) => p.includes("<script> is not named by hash"))).toBe(
      true,
    );
    expect(found.some((p) => p.includes("<script src> loads a file"))).toBe(
      true,
    );
    expect(found.some((p) => p.includes("event attribute"))).toBe(true);
  });

  it("fails on a style attribute, an outside stylesheet, an outside font and a weaker policy", () => {
    setLanding(
      landing()
        .replace('<main id="main">', '<main id="main" style="color:red">')
        .replace(
          "</head>",
          '<link rel="stylesheet" href="https://example.org/a.css"></head>',
        )
        .replace("font-src 'self'", "font-src 'self' https://fonts.gstatic.com")
        .replace("default-src 'none'", "default-src 'self'"),
    );
    const found = landingProblems();
    expect(found.some((p) => p.includes("style attribute"))).toBe(true);
    expect(found.some((p) => p.includes("loads from outside the site"))).toBe(
      true,
    );
    expect(
      found.some((p) => p.includes('allows "https://fonts.gstatic.com"')),
    ).toBe(true);
    expect(found.some((p) => p.includes("default-src 'none'"))).toBe(true);
  });

  it("fails on a font that the style names but the site lacks", () => {
    rmSync(join(site, "landing/fonts/Sora.ttf"));
    expect(problems().some((p) => p.includes("landing/fonts/Sora.ttf"))).toBe(
      true,
    );
  });

  it("fails when a gallery cannot be reached by keyboard", () => {
    setLanding(landing().replace('id="hl" tabindex="0"', 'id="hl"'));
    expect(
      landingProblems().some((p) => p.includes("a gallery needs tabindex")),
    ).toBe(true);
  });

  it("fails without a policy, and when the page has two h1", () => {
    setLanding(
      landing()
        .replace(/<meta http-equiv="Content-Security-Policy"[^>]*>/, "")
        .replace("<main", "<h1>second</h1><main"),
    );
    const found = landingProblems();
    expect(found.some((p) => p.includes("no Content-Security-Policy"))).toBe(
      true,
    );
    expect(found.some((p) => p.includes("exactly one h1"))).toBe(true);
  });
});
