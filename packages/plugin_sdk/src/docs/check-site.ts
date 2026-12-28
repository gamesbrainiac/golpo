// The check over the BUILT docs site (`npm run check:docs-site`, `make docs-site`): the folder that is published to
// GitHub Pages under the `/golpo/` path. Source checks (`check-links.ts`) look at the Markdown; this one looks at what
// is actually served.
//
// 1. File set: every file in the output is `.nojekyll`, `index.html` (the landing page), the HTML of a page of
//    `docs/plugins/`, an asset that is a file of `docs/plugins/` (same path, same bytes), or a file of the landing page:
//    a picture under `landing/pictures/` that is the golden picture of `app/test/landing/goldens/` (same bytes), a font
//    under `landing/fonts/` that is the file of `app/assets/fonts/`. Anything else, such as a page from the rest of
//    `docs/`, fails. Every page and every landing file must be present.
// 2. Links: every `href`, `src`, `poster`, `action` and `srcset` address either is external (`https:`, `http:`,
//    `mailto:`), is the site's own embedded tab icon (`ICON_HREF`, that exact text), or is relative and resolves to a file inside the output; a `#anchor` is the id of an element of the
//    target page. An address that starts with `/` (it would leave `/golpo/`), a `file:` address or any other
//    scheme fails.
// 3. Leaks: text with an absolute local path (`/Users/...`, `/home/...`, `C:\Users\...`) or a `file://` address fails.
// 4. Internal text: the caller passes a scanner (scripts/public-text.mjs holds the rules), and what it finds fails.
// 5. The landing page (index.html) on top of 2 to 4: no canvas syntax of the mockup tool, one h1, a Content-Security-
//    Policy that allows nothing from outside and names every inline script and style by hash, no event attribute and no
//    style attribute (the policy would block it), nothing but links (`<a href>`) leading outside, every image with alt
//    text, width and height and lazy loading after the first two, every CSS `url()` inside the site.
import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import { join, posix, relative, resolve } from "node:path";
import { ICON_HREF } from "./logo.js";
import { isInside, toPosix, htmlNameOf } from "./paths.js";
import { listPages, landingSourcesFor } from "./site.js";
import { createHash } from "node:crypto";
import {
  LANDING_FONTS_DIR,
  LANDING_FONT_FILES,
  LANDING_PICTURES_DIR,
  LANDING_PICTURE_NAMES,
} from "./landing.js";

export interface SiteReport {
  readonly files: number;
  readonly pages: number;
  readonly links: number;
  readonly bytes: number;
  readonly problems: readonly string[];
}

/** Finds text that may not be public in one file of the site; returns one message for each problem. */
export type TextScanner = (name: string, text: string) => readonly string[];

const ATTRIBUTE =
  /\b(href|src|poster|action|srcset)\s*=\s*(?:"([^"]*)"|'([^']*)')/gi;
const ID_ATTRIBUTE = /\b(?:id|name)\s*=\s*"([^"]*)"/gi;
const SAFE_SCHEME = /^(?:https?|mailto):/i;
const SCHEME = /^[a-z][a-z0-9+.-]*:/i;
const LOCAL_PATH =
  /(?:file:\/\/|(?<![\w.-])\/(?:Users|home|private|var\/folders|root)\/[\w.-]|\b[A-Za-z]:\\(?:Users|Documents and Settings)\\)/;

function decodeEntities(text: string): string {
  return text
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&amp;/g, "&");
}

function safeDecode(path: string): string {
  try {
    return decodeURIComponent(path);
  } catch {
    return path;
  }
}

function filesUnder(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true })
    .flatMap((entry) => {
      const path = join(dir, entry.name);
      return entry.isDirectory() ? filesUnder(path) : [path];
    })
    .sort();
}

/** The addresses of one HTML document, with the line each is on. */
export function addressesOf(html: string): { line: number; value: string }[] {
  const found: { line: number; value: string }[] = [];
  html.split("\n").forEach((text, index) => {
    for (const match of text.matchAll(ATTRIBUTE)) {
      const raw = decodeEntities(match[2] ?? match[3] ?? "");
      const values =
        match[1]?.toLowerCase() === "srcset"
          ? raw.split(",").map((part) => part.trim().split(/\s+/)[0] ?? "")
          : [raw];
      for (const value of values) found.push({ line: index + 1, value });
    }
  });
  return found;
}

function idsOf(html: string): Set<string> {
  return new Set(
    [...html.matchAll(ID_ATTRIBUTE)].map((match) =>
      decodeEntities(match[1] ?? ""),
    ),
  );
}

/** Checks the built site in `outDir` against the source pages in `docsDir`, and its text with `scanText`. */
export function checkSite(
  outDir: string,
  docsDir: string,
  scanText: TextScanner = () => [],
): SiteReport {
  const out = resolve(outDir);
  const docs = resolve(docsDir);
  const problems: string[] = [];
  if (!existsSync(out) || !statSync(out).isDirectory()) {
    return {
      files: 0,
      pages: 0,
      links: 0,
      bytes: 0,
      problems: [`site folder not found: ${out}`],
    };
  }

  const all = filesUnder(out);
  const names = new Set(all.map((path) => toPosix(relative(out, path))));
  const pageHtml = new Set(listPages(docs).map(htmlNameOf));
  let bytes = 0;
  // The landing page's files: where each comes from.
  const landing = landingSourcesFor(resolve(docs, "..", ".."));
  const landingFiles = new Map<string, string>([
    ...LANDING_PICTURE_NAMES.map((n): [string, string] => [
      `${LANDING_PICTURES_DIR}/${n}.png`,
      join(landing.picturesDir, `${n}.png`),
    ]),
    ...LANDING_FONT_FILES.map((f): [string, string] => [
      `${LANDING_FONTS_DIR}/${f}`,
      join(landing.fontsDir, f),
    ]),
  ]);

  // 1. The file set.
  for (const name of [...names].sort()) {
    const path = join(out, name);
    bytes += statSync(path).size;
    if (name === ".nojekyll" || name === "index.html" || pageHtml.has(name))
      continue;
    const landingSource = landingFiles.get(name);
    if (landingSource !== undefined) {
      if (!existsSync(landingSource))
        problems.push(
          `${name}: its source ${toPosix(relative(resolve(docs, "..", ".."), landingSource))} is missing`,
        );
      else if (!readFileSync(landingSource).equals(readFileSync(path)))
        problems.push(
          `${name}: differs from ${toPosix(relative(resolve(docs, "..", ".."), landingSource))}`,
        );
      continue;
    }
    const source = join(docs, name);
    if (
      isInside(docs, source) &&
      existsSync(source) &&
      statSync(source).isFile() &&
      !name.endsWith(".md")
    ) {
      if (!readFileSync(source).equals(readFileSync(path)))
        problems.push(`${name}: differs from docs/plugins/${name}`);
      continue;
    }
    problems.push(
      `${name}: not a page or asset of docs/plugins/, it must not be in the site`,
    );
  }
  if (!names.has(".nojekyll"))
    problems.push(
      ".nojekyll: missing (GitHub Pages would run Jekyll over the site)",
    );
  if (!names.has("index.html")) problems.push("index.html: missing");
  for (const name of [...landingFiles.keys()].sort())
    if (!names.has(name))
      problems.push(`${name}: file of the landing page missing from the site`);
  for (const page of [...pageHtml].sort())
    if (!names.has(page))
      problems.push(`${page}: page of docs/plugins/ missing from the site`);

  // 2 to 4. Per HTML file.
  const htmlNames = [...names].filter((name) => name.endsWith(".html")).sort();
  const htmlCache = new Map<string, string>();
  const textOf = (name: string): string => {
    let text = htmlCache.get(name);
    if (text === undefined) {
      text = readFileSync(join(out, name), "utf8");
      htmlCache.set(name, text);
    }
    return text;
  };
  const idCache = new Map<string, Set<string>>();
  const targetIds = (name: string): Set<string> => {
    let ids = idCache.get(name);
    if (ids === undefined) {
      ids = idsOf(textOf(name));
      idCache.set(name, ids);
    }
    return ids;
  };

  let links = 0;
  for (const name of htmlNames) {
    const html = textOf(name);
    html.split("\n").forEach((text, index) => {
      if (LOCAL_PATH.test(text))
        problems.push(
          `${name}:${index + 1}: internal text leaks a local path or file:// address: ${excerpt(text, LOCAL_PATH)}`,
        );
    });
    problems.push(...scanText(name, html));
    for (const { line, value } of addressesOf(html)) {
      if (value === "") continue;
      links++;
      const where = `${name}:${line}: link "${value}"`;
      if (SAFE_SCHEME.test(value) || value === ICON_HREF) continue;
      if (value.startsWith("/")) {
        problems.push(
          `${where} starts with "/" and would leave the /golpo/ path`,
        );
        continue;
      }
      if (SCHEME.test(value)) {
        problems.push(
          `${where} uses a scheme the published site must not link to`,
        );
        continue;
      }
      const hash = value.indexOf("#");
      const pathPart = safeDecode(
        (hash < 0 ? value : value.slice(0, hash)).split("?")[0] ?? "",
      );
      const fragment = hash < 0 ? "" : safeDecode(value.slice(hash + 1));
      let target =
        pathPart === ""
          ? name
          : posix.normalize(posix.join(posix.dirname(name), pathPart));
      if (target === ".." || target.startsWith("../")) {
        problems.push(`${where} leaves the site folder`);
        continue;
      }
      if (target.endsWith("/") || target === ".")
        target = posix.join(target, "index.html");
      if (!names.has(target)) {
        problems.push(`${where} does not resolve to a file in the site`);
        continue;
      }
      if (
        fragment !== "" &&
        target.endsWith(".html") &&
        !targetIds(target).has(fragment)
      ) {
        problems.push(`${where} has no anchor "#${fragment}" in ${target}`);
      }
    }
  }

  // The docs start page (README.html) BODY links to every other page, so a reader can start from it.
  if (names.has("README.html")) {
    const linked = new Set<string>();
    const start = textOf("README.html");
    // The page body only: the navigation lists every page on every page and would hide a missing link.
    for (const { value } of addressesOf(start.slice(start.indexOf("<main")))) {
      const path = value.split("#")[0] ?? "";
      if (path !== "" && !SCHEME.test(path)) linked.add(posix.normalize(path));
    }
    for (const page of [...pageHtml].sort()) {
      if (page !== "README.html" && !linked.has(page))
        problems.push(
          `README.html: the docs start page does not link to ${page}`,
        );
    }
  }
  // The landing page.
  if (names.has("index.html")) {
    problems.push(...checkLanding(textOf("index.html"), names));
  }
  return {
    files: names.size,
    pages: pageHtml.size,
    links,
    bytes,
    problems,
  };
}

/** Mockup-tool syntax that must never reach the real page. */
const CANVAS_SYNTAX =
  /<x-dc\b|<helmet\b|<sc-if\b|\{\{|\}\}|support\.js|hint-placeholder|data-dc-|text\/x-dc|_blob\//;

function sha256Base64(text: string): string {
  return createHash("sha256").update(text).digest("base64");
}

/** The problems of the landing page `html`; `names` are the files of the site. */
export function checkLanding(
  html: string,
  names: ReadonlySet<string>,
): string[] {
  const out: string[] = [];
  const fail = (message: string): void => {
    out.push(`index.html: ${message}`);
  };
  const canvas = CANVAS_SYNTAX.exec(html);
  if (canvas)
    fail(`canvas syntax of the mockup tool is left in: "${canvas[0]}"`);
  if (!/<html lang="[a-z-]+"/.test(html)) fail("the html element has no lang");
  if (!/<meta name="viewport"/.test(html)) fail("no viewport meta");
  if (!/<title>[^<]+<\/title>/.test(html)) fail("no title");
  const h1 = html.match(/<h1\b/g)?.length ?? 0;
  if (h1 !== 1) fail(`needs exactly one h1, has ${h1}`);

  // Content-Security-Policy.
  const cspTag =
    /<meta http-equiv="Content-Security-Policy" content="([^"]*)">/.exec(html);
  const directives = new Map<string, string[]>();
  if (!cspTag) fail("no Content-Security-Policy meta");
  else {
    for (const part of decodeEntities(cspTag[1] ?? "").split(";")) {
      const [name, ...values] = part.trim().split(/\s+/);
      if (name) directives.set(name, values);
    }
    if (directives.get("default-src")?.join(" ") !== "'none'")
      fail("the policy must start from default-src 'none'");
    for (const [name, values] of directives)
      for (const value of values) {
        if (
          /^'unsafe-/.test(value) ||
          value === "*" ||
          /^(?:https?:|wss?:)/i.test(value)
        )
          fail(`the policy allows "${value}" in ${name}`);
        if (
          (name === "script-src" || name === "style-src") &&
          !/^'sha256-[A-Za-z0-9+/]+={0,2}'$/.test(value)
        )
          fail(`${name} may only name hashes, not "${value}"`);
      }
  }
  // Inline scripts and styles: each by hash. No external script or stylesheet.
  for (const [tag, directive] of [
    ["script", "script-src"],
    ["style", "style-src"],
  ] as const) {
    const re = new RegExp(`<${tag}\\b([^>]*)>([\\s\\S]*?)</${tag}>`, "gi");
    for (const match of html.matchAll(re)) {
      if (/\bsrc\s*=/i.test(match[1] ?? ""))
        fail(`<${tag} src> loads a file; the page ships its ${tag} inline`);
      const hash = `'sha256-${sha256Base64(match[2] ?? "")}'`;
      if (!(directives.get(directive) ?? []).includes(hash))
        fail(
          `an inline <${tag}> is not named by hash in ${directive} (${hash})`,
        );
      if (tag === "style") {
        const css = match[2] ?? "";
        if (/@import/i.test(css)) fail("the style has an @import");
        for (const url of css.matchAll(
          /url\(\s*(?:"([^"]*)"|'([^']*)'|([^)]*))\s*\)/gi,
        )) {
          const value = (url[1] ?? url[2] ?? url[3] ?? "").trim();
          if (
            SCHEME.test(value) ||
            value.startsWith("/") ||
            value.startsWith("//")
          )
            fail(`the style loads "${value}" from outside the site`);
          else if (!names.has(posix.normalize(value)))
            fail(
              `the style's url("${value}") does not resolve to a file in the site`,
            );
        }
      }
    }
  }
  // Tags: events, style attributes, outside loads, embeds, images.
  let eager = 0;
  let images = 0;
  for (const tag of html.matchAll(/<([a-z][a-z0-9-]*)\b([^>]*)>/gi)) {
    const name = (tag[1] ?? "").toLowerCase();
    const attrs = tag[2] ?? "";
    if (/\son[a-z]+\s*=/i.test(` ${attrs}`))
      fail(
        `<${name}> has an event attribute; the policy forbids inline handlers`,
      );
    if (/\sstyle\s*=/i.test(` ${attrs}`))
      fail(
        `<${name}> has a style attribute; the policy forbids it, use a class`,
      );
    if (["iframe", "object", "embed", "form", "base", "frame"].includes(name))
      fail(`<${name}> is not allowed on the landing page`);
    if (name === "meta" && /http-equiv="refresh"/i.test(attrs))
      fail("a meta refresh is not allowed");
    if (name !== "a")
      for (const attr of attrs.matchAll(
        /\b(href|src|srcset|poster|action)\s*=\s*(?:"([^"]*)"|'([^']*)')/gi,
      )) {
        const value = decodeEntities(attr[2] ?? attr[3] ?? "");
        if (
          value !== ICON_HREF &&
          (SCHEME.test(value) || value.startsWith("/"))
        )
          fail(
            `<${name} ${attr[1] ?? ""}="${value.slice(0, 60)}"> loads from outside the site; only links may lead out`,
          );
      }
    if (name === "img") {
      images++;
      const alt = /\salt="([^"]*)"/.exec(attrs);
      if (!alt || (alt[1] ?? "").trim() === "")
        fail(`image ${images} has no alt text`);
      if (!/\swidth="\d+"/.test(attrs) || !/\sheight="\d+"/.test(attrs))
        fail(`image ${images} has no width and height`);
      const src = /\ssrc="([^"]*)"/.exec(attrs)?.[1] ?? "";
      if (!src.startsWith(`${LANDING_PICTURES_DIR}/`) || !names.has(src))
        fail(
          `image ${images} (${src}) is not a picture of ${LANDING_PICTURES_DIR}/ in the site`,
        );
      if (!/\sloading="lazy"/.test(attrs)) eager++;
    }
  }
  if (images === 0) fail("the page shows no picture");
  if (eager > 2)
    fail(
      `${eager} images load at once; only the first two may, the rest need loading="lazy"`,
    );
  // Galleries are reachable by keyboard.
  for (const gallery of html.matchAll(/<ul class="gallery"([^>]*)>/g))
    if (
      !/tabindex="0"/.test(gallery[1] ?? "") ||
      !/aria-label="[^"]+"/.test(gallery[1] ?? "")
    )
      fail(
        'a gallery needs tabindex="0" and an aria-label so the keyboard reaches it',
      );
  return out;
}

function excerpt(text: string, pattern: RegExp): string {
  const at = text.search(pattern);
  const start = Math.max(0, at - 30);
  return text.slice(start, start + 90).trim();
}

const USAGE = `usage: npm run check:docs-site -- [--site <built site folder>] [--docs <docs/plugins folder>]

Checks the built plugin docs site (default folder: build/docs-site at the repository root): only pages and assets of
docs/plugins/, every relative link, anchor, style, script and image resolves inside it, no link starts with "/", no
local path or file:// address in the text, no internal ids or references. Exit codes: 0 ok, 1 problems, 2 bad
arguments.`;

type Write = (text: string) => void;

export function runCheckSiteCli(
  argv: readonly string[],
  defaults: {
    readonly docs: string;
    readonly site: string;
    readonly scanText?: TextScanner;
  },
  stdout: Write = (text) => process.stdout.write(text),
  stderr: Write = (text) => process.stderr.write(text),
): number {
  let docs = defaults.docs;
  let site = defaults.site;
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i] ?? "";
    if (arg === "--help" || arg === "-h") {
      stdout(`${USAGE}\n`);
      return 0;
    }
    const match = /^--(docs|site)(?:=(.*))?$/.exec(arg);
    if (!match) {
      stderr(`unknown argument: ${arg}\n${USAGE}\n`);
      return 2;
    }
    const value = match[2] ?? argv[++i];
    if (value === undefined || value === "") {
      stderr(`--${match[1] ?? ""} needs a folder\n`);
      return 2;
    }
    if (match[1] === "docs") docs = resolve(value);
    else site = resolve(value);
  }
  const report = checkSite(site, docs, defaults.scanText);
  if (report.problems.length > 0) {
    stderr(`${report.problems.join("\n")}\n`);
    stderr(`docs site check failed: ${report.problems.length} problem(s)\n`);
    return 1;
  }
  stdout(
    `docs site: ${report.pages} pages, ${report.files} files, ${report.bytes} bytes, ${report.links} links all resolve, no internal text\n`,
  );
  return 0;
}
