// The internal link and anchor check (`npm run check:docs-links`), and the external link list
// (`npm run check:docs-external-links`).
//
// Internal: every relative link and image of every page of `docs/plugins/` (includes expanded, as the build does) must
// resolve to an existing file inside the repository, and a `#anchor` (same page or another Markdown page) must be the id
// of a heading of the target page. The ids are those the docs build gives: this file uses `slugOf` and `idAllocator`
// of `markdown.ts`, the build's own functions, never a slug function of its own. Links into generated pages count.
// An anchor into a file that is not Markdown is not checked. External links (`http:`, `https:`, `mailto:` ...) are not
// fetched here.
//
// External: `check:docs-external-links` lists the `http(s)` links (page, line, address) and with `--fetch` requests
// each address once (HEAD, then GET when a server refuses HEAD) and fails on a network error or a status of 400 or more.
// It needs the network, so it is in neither `check` nor `make check`; the scheduled CI job will run it with `--fetch`.
import { existsSync, readFileSync, statSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import type { Token } from 'markdown-it';
import { Diagnostics } from './diagnostics.js';
import { splitLines, expandIncludes, type SourceLine } from './includes.js';
import { parseFrontMatter } from './front-matter.js';
import { EXTERNAL, createParser, headingIdsOf } from './markdown.js';
import { type Layout, isInside, labelOf, layoutFor } from './paths.js';
import { listPages } from './site.js';

export interface LinkRef {
  readonly page: string;
  readonly line: number;
  readonly href: string;
  /** The file the link is written in (a page, or a Markdown file it includes). */
  readonly from: string;
}

function safeDecode(path: string): string {
  try {
    return decodeURI(path);
  } catch {
    return path;
  }
}

/** The expanded lines and parsed tokens of a Markdown file, as the build sees a page. */
function parseFile(abs: string, label: string, layout: Layout): { lines: SourceLine[]; tokens: Token[] } {
  const raw = splitLines(readFileSync(abs, 'utf8'));
  const diag = new Diagnostics();
  const body = isInside(layout.docsDir, abs) ? parseFrontMatter(label, raw, diag).lines : raw;
  const lines = expandIncludes({ label, abs, lines: body }, layout, diag, [abs]);
  return { lines, tokens: createParser().parse(lines.map((line) => line.text).join('\n'), {}) };
}

function collect(list: readonly Token[], lines: readonly SourceLine[], page: string, out: LinkRef[], fallback: SourceLine): void {
  for (const token of list) {
    const here = token.map ? (lines[token.map[0]] ?? fallback) : fallback;
    if (token.type === 'link_open') out.push({ page, line: here.line, href: String(token.attrGet('href') ?? ''), from: here.abs });
    else if (token.type === 'image') out.push({ page, line: here.line, href: String(token.attrGet('src') ?? ''), from: here.abs });
    if (token.children) collect(token.children, lines, page, out, here);
  }
}

/** Every link and image address of a page, with the page, the line it is written on and the file that holds it. */
export function linksOfPage(layout: Layout, page: string): LinkRef[] {
  const { lines, tokens } = parseFile(join(layout.docsDir, page), page, layout);
  const first = lines[0];
  const out: LinkRef[] = [];
  if (first !== undefined) collect(tokens, lines, page, out, first);
  return out;
}

export interface LinkResult {
  readonly pages: number;
  readonly links: number;
  readonly problems: readonly string[];
}

/** Checks every internal link and anchor of the pages of the docs folder. */
export function checkLinks(layout: Layout): LinkResult {
  const idCache = new Map<string, Set<string>>();
  const idsOf = (abs: string): Set<string> => {
    let ids = idCache.get(abs);
    if (ids === undefined) {
      ids = headingIdsOf(parseFile(abs, labelOf(layout, abs), layout).tokens);
      idCache.set(abs, ids);
    }
    return ids;
  };
  const pages = listPages(layout.docsDir);
  const problems: string[] = [];
  let links = 0;
  for (const page of pages) {
    for (const ref of linksOfPage(layout, page)) {
      if (ref.href === '' || EXTERNAL.test(ref.href)) continue;
      links++;
      const fail = (reason: string): void => {
        problems.push(`${page}:${ref.line}: link "${ref.href}" ${reason}`);
      };
      const hash = ref.href.indexOf('#');
      const pathPart = hash < 0 ? ref.href : ref.href.slice(0, hash);
      const fragment = hash < 0 ? '' : safeDecode(ref.href.slice(hash + 1));
      const target = pathPart === '' ? ref.from : resolve(dirname(ref.from), safeDecode(pathPart));
      if (pathPart.startsWith('/')) {
        fail('must be relative to the page');
      } else if (!isInside(layout.repoRoot, target)) {
        fail('points outside the repository');
      } else if (!existsSync(target) || !statSync(target).isFile()) {
        fail(`points to a missing file (${labelOf(layout, target)})`);
      } else if (fragment !== '' && target.toLowerCase().endsWith('.md') && !idsOf(target).has(fragment)) {
        fail(`points to a missing anchor "#${fragment}" in ${labelOf(layout, target)}`);
      }
    }
  }
  return { pages: pages.length, links, problems };
}

/** The `http(s)` links of every page. Pure over the files; no network. */
export function externalLinks(layout: Layout): LinkRef[] {
  return listPages(layout.docsDir)
    .flatMap((page) => linksOfPage(layout, page))
    .filter((ref) => /^https?:\/\//i.test(ref.href));
}

type Write = (text: string) => void;

function parseDocs(argv: readonly string[], defaultDocs: string, usage: string, extra: (arg: string) => boolean, stdout: Write, stderr: Write): string | number {
  let docs = defaultDocs;
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i] ?? '';
    if (arg === '--help' || arg === '-h') {
      stdout(`${usage}\n`);
      return 0;
    }
    if (extra(arg)) continue;
    if (arg === '--docs' || arg.startsWith('--docs=')) {
      const value = arg.startsWith('--docs=') ? arg.slice(7) : argv[++i];
      if (value === undefined || value === '') {
        stderr('--docs needs a folder\n');
        return 2;
      }
      docs = value;
    } else {
      stderr(`unknown argument: ${arg}\n${usage}\n`);
      return 2;
    }
  }
  return docs;
}

const USAGE = `usage: npm run check:docs-links -- [--docs <docs/plugins folder>]

Fails (exit 1) naming the page, the line and the link for every relative link or image that does not resolve to a
file inside the repository, and every #anchor that is not a heading id of the target page. External links are not
fetched. Exit codes: 0 ok; 1 broken links; 2 bad arguments.`;

/** Entry of `npm run check:docs-links`. Returns the process exit code. */
export function runCheckLinksCli(
  argv: readonly string[],
  defaults: { readonly docs: string },
  stdout: Write = (text) => process.stdout.write(text),
  stderr: Write = (text) => process.stderr.write(text),
): number {
  const docs = parseDocs(argv, defaults.docs, USAGE, () => false, stdout, stderr);
  if (typeof docs === 'number') return docs;
  const result = checkLinks(layoutFor(docs));
  if (result.problems.length > 0) {
    stderr(`${result.problems.join('\n')}\n`);
    return 1;
  }
  stdout(`docs links: ${result.links} internal links in ${result.pages} pages all resolve\n`);
  return 0;
}

const EXTERNAL_USAGE = `usage: npm run check:docs-external-links -- [--docs <docs/plugins folder>] [--fetch]

Lists the external http(s) links of the pages (page:line address). With --fetch it also requests each distinct address
(needs the network; not part of check or make check) and fails (exit 1) naming each page and link that errors or answers
400 or more. Exit codes: 0 ok; 1 a link failed; 2 bad arguments.`;

export type Fetcher = (url: string) => Promise<number>;

const realFetch: Fetcher = async (url) => {
  const attempt = async (method: 'HEAD' | 'GET'): Promise<number> =>
    (await fetch(url, { method, redirect: 'follow', signal: AbortSignal.timeout(15_000) })).status;
  const head = await attempt('HEAD');
  return head === 405 || head === 403 || head === 501 ? attempt('GET') : head;
};

/** Entry of `npm run check:docs-external-links`. */
export async function runExternalLinksCli(
  argv: readonly string[],
  defaults: { readonly docs: string },
  stdout: Write = (text) => process.stdout.write(text),
  stderr: Write = (text) => process.stderr.write(text),
  fetcher: Fetcher = realFetch,
): Promise<number> {
  let doFetch = false;
  const docs = parseDocs(argv, defaults.docs, EXTERNAL_USAGE, (arg) => (arg === '--fetch' ? ((doFetch = true), true) : false), stdout, stderr);
  if (typeof docs === 'number') return docs;
  const refs = externalLinks(layoutFor(docs));
  for (const ref of refs) stdout(`${ref.page}:${ref.line}: ${ref.href}\n`);
  if (!doFetch) {
    stdout(`docs external links: ${refs.length} listed, not fetched (pass --fetch to request them)\n`);
    return 0;
  }
  const status = new Map<string, string>();
  for (const url of new Set(refs.map((ref) => ref.href))) {
    try {
      const code = await fetcher(url);
      status.set(url, code >= 400 ? `answers ${code}` : '');
    } catch (error) {
      status.set(url, `failed: ${error instanceof Error ? error.message : String(error)}`);
    }
  }
  const bad = refs.filter((ref) => (status.get(ref.href) ?? '') !== '');
  if (bad.length > 0) {
    stderr(`${bad.map((ref) => `${ref.page}:${ref.line}: ${ref.href} ${status.get(ref.href)}`).join('\n')}\n`);
    return 1;
  }
  stdout(`docs external links: ${refs.length} links all answer\n`);
  return 0;
}
