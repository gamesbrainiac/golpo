// The check over the BUILT docs site (`npm run check:docs-site`, `make docs-site`): the folder that is published to
// GitHub Pages under the `/golpo/` path. Source checks (`check-links.ts`) look at the Markdown; this one looks at what
// is actually served.
//
// 1. File set: every file in the output is `.nojekyll`, `index.html`, the HTML of a page of `docs/plugins/`, or an
//    asset that is a file of `docs/plugins/` (same path, same bytes). Anything else, such as a page from the rest of
//    `docs/`, fails. Every page must be present.
// 2. Links: every `href`, `src`, `poster`, `action` and `srcset` address either is external (`https:`, `http:`,
//    `mailto:`), is the site's own embedded tab icon (`ICON_HREF`, that exact text), or is relative and resolves to a file inside the output; a `#anchor` is the id of an element of the
//    target page. An address that starts with `/` (it would leave `/golpo/`), a `file:` address or any other
//    scheme fails.
// 3. Leaks: text with an absolute local path (`/Users/...`, `/home/...`, `C:\Users\...`) or a `file://` address fails.
// 4. Internal text: the caller passes a scanner (scripts/public-text.mjs holds the rules), and what it finds fails.
import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import { join, posix, relative, resolve } from "node:path";
import { ICON_HREF } from "./logo.js";
import { isInside, toPosix, htmlNameOf } from "./paths.js";
import { listPages } from "./site.js";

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

  // 1. The file set.
  for (const name of [...names].sort()) {
    const path = join(out, name);
    bytes += statSync(path).size;
    if (name === ".nojekyll" || name === "index.html" || pageHtml.has(name))
      continue;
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

  // The landing page BODY links to every other page, so a reader can start from it.
  if (names.has("index.html")) {
    const linked = new Set<string>();
    const landing = textOf("index.html");
    // The page body only: the navigation lists every page on every page and would hide a missing link.
    for (const { value } of addressesOf(
      landing.slice(landing.indexOf("<main")),
    )) {
      const path = value.split("#")[0] ?? "";
      if (path !== "" && !SCHEME.test(path)) linked.add(posix.normalize(path));
    }
    for (const page of [...pageHtml].sort()) {
      if (page !== "README.html" && !linked.has(page))
        problems.push(`index.html: the landing page does not link to ${page}`);
    }
  }
  return {
    files: names.size,
    pages: pageHtml.size,
    links,
    bytes,
    problems,
  };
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
