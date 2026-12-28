import { escapeHtml } from "./escape.js";
import {
  copyFileSync,
  existsSync,
  mkdirSync,
  readFileSync,
  readdirSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { dirname, join, relative } from "node:path";
import { type Asset, renderBody } from "./markdown.js";
import { Diagnostics } from "./diagnostics.js";
import { type PageMeta, parseFrontMatter } from "./front-matter.js";
import { expandIncludes, splitLines } from "./includes.js";
import {
  type Layout,
  hrefFrom,
  htmlNameOf,
  layoutFor,
  toPosix,
} from "./paths.js";
import { type NavItem, renderDocument } from "./template.js";
import {
  LANDING_FONTS_DIR,
  LANDING_FONT_FILES,
  LANDING_PICTURES_DIR,
  LANDING_PICTURE_NAMES,
  type LandingSources,
  renderLanding,
} from "./landing.js";

export interface BuildOptions {
  /** The docs source folder, normally `docs/plugins`. */
  readonly docsDir: string;
  /** The output folder. Created only when the build has no errors. */
  readonly outDir: string;
  /**
   * Where the landing page's pictures and fonts are. When given, the build writes the landing page as `index.html`
   * and its files under `landing/` (the project site, `make docs-site`). When not, `index.html` is a copy of the docs
   * start page (the docs bundled into the SDK package). The start page is `README.html` either way.
   */
  readonly landing?: LandingSources | undefined;
}

/** The landing page's sources in a repository: the golden pictures and the bundled fonts. */
export function landingSourcesFor(repoRoot: string): LandingSources {
  return {
    picturesDir: join(repoRoot, "app", "test", "landing", "goldens"),
    fontsDir: join(repoRoot, "app", "assets", "fonts"),
  };
}

export interface BuildResult {
  readonly ok: boolean;
  /** Problems as `<page>:<line>: <message>`; empty when `ok`. */
  readonly diagnostics: readonly string[];
  /** The Markdown pages built, relative to the docs folder. */
  readonly pages: readonly string[];
}

/** Folders under the docs folder that hold no pages. Examples are complete plugins, included by path. */
const SKIPPED_DIRS = new Set(["examples", "node_modules"]);

/**
 * Pages at the top of the docs folder that are for the maintainers, not for plugin authors: the release runbook. They
 * are neither built, nor in the navigation, nor in the SDK package.
 */
const MAINTAINER_PAGES = new Set(["publishing-the-sdk.md"]);

/**
 * Every Markdown page under the docs folder, relative to it with posix separators, sorted. A file whose name starts
 * with `_` is a fragment for `<!-- include: -->`, not a page.
 */
export function listPages(docsDir: string): string[] {
  const pages: string[] = [];
  const walk = (dir: string): void => {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      const path = join(dir, entry.name);
      if (entry.isDirectory()) {
        if (!SKIPPED_DIRS.has(entry.name) && !entry.name.startsWith("."))
          walk(path);
      } else if (
        entry.isFile() &&
        entry.name.endsWith(".md") &&
        !entry.name.startsWith("_")
      ) {
        const page = toPosix(relative(docsDir, path));
        if (!MAINTAINER_PAGES.has(page)) pages.push(page);
      }
    }
  };
  walk(docsDir);
  return pages.sort();
}

/** The index page first, then the other pages in path order. */
/** The navigation: groups in reading order. A page that is in none of them stands under the last one. */
const NAV_GROUPS: readonly {
  readonly title: string;
  readonly pages: readonly string[];
}[] = [
  {
    title: "Start here",
    pages: [
      "README.md",
      "guides/getting-started.md",
      "guides/troubleshooting.md",
      "guides/glossary.md",
    ],
  },
  {
    title: "What a plugin can do",
    pages: [
      "search",
      "source",
      "account",
      "metadata",
      "texts",
      "progress-sync",
      "combined",
    ].map((n) => `guides/${n}.md`),
  },
  {
    title: "Before you publish",
    pages: ["guides/security.md", "guides/publishing.md"],
  },
  {
    title: "Reference",
    pages: ["manifest", "host-api", "entry-points", "errors", "limits"].map(
      (n) => `reference/${n}.md`,
    ),
  },
  { title: "About these docs", pages: ["STYLE.md", "LICENSE.md"] },
];

function navPlace(page: string): { group: number; index: number } {
  const group = NAV_GROUPS.findIndex((g) => g.pages.includes(page));
  if (group < 0)
    return { group: NAV_GROUPS.length - 1, index: Number.MAX_SAFE_INTEGER };
  return { group, index: NAV_GROUPS[group]?.pages.indexOf(page) ?? 0 };
}

function navOrder(a: string, b: string): number {
  const [x, y] = [navPlace(a), navPlace(b)];
  return x.group - y.group || x.index - y.index || (a < b ? -1 : a > b ? 1 : 0);
}

/**
 * Builds every Markdown page of the docs folder to HTML (the start page is `README.html`), and the landing page as
 * `index.html` when `options.landing` is given. Everything is
 * converted in memory first: when any page has a problem, nothing is written and the output folder is not created.
 */
export function buildDocs(options: BuildOptions): BuildResult {
  const layout: Layout = layoutFor(options.docsDir);
  const diag = new Diagnostics();
  try {
    if (!statSync(layout.docsDir).isDirectory())
      throw new Error("not a directory");
  } catch {
    return {
      ok: false,
      diagnostics: [`docs folder not found: ${layout.docsDir}`],
      pages: [],
    };
  }
  const pages = listPages(layout.docsDir);
  if (!pages.includes("README.md"))
    diag.add("README.md", 1, "the index page README.md is missing");

  const sources = new Map<
    string,
    { lines: string[]; meta: PageMeta | undefined }
  >();
  for (const page of pages) {
    const lines = splitLines(readFileSync(join(layout.docsDir, page), "utf8"));
    const parsed = parseFrontMatter(page, lines, diag);
    sources.set(page, { lines: parsed.lines, meta: parsed.meta });
  }
  const titled = pages
    .filter((page) => sources.get(page)?.meta !== undefined)
    .sort(navOrder);
  const nav = (current: string): NavItem[] =>
    titled.map((page) => ({
      label: sources.get(page)?.meta?.title ?? page,
      href: hrefFrom(current, htmlNameOf(page)),
      current: page === current,
      group: NAV_GROUPS[navPlace(page).group]?.title ?? "",
    }));

  // A link written as a file name ("getting-started.md") reads as the title of its page on the site.
  const titleOf = new Map(
    titled.map((page) => [
      page.split("/").at(-1),
      sources.get(page)?.meta?.title ?? page,
    ]),
  );
  const named = (body: string): string =>
    body.replace(
      />((?:[\w.-]+\/)*([\w-]+\.md))<\/a>/g,
      (all, _path: string, file: string) => {
        const title = titleOf.get(file);
        return title === undefined ? all : `>${escapeHtml(title)}</a>`;
      },
    );

  const html = new Map<string, string>();
  const assets = new Map<string, Asset>();
  for (const page of titled) {
    const source = sources.get(page);
    if (!source?.meta) continue;
    const abs = join(layout.docsDir, page);
    const lines = expandIncludes(
      { label: page, abs, lines: source.lines },
      layout,
      diag,
      [abs],
    );
    const body = renderBody(page, lines, layout, diag);
    for (const asset of body.assets) assets.set(asset.to, asset);
    html.set(
      htmlNameOf(page),
      renderDocument({
        title: source.meta.title,
        targets: source.meta.targets,
        nav: nav(page),
        body: named(body.html),
        home: page === "README.md",
        homeHref: hrefFrom(page, "README.html"),
        siteHref:
          options.landing === undefined
            ? undefined
            : hrefFrom(page, "index.html"),
      }),
    );
  }

  let landingHtml: string | undefined;
  if (options.landing !== undefined) {
    const need = [
      ...LANDING_PICTURE_NAMES.map((n) =>
        join(options.landing?.picturesDir ?? "", `${n}.png`),
      ),
      ...LANDING_FONT_FILES.map((f) =>
        join(options.landing?.fontsDir ?? "", f),
      ),
    ];
    const missing = need.filter((path) => !existsSync(path));
    for (const path of missing)
      diag.add(
        "index.html",
        1,
        `landing page file missing: ${toPosix(relative(layout.repoRoot, path))} (renew the pictures with make landing-shots)`,
      );
    if (missing.length === 0) landingHtml = renderLanding(options.landing);
  }

  if (diag.count > 0)
    return { ok: false, diagnostics: diag.messages, pages: [] };

  mkdirSync(options.outDir, { recursive: true });
  for (const [name, text] of [...html.entries()].sort(([a], [b]) =>
    a < b ? -1 : a > b ? 1 : 0,
  )) {
    const target = join(options.outDir, name);
    mkdirSync(dirname(target), { recursive: true });
    writeFileSync(target, text);
  }
  const start = html.get("README.html");
  if (options.landing === undefined && start !== undefined)
    writeFileSync(join(options.outDir, "index.html"), start);
  if (landingHtml !== undefined && options.landing !== undefined) {
    writeFileSync(join(options.outDir, "index.html"), landingHtml);
    for (const [dir, files, from] of [
      [
        LANDING_PICTURES_DIR,
        LANDING_PICTURE_NAMES.map((n) => `${n}.png`),
        options.landing.picturesDir,
      ],
      [LANDING_FONTS_DIR, LANDING_FONT_FILES, options.landing.fontsDir],
    ] as const) {
      mkdirSync(join(options.outDir, dir), { recursive: true });
      for (const file of files)
        copyFileSync(join(from, file), join(options.outDir, dir, file));
    }
  }
  for (const asset of [...assets.values()].sort((a, b) =>
    a.to < b.to ? -1 : a.to > b.to ? 1 : 0,
  )) {
    const target = join(options.outDir, asset.to);
    mkdirSync(dirname(target), { recursive: true });
    copyFileSync(asset.from, target);
  }
  return { ok: true, diagnostics: [], pages };
}

/**
 * Writes the Markdown of every page to `outDir`, with the include directives replaced by the files they name. Returns
 * the problems; when there is one, nothing is written.
 */
export function writeExpandedPages(
  docsDir: string,
  outDir: string,
): readonly string[] {
  const layout: Layout = layoutFor(docsDir);
  const diag = new Diagnostics();
  const texts = listPages(layout.docsDir).map((page) => {
    const abs = join(layout.docsDir, page);
    const lines = expandIncludes(
      { label: page, abs, lines: splitLines(readFileSync(abs, "utf8")) },
      layout,
      diag,
      [abs],
    );
    return { page, text: `${lines.map((line) => line.text).join("\n")}\n` };
  });
  if (diag.count > 0) return diag.messages;
  for (const { page, text } of texts) {
    const target = join(outDir, page);
    mkdirSync(dirname(target), { recursive: true });
    writeFileSync(target, text);
  }
  return [];
}
