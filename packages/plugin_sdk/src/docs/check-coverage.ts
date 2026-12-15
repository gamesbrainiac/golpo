// The documentation coverage check (`npm run check:docs-coverage`).
//
// The inventory comes from the sources of truth, never from the pages: the host members of `types/host.d.ts`, the
// entry points of `types/entry-points.d.ts`, the manifest fields of `schema/manifest.schema.json`, and the error
// codes (run-time codes and their reasons, validation codes) of the error catalogue. It reuses the extraction of
// the generators. The pages searched are the HTML the docs build produces (built into a temp folder), and only
// their text in inline code formatting (`<code>` outside `<pre>`).
//
// An item is covered when its exact name is the whole text of one inline code span on at least one built page:
//   host member       `host.storage.get` (the full dotted name, as on the host API page)
//   entry point       `search`
//   manifest field    `permissions.network` (the full path; a field in a list has `[]`: `settings[].key`)
//   run-time code     `auth-required`
//   error reason      `cancelled` (the reason's own name, on any page: a name shared by two codes is covered by one span)
//   validation code   `manifest.invalid-permission`
// A span such as `host.fetch(url)` does not cover `host.fetch`; the generated pages give each item a span of its own.
import { mkdtempSync, readFileSync, readdirSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { buildDocs } from './site.js';
import { GenError } from './gen-core.js';
import { entryPointNames } from './gen-entry-points.js';
import { loadErrorCatalogue } from './gen-errors.js';
import { hostMemberNames } from './gen-host.js';
import { manifestFieldPaths } from './gen-manifest.js';
import { type Layout, layoutFor } from './paths.js';

export type Kind = 'host function' | 'entry point' | 'manifest field' | 'error code' | 'error reason' | 'validation code';

export interface Item {
  readonly kind: Kind;
  readonly name: string;
  /** The source the item comes from, relative to the repository root. */
  readonly source: string;
}

const SDK = 'packages/plugin_sdk';
const SOURCES = {
  host: `${SDK}/types/host.d.ts`,
  entry: `${SDK}/types/entry-points.d.ts`,
  manifest: `${SDK}/schema/manifest.schema.json`,
  codes: `${SDK}/types/host.d.ts`,
  validation: `${SDK}/src/manifest/errors.ts`,
};

/** Every item the docs must cover, from the sources. */
export function inventory(layout: Layout): Item[] {
  const items: Item[] = [];
  for (const name of hostMemberNames(layout)) items.push({ kind: 'host function', name, source: SOURCES.host });
  for (const name of entryPointNames(layout)) items.push({ kind: 'entry point', name, source: SOURCES.entry });
  for (const name of manifestFieldPaths(layout)) items.push({ kind: 'manifest field', name, source: SOURCES.manifest });
  const catalogue = loadErrorCatalogue(layout);
  for (const code of catalogue.runtime) {
    items.push({ kind: 'error code', name: code.name, source: SOURCES.codes });
    for (const reason of code.reasons) items.push({ kind: 'error reason', name: reason.name, source: SOURCES.codes });
  }
  for (const code of catalogue.validation) items.push({ kind: 'validation code', name: code.name, source: SOURCES.validation });
  return items;
}

const ENTITIES: Readonly<Record<string, string>> = { '&lt;': '<', '&gt;': '>', '&quot;': '"', '&#39;': "'", '&amp;': '&' };

/** The text of every inline code span (a `<code>` not inside `<pre>`) of one built page. */
export function inlineCodeSpans(html: string): Set<string> {
  const spans = new Set<string>();
  const withoutBlocks = html.replace(/<pre\b[\s\S]*?<\/pre>/g, '');
  for (const match of withoutBlocks.matchAll(/<code(?:\s[^>]*)?>([\s\S]*?)<\/code>/g)) {
    const text = (match[1] ?? '').replace(/<[^>]*>/g, '').replace(/&(?:lt|gt|quot|#39|amp);/g, (e) => ENTITIES[e] ?? e);
    spans.add(text);
  }
  return spans;
}

/** The items whose name is not an inline code span of any of the pages (page name to HTML). */
export function findMissing(items: readonly Item[], pages: ReadonlyMap<string, string>): Item[] {
  const spans = new Set<string>();
  for (const html of pages.values()) for (const span of inlineCodeSpans(html)) spans.add(span);
  return items.filter((item) => !spans.has(item.name));
}

export interface CoverageResult {
  readonly problems: readonly string[];
  /** Items per kind, in the order of `Kind`. */
  readonly counts: ReadonlyMap<Kind, number>;
}

function htmlPages(dir: string, prefix = ''): Map<string, string> {
  const out = new Map<string, string>();
  for (const entry of readdirSync(join(dir, prefix), { withFileTypes: true })) {
    const rel = prefix === '' ? entry.name : `${prefix}/${entry.name}`;
    if (entry.isDirectory()) for (const [k, v] of htmlPages(dir, rel)) out.set(k, v);
    else if (entry.name.endsWith('.html')) out.set(rel, readFileSync(join(dir, rel), 'utf8'));
  }
  return out;
}

const countsOf = (items: readonly Item[]): Map<Kind, number> => {
  const counts = new Map<Kind, number>();
  for (const item of items) counts.set(item.kind, (counts.get(item.kind) ?? 0) + 1);
  return counts;
};

/** Builds the docs to a temp folder and checks the inventory against the built pages. */
export function checkCoverage(layout: Layout): CoverageResult {
  const items = inventory(layout);
  const out = mkdtempSync(join(tmpdir(), 'golpo-docs-coverage-'));
  try {
    const built = buildDocs({ docsDir: layout.docsDir, outDir: out });
    if (!built.ok) return { problems: ['the docs do not build:', ...built.diagnostics.map((line) => `  ${line}`)], counts: countsOf(items) };
    const missing = findMissing(items, htmlPages(out));
    return {
      problems: missing.map((item) => `${item.kind} \`${item.name}\` is not documented (from ${item.source})`),
      counts: countsOf(items),
    };
  } finally {
    rmSync(out, { recursive: true, force: true });
  }
}

type Write = (text: string) => void;

const USAGE = `usage: npm run check:docs-coverage -- [--docs <docs/plugins folder>]

Lists the host functions, entry points, manifest fields and error codes from the types, the manifest schema and the
error catalogue, builds the docs to a temp folder, and fails (exit 1) naming every item that is not the whole text
of an inline code span on some built page. Exit codes: 0 ok; 1 items missing; 2 bad arguments.`;

/** Entry of `npm run check:docs-coverage`. Returns the process exit code. */
export function runCheckCoverageCli(
  argv: readonly string[],
  defaults: { readonly docs: string },
  stdout: Write = (text) => process.stdout.write(text),
  stderr: Write = (text) => process.stderr.write(text),
): number {
  let docs = defaults.docs;
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i] ?? '';
    if (arg === '--help' || arg === '-h') {
      stdout(`${USAGE}\n`);
      return 0;
    }
    if (arg === '--docs' || arg.startsWith('--docs=')) {
      const value = arg.startsWith('--docs=') ? arg.slice(7) : argv[++i];
      if (value === undefined || value === '') {
        stderr('--docs needs a folder\n');
        return 2;
      }
      docs = value;
    } else {
      stderr(`unknown argument: ${arg}\n${USAGE}\n`);
      return 2;
    }
  }
  let result: CoverageResult;
  try {
    result = checkCoverage(layoutFor(docs));
  } catch (error) {
    // A source the generators refuse (for example a host member without a doc comment) is a failure that names it.
    if (!(error instanceof GenError)) throw error;
    stderr(`the inventory cannot be read: ${error.message}\n`);
    return 1;
  }
  if (result.problems.length > 0) {
    stderr(`${result.problems.join('\n')}\n`);
    return 1;
  }
  const parts = [...result.counts].map(([kind, n]) => `${n} ${kind}${n === 1 ? '' : 's'}`);
  stdout(`docs coverage: every item is documented (${parts.join(', ')})\n`);
  return 0;
}
