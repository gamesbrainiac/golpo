// The report of a conformance run (REF-114): readable text for the author and JSON for tools.
import type { CheckResult, ConformanceReport } from './types.js';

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
