import { escapeHtml } from './escape.js';

export interface NavItem {
  readonly label: string;
  readonly href: string;
  readonly current: boolean;
}

export interface PageView {
  readonly title: string;
  readonly targets: string;
  readonly nav: readonly NavItem[];
  /** The page body as HTML, already converted and escaped. */
  readonly body: string;
}

/** Inline style: the pages load nothing from outside and run no script. Colours follow the system theme. */
const STYLE = `
:root { color-scheme: light dark; --bg: #fbfaf7; --fg: #1d1d1f; --muted: #53535a; --accent: #0b5cad; --code-bg: #f0eee8; --border: #d6d2c8; --focus: #0b5cad; --banner-bg: #e9f1fa; --banner-fg: #0b3d70; }
@media (prefers-color-scheme: dark) {
  :root:not([data-theme="light"]) { --bg: #161618; --fg: #ececee; --muted: #b5b5bc; --accent: #9cc4ff; --code-bg: #27272c; --border: #3d3d44; --focus: #9cc4ff; --banner-bg: #1d2a3a; --banner-fg: #d3e5ff; }
}
* { box-sizing: border-box; }
body { margin: 0; background: var(--bg); color: var(--fg); font-family: system-ui, -apple-system, "Segoe UI", sans-serif; font-size: 1rem; line-height: 1.6; }
a { color: var(--accent); }
:focus-visible { outline: 3px solid var(--focus); outline-offset: 2px; }
.skip-link { position: absolute; left: 1rem; top: -4rem; padding: 0.5rem 1rem; background: var(--bg); color: var(--fg); border: 2px solid var(--focus); border-radius: 0.25rem; }
.skip-link:focus { top: 1rem; }
.banner { margin: 0; padding: 0.6rem 1rem; background: var(--banner-bg); color: var(--banner-fg); border-bottom: 1px solid var(--border); font-size: 0.9rem; }
.layout { display: grid; grid-template-columns: minmax(11rem, 15rem) minmax(0, 1fr); gap: 2rem; max-width: 72rem; margin: 0 auto; padding: 1.5rem 1rem; }
nav ul { list-style: none; margin: 0; padding: 0; }
nav li { margin: 0 0 0.4rem; }
nav a[aria-current="page"] { font-weight: 700; color: var(--fg); }
main { min-width: 0; max-width: 45rem; }
h1 { font-size: 1.9rem; line-height: 1.25; }
h2 { font-size: 1.4rem; margin-top: 2rem; }
h3 { font-size: 1.15rem; }
p, li { overflow-wrap: anywhere; }
code { font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; font-size: 0.9em; }
pre { overflow-x: auto; margin: 1rem 0; padding: 0.75rem 1rem; background: var(--code-bg); border: 1px solid var(--border); border-radius: 0.375rem; }
pre code { font-size: 0.85rem; }
.table-wrap { overflow-x: auto; margin: 1rem 0; }
table { border-collapse: collapse; }
th, td { border: 1px solid var(--border); padding: 0.4rem 0.6rem; text-align: left; vertical-align: top; }
blockquote { margin: 1rem 0; padding-left: 1rem; border-left: 3px solid var(--border); color: var(--muted); }
img { max-width: 100%; height: auto; }
hr { border: 0; border-top: 1px solid var(--border); margin: 2rem 0; }
@media (max-width: 40rem) {
  .layout { grid-template-columns: minmax(0, 1fr); gap: 1rem; padding: 1rem; }
  main { max-width: 100%; }
}
`;

/** One complete HTML document for a page, with the navigation of every page. */
export function renderDocument(view: PageView): string {
  const nav = view.nav
    .map((item) => {
      const current = item.current ? ' aria-current="page"' : '';
      return `      <li><a href="${escapeHtml(item.href)}"${current}>${escapeHtml(item.label)}</a></li>`;
    })
    .join('\n');
  return [
    '<!doctype html>',
    '<html lang="en">',
    '<head>',
    '<meta charset="utf-8">',
    '<meta name="viewport" content="width=device-width, initial-scale=1">',
    `<title>${escapeHtml(view.title)} | Golpo plugin docs</title>`,
    `<style>${STYLE}</style>`,
    '</head>',
    '<body>',
    '<a class="skip-link" href="#content">Skip to content</a>',
    '<header>',
    `<p class="banner">Golpo plugin docs for host API <strong>${escapeHtml(view.targets)}</strong>.</p>`,
    '</header>',
    '<div class="layout">',
    '<nav aria-label="Documentation pages">',
    '  <ul>',
    nav,
    '  </ul>',
    '</nav>',
    '<main id="content">',
    view.body.trimEnd(),
    '</main>',
    '</div>',
    '</body>',
    '</html>',
    '',
  ].join('\n');
}
