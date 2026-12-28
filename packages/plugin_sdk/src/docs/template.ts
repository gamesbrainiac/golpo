import { escapeHtml } from "./escape.js";
import { ICON_HREF, LOGO_SVG } from "./logo.js";

export interface NavItem {
  readonly label: string;
  readonly href: string;
  readonly current: boolean;
  /** Heading of the group the page stands under; items of one group follow each other. */
  readonly group: string;
}

export interface PageView {
  readonly title: string;
  readonly targets: string;
  readonly nav: readonly NavItem[];
  /** The page body as HTML, already converted and escaped. */
  readonly body: string;
  /** The landing page: it greets the reader with the large logo. */
  readonly home: boolean;
  /** Link to the start page of the docs (README.html) from this page: what the logo leads to. */
  readonly homeHref: string;
  /** Link to the landing page of the project site (index.html), when the site has one. */
  readonly siteHref?: string | undefined;
}

/** Inline style: the pages load nothing from outside and run no script. Colours follow the system theme. */
const STYLE = `
:root { color-scheme: light dark; --bg: #ffffff; --fg: #1b2233; --muted: #4f5a6b; --side: #eaf4ef; --head: #0e6b5e; --head-fg: #fff4dc; --link: #0b5f53; --mark: #f7ae33; --here: #ffe2a8; --here-fg: #1b2233; --code-bg: #f3f7f5; --border: #cfe0d8; --focus: #b3432a; }
@media (prefers-color-scheme: dark) {
  :root:not([data-theme="light"]) { --bg: #101b19; --fg: #eef3ef; --muted: #b3c4bd; --side: #16302a; --head: #0b4f45; --head-fg: #fff4dc; --link: #f9c367; --mark: #f7ae33; --here: #f7ae33; --here-fg: #1b2233; --code-bg: #182925; --border: #2f4a43; --focus: #ffb39c; }
}
* { box-sizing: border-box; }
html { scroll-padding-top: 1rem; }
body { margin: 0; background: var(--bg); color: var(--fg); font-family: system-ui, -apple-system, "Segoe UI", sans-serif; font-size: 1rem; line-height: 1.65; }
h1, h2, h3, h4, .brand { font-weight: 750; letter-spacing: -0.018em; text-wrap: balance; }
a { color: var(--link); text-decoration-thickness: 1px; text-underline-offset: 0.18em; }
a:hover { text-decoration-thickness: 3px; text-decoration-color: var(--mark); }
:focus-visible { outline: 3px solid var(--focus); outline-offset: 2px; border-radius: 0.25rem; }
.skip-link { position: absolute; left: 1rem; top: -4rem; padding: 0.5rem 1rem; background: var(--bg); color: var(--fg); border: 2px solid var(--focus); border-radius: 0.5rem; z-index: 1; }
.skip-link:focus { top: 1rem; }
.top { display: flex; flex-wrap: wrap; align-items: center; gap: 0.5rem 1.25rem; padding: 0.7rem 1.5rem; background: var(--head); color: var(--head-fg); }
.brand { display: flex; align-items: center; gap: 0.7rem; min-height: 2.75rem; color: var(--head-fg); font-size: 1.35rem; text-decoration: none; }
.brand svg { width: 2.75rem; height: 2.75rem; }
.top :focus-visible { outline-color: var(--head-fg); }
.banner { margin: 0; font-size: 0.95rem; }
.site-link { margin-left: auto; color: var(--head-fg); font-weight: 600; min-height: 2.75rem; display: inline-flex; align-items: center; }
.site-link:hover { text-decoration-color: var(--head-fg); }
.layout { display: grid; grid-template-columns: 17rem minmax(0, 1fr); min-height: 80vh; }
.side { padding: 1.5rem 1rem 3rem 1.5rem; background: var(--side); }
.nav-group + .nav-group { margin-top: 1.6rem; }
.nav-title { margin: 0 0 0.3rem; padding-left: 0.7rem; color: var(--muted); font-size: 0.95rem; font-weight: 700; }
.side ul { list-style: none; margin: 0; padding: 0; }
.side a { display: block; padding: 0.3rem 0.7rem; color: var(--fg); line-height: 1.4; text-decoration: none; border-radius: 0.6rem; }
.side a:hover { text-decoration: underline; text-decoration-color: var(--mark); text-decoration-thickness: 3px; }
.side a[aria-current="page"] { background: var(--here); color: var(--here-fg); font-weight: 700; }
main { min-width: 0; max-width: 52rem; padding: 1.75rem 3rem 5rem; }
main > * { max-width: 44rem; }
main > .table-wrap, main > pre { max-width: none; }
.mascot { float: right; width: 11.5rem; margin: 0.5rem -1rem 1rem 2rem; }
.mascot svg { display: block; width: 100%; height: auto; }
h1 { margin: 0 0 1rem; font-size: 2.3rem; line-height: 1.15; }
h2 { margin: 2.6rem 0 0.6rem; font-size: 1.5rem; line-height: 1.25; }
h3 { margin: 1.8rem 0 0.4rem; font-size: 1.15rem; }
p, li { overflow-wrap: anywhere; }
li { margin: 0.25rem 0; }
li::marker { color: var(--mark); }
code { font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; font-size: 0.9em; }
:not(pre) > code { padding: 0.1em 0.3em; background: var(--code-bg); border-radius: 0.3rem; }
pre { overflow-x: auto; margin: 1.2rem 0; padding: 1rem 1.2rem; background: var(--code-bg); border: 1px solid var(--border); border-radius: 0.8rem; line-height: 1.55; }
pre code { font-size: 0.87rem; }
.table-wrap { overflow-x: auto; margin: 1.2rem 0; }
table { border-collapse: collapse; }
th, td { padding: 0.5rem 0.9rem 0.5rem 0; border-bottom: 1px solid var(--border); text-align: left; vertical-align: top; }
th { border-bottom: 3px solid var(--mark); }
blockquote { margin: 1.2rem 0; padding: 0.2rem 1.2rem; background: var(--side); border-radius: 0.8rem; }
img { max-width: 100%; height: auto; }
hr { border: 0; border-top: 1px solid var(--border); margin: 2.5rem 0; }
@media (max-width: 56rem) {
  .layout { grid-template-columns: minmax(0, 1fr); }
  .side { padding: 1rem; }
  .side nav { columns: 15rem; }
  .nav-group, .nav-group + .nav-group { break-inside: avoid; margin: 0 0 1rem; }
  main { max-width: 100%; padding: 1.5rem 1rem 3rem; }
  .mascot { width: 7rem; margin: 0 0 0.5rem 1rem; }
  h1 { font-size: 1.9rem; }
}
`;

/** One complete HTML document for a page, with the navigation of every page. */
export function renderDocument(view: PageView): string {
  const logo = LOGO_SVG.replace(
    "<svg ",
    '<svg aria-hidden="true" focusable="false" ',
  );
  const groups: { title: string; items: string[] }[] = [];
  for (const item of view.nav) {
    const current = item.current ? ' aria-current="page"' : "";
    const link = `      <li><a href="${escapeHtml(item.href)}"${current}>${escapeHtml(item.label)}</a></li>`;
    const last = groups.at(-1);
    if (last?.title === item.group) last.items.push(link);
    else groups.push({ title: item.group, items: [link] });
  }
  const nav = groups
    .map(
      (group) =>
        `  <div class="nav-group">\n    <p class="nav-title">${escapeHtml(group.title)}</p>\n    <ul>\n${group.items.join("\n")}\n    </ul>\n  </div>`,
    )
    .join("\n");
  return [
    "<!doctype html>",
    '<html lang="en">',
    "<head>",
    '<meta charset="utf-8">',
    '<meta name="viewport" content="width=device-width, initial-scale=1">',
    `<title>${escapeHtml(view.title)} | Golpo plugin docs</title>`,
    `<link rel="icon" type="image/svg+xml" href="${escapeHtml(ICON_HREF)}">`,
    `<style>${STYLE}</style>`,
    "</head>",
    "<body>",
    '<a class="skip-link" href="#content">Skip to content</a>',
    '<header class="top">',
    `<a class="brand" href="${escapeHtml(view.homeHref)}">${logo}Golpo plugin docs</a>`,
    `<p class="banner">For host API <strong>${escapeHtml(view.targets)}</strong></p>`,
    ...(view.siteHref === undefined
      ? []
      : [
          `<a class="site-link" href="${escapeHtml(view.siteHref)}">Golpo home</a>`,
        ]),
    "</header>",
    '<div class="layout">',
    '<div class="side">',
    '<nav aria-label="Documentation pages">',
    nav,
    "</nav>",
    "</div>",
    '<main id="content">',
    ...(view.home ? [`<div class="mascot">${logo}</div>`] : []),
    view.body.trimEnd(),
    "</main>",
    "</div>",
    "</body>",
    "</html>",
    "",
  ].join("\n");
}
