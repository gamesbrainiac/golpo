// The report of a conformance run: readable text for the author and JSON for tools.
import { relative, isAbsolute } from 'node:path';
import { type MockRequestEntry, requestMessage } from '../harness/request-log.js';
import type { CheckResult, ConformanceReport } from './types.js';

/** How many requests the text report lists for one failed check; the JSON report holds all of them. */
export const MAX_REPORTED_REQUESTS = 20;

const MARK = { pass: 'PASS', fail: 'FAIL', skip: 'SKIP' } as const;

/** The report as text: checks grouped by capability, failures with what to fix, then a one-line summary. */
export function formatReport(report: ConformanceReport): string {
  const lines: string[] = [`Conformance of ${report.plugin.id} ${report.plugin.version}: ${report.capabilities.length === 0 ? 'no capability declared' : report.capabilities.join(', ')}`, ''];
  const groups = new Map<string, CheckResult[]>();
  for (const c of report.checks) {
    const group = c.capability ?? 'bundle';
    groups.set(group, [...(groups.get(group) ?? []), c]);
  }
  for (const [group, checks] of groups) {
    lines.push(group);
    const width = Math.max(...checks.map((c) => c.id.length));
    for (const c of checks) {
      lines.push(`  ${MARK[c.status]}  ${c.id.padEnd(width)}  ${c.description}`);
      for (const d of c.details) lines.push(`        ${c.status === 'fail' ? '-' : '.'} ${d}`);
      for (const w of c.warnings) lines.push(`        warning: ${w}`);
      if (c.status === 'fail') lines.push(...requestLines(c));
    }
    lines.push('');
  }
  const s = report.summary;
  lines.push(`${report.ok ? 'Conformant' : 'Not conformant'}: ${s.passed} passed, ${s.failed} failed, ${s.skipped} skipped, ${s.warnings} warning${s.warnings === 1 ? '' : 's'}`);
  return `${lines.join('\n')}\n`;
}

/** The report as JSON text (two-space indent, trailing newline). */
export function reportJson(report: ConformanceReport): string {
  return `${JSON.stringify(report, null, 2)}\n`;
}

/** The requests of a failed check, oldest first; when there are more than fit, the newest are listed and the rest counted. */
function requestLines(c: CheckResult): string[] {
  const requests = c.requests ?? [];
  if (requests.length === 0) return [];
  const shown = requests.slice(-MAX_REPORTED_REQUESTS);
  const out = [`        requests in this check (${requests.length}):`];
  if (shown.length < requests.length) {
    out.push(`          ${requests.length - shown.length} earlier request${requests.length - shown.length === 1 ? '' : 's'} not shown (--json lists them all)`);
  }
  for (const e of shown) out.push(...requestBlock(e));
  return out;
}

/** One request: its line, and under it the reason when it failed (and the nearest fixture, when there is one). */
function requestBlock(e: MockRequestEntry): string[] {
  const why = e.stage === undefined ? '' : ` [${e.stage}${e.cause === undefined ? '' : `: ${e.cause}`}]`;
  const lines = [`          ${e.seq}. [${e.level}] ${requestMessage({ ...e, detail: undefined })}${why}`];
  const near = e.nearestFixture;
  if (near !== undefined) {
    lines.push(`             no fixture answers it; the nearest is ${near.request} (${shortPath(near.source)})`);
    for (const d of near.differences) lines.push(`             it differs: ${d}`);
  } else if (e.detail !== undefined) {
    lines.push(`             ${e.detail}`);
  }
  return lines;
}

/** A file as short as it can be told: relative to the working directory when it is under it. */
function shortPath(file: string): string {
  if (!isAbsolute(file)) return file;
  const rel = relative(process.cwd(), file);
  return rel.startsWith('..') || isAbsolute(rel) ? file : rel;
}
