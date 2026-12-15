// The sample check of the docs: finds every fenced code block of every page, fails the unmarked ones, compiles
// `typecheck` and `run` samples against the SDK types and runs `run` samples on the harness. Problems come back as
// `<page>:<line>: <message>` in a stable order.
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { Diagnostics } from './diagnostics.js';
import { expandIncludes, splitLines } from './includes.js';
import { type Layout, layoutFor } from './paths.js';
import { type Problem, type Sample, extractPage } from './samples-extract.js';
import { runSample } from './samples-run.js';
import { typecheckSamples } from './samples-types.js';
import { listPages } from './site.js';

export interface SamplesOptions {
  /** The docs source folder, normally `docs/plugins`. */
  readonly docsDir: string;
  /** Only these pages (`guides/search`, `guides/search.md`, or a folder such as `guides`); default: all pages. */
  readonly pages?: readonly string[];
  /** Also report every sample that passed. */
  readonly verbose?: boolean;
}

export interface SamplesResult {
  readonly ok: boolean;
  /** Problems as `<page>:<line>: <message>`, in page, line, message order. */
  readonly problems: readonly string[];
  /** One line per sample that passed (only with `verbose`), in page and line order. */
  readonly passed: readonly string[];
  readonly counts: { readonly run: number; readonly typecheck: number; readonly illustrative: number; readonly pages: number };
  /** Filters that matched no page. */
  readonly unmatched: readonly string[];
}

const DIAGNOSTIC = /^(.*?):(\d+): (.*)$/s;

/**
 * Where a sample's code line `index` is for a reader: the page and line, plus (in `message`, a suffix) where an
 * included file or fragment holds it. A line of the page itself is reported at its own line; a line of an included
 * file at the include directive.
 */
function place(sample: Sample, index: number | undefined): Problem {
  const fence = sample.fence;
  const line = index === undefined ? undefined : sample.lines[index];
  const inFile = line !== undefined && line.abs !== fence.abs;
  const note = [inFile ? `${line.label}:${line.line}` : undefined, fence.label === sample.page ? undefined : `page ${sample.page}`].filter(
    (part) => part !== undefined,
  );
  const suffix = note.length === 0 ? '' : ` [${note.join(', ')}]`;
  const at = line !== undefined && !inFile ? line.line : fence.line;
  return { label: fence.label, line: at, message: suffix };
}

export function matches(page: string, filter: string): boolean {
  const want = filter.replace(/\\/g, '/').replace(/^\.?\//, '').replace(/\.md$/, '').replace(/\/$/, '');
  const name = page.replace(/\.md$/, '');
  return name === want || name.startsWith(`${want}/`);
}

const byText = (a: string, b: string): number => (a < b ? -1 : a > b ? 1 : 0);

export async function checkSamples(options: SamplesOptions): Promise<SamplesResult> {
  const layout: Layout = layoutFor(options.docsDir);
  const all = listPages(layout.docsDir);
  const filters = options.pages ?? [];
  const pages = filters.length === 0 ? all : all.filter((page) => filters.some((f) => matches(page, f)));
  const unmatched = filters.filter((f) => !all.some((page) => matches(page, f)));

  const problems: Problem[] = [];
  const samples: Sample[] = [];
  let illustrative = 0;
  for (const page of pages) {
    const abs = join(layout.docsDir, page);
    const diag = new Diagnostics();
    const lines = expandIncludes({ label: page, abs, lines: splitLines(readFileSync(abs, 'utf8')) }, layout, diag, [abs]);
    for (const text of diag.messages) {
      const m = DIAGNOSTIC.exec(text);
      problems.push({ label: m?.[1] ?? page, line: Number(m?.[2] ?? 1), message: m?.[3] ?? text });
    }
    const found = extractPage(page, lines, layout);
    problems.push(...found.problems);
    samples.push(...found.samples);
    illustrative += found.illustrative;
  }

  // Compile everything in few programs, then run the `run` samples that compiled, one after the other.
  const failed = new Set<Sample>();
  const typed = typecheckSamples(samples);
  for (const [sample, list] of typed) {
    for (const t of list) {
      failed.add(sample);
      const where = place(sample, t.index < 0 ? undefined : t.index);
      const origin = t.index < 0 ? ` (in the preamble ${sample.preamble?.label ?? ''}:${t.preambleLine ?? 0})` : '';
      problems.push({ ...where, message: `${t.message}${origin}${where.message}` });
    }
  }
  const passed: string[] = [];
  for (const sample of samples) {
    if (!failed.has(sample) && sample.mark === 'run') {
      for (const r of await runSample(sample)) {
        failed.add(sample);
        if (r.atExpectation === true && sample.expectation !== undefined) {
          const at = sample.expectation.line;
          problems.push({ label: at.label, line: at.line, message: `${r.message} (sample at ${sample.fence.label}:${sample.fence.line})` });
        } else {
          const where = place(sample, r.index);
          problems.push({ ...where, message: `${r.message}${where.message}` });
        }
      }
    }
    if (!failed.has(sample)) passed.push(`${sample.fence.label}:${sample.fence.line}: ${sample.lang} ${sample.mark} ok`);
  }

  const sorted = problems
    .map((p) => ({ text: `${p.label}:${p.line}: ${p.message}`, label: p.label, line: p.line }))
    .filter((p, i, list) => list.findIndex((q) => q.text === p.text) === i)
    .sort((a, b) => byText(a.label, b.label) || a.line - b.line || byText(a.text, b.text))
    .map((p) => p.text);
  return {
    ok: sorted.length === 0 && unmatched.length === 0,
    problems: sorted,
    passed: options.verbose === true ? passed : [],
    counts: {
      run: samples.filter((s) => s.mark === 'run').length,
      typecheck: samples.filter((s) => s.mark === 'typecheck').length,
      illustrative,
      pages: pages.length,
    },
    unmatched,
  };
}
