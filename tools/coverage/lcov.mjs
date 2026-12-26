// Reading, filtering, merging and judging lcov files for `make coverage` (bootstrap-foundation 5.6). No dependencies.
// A file is a list of records `SF:<path>`, `DA:<line>,<hits>[,<checksum>]`, `end_of_record`. Other lines (FN, BRDA, LF, LH ...)
// are ignored: line figures are recomputed from the DA lines, so a wrong LF/LH in a file cannot change the result.

export class CoverageError extends Error {}

/** Parse lcov text into Map<file, Map<line, hits>>. A broken file throws a CoverageError naming `label` and the line. */
export function parseLcov(text, label = 'lcov') {
  const files = new Map();
  let current = null;
  const lines = text.split(/\r?\n/);
  for (let n = 0; n < lines.length; n++) {
    const line = lines[n].trim();
    if (line === '' || line.startsWith('TN:')) continue;
    const where = `${label}:${n + 1}`;
    if (line.startsWith('SF:')) {
      if (current !== null) throw new CoverageError(`${where}: SF before the end_of_record of ${current.file}`);
      const file = line.slice(3).trim();
      if (file === '') throw new CoverageError(`${where}: SF without a path`);
      current = { file, lines: files.get(file) ?? new Map() };
    } else if (line === 'end_of_record') {
      if (current === null) throw new CoverageError(`${where}: end_of_record without SF`);
      files.set(current.file, current.lines);
      current = null;
    } else if (line.startsWith('DA:')) {
      if (current === null) throw new CoverageError(`${where}: DA outside a record`);
      const m = /^DA:(\d+),(\d+)(?:,[^,]*)?$/.exec(line);
      if (!m) throw new CoverageError(`${where}: not a line record: ${line}`);
      const no = Number(m[1]);
      current.lines.set(no, (current.lines.get(no) ?? 0) + Number(m[2]));
    } else if (!/^[A-Z]+:/.test(line)) {
      throw new CoverageError(`${where}: not an lcov line: ${line.slice(0, 60)}`);
    }
  }
  if (current !== null) throw new CoverageError(`${label}: ${current.file} has no end_of_record (cut-off file)`);
  return files;
}

/** `**` crosses folders, `*` stays in one, everything else is literal. */
export function globToRegExp(glob) {
  let re = '';
  for (let i = 0; i < glob.length; i++) {
    const c = glob[i];
    if (c === '*' && glob[i + 1] === '*') {
      if (glob[i + 2] === '/') {
        re += '(?:.*/)?';
        i += 2;
      } else {
        re += '.*';
        i += 1;
      }
    } else if (c === '*') re += '[^/]*';
    else re += c.replace(/[.+?^${}()|[\]\\]/g, '\\$&');
  }
  return new RegExp(`^${re}$`);
}

/** Make a path inside the lcov repo-relative: strip the repo root of an absolute path, prefix a package-relative one. */
export function normalisePath(file, packageDir, repoRoot) {
  const f = file.replace(/\\/g, '/');
  const root = repoRoot.replace(/\\/g, '/').replace(/\/$/, '');
  if (f.startsWith(`${root}/`)) return f.slice(root.length + 1);
  if (f.startsWith('/')) return f;
  return `${packageDir}/${f.replace(/^\.\//, '')}`;
}

/** Drop excluded files; paths are repo-relative. Returns { files, excluded: [paths] }. */
export function applyExclusions(files, patterns) {
  const regs = patterns.map(globToRegExp);
  const kept = new Map();
  const excluded = [];
  for (const [file, lines] of files) {
    if (regs.some((r) => r.test(file))) excluded.push(file);
    else kept.set(file, lines);
  }
  return { files: kept, excluded };
}

/** Sum the line hits of several parsed files into one (a file in both has its hit counts added). */
export function mergeFiles(list) {
  const out = new Map();
  for (const files of list) {
    for (const [file, lines] of files) {
      const into = out.get(file) ?? new Map();
      for (const [no, hits] of lines) into.set(no, (into.get(no) ?? 0) + hits);
      out.set(file, into);
    }
  }
  return out;
}

export const lineFigures = (files) => {
  let found = 0;
  let hit = 0;
  for (const lines of files.values()) {
    for (const hits of lines.values()) {
      found += 1;
      if (hits > 0) hit += 1;
    }
  }
  return { found, hit };
};

export const percentOf = ({ found, hit }) => (found === 0 ? 0 : (hit / found) * 100);

export function toLcov(files) {
  const out = [];
  for (const file of [...files.keys()].sort()) {
    const lines = files.get(file);
    out.push('TN:', `SF:${file}`);
    for (const no of [...lines.keys()].sort((a, b) => a - b)) out.push(`DA:${no},${lines.get(no)}`);
    out.push(`LF:${lines.size}`, `LH:${[...lines.values()].filter((h) => h > 0).length}`, 'end_of_record');
  }
  return out.join('\n') + '\n';
}

const EPS = 1e-9;

/**
 * Judge figures against thresholds and a baseline.
 *   figures    { name: { found, hit } }            every measured package
 *   thresholds { name: number }                    the lowest percent each package may have
 *   baseline   null | { packages: { name: { found, hit } }, total: { found, hit } }
 *   maxDrop    percentage points a package or the total may fall below the baseline (1: the quality-gates spec)
 * Returns { rows, total, problems, errors }. `errors` (cannot judge) and `problems` (judged and failed) are texts.
 */
export function evaluate({ figures, thresholds, baseline, maxDrop = 1 }) {
  const errors = [];
  const problems = [];
  for (const name of Object.keys(thresholds)) if (!(name in figures)) errors.push(`${name}: has a threshold but no coverage figure`);
  for (const name of Object.keys(figures)) if (!(name in thresholds)) errors.push(`${name}: measured but has no threshold in thresholds.json`);
  for (const [name, f] of Object.entries(figures)) {
    if (!(f.found > 0)) errors.push(`${name}: no measurable lines (an empty or fully excluded lcov file is an error, not 0%)`);
  }
  const rows = [];
  const names = Object.keys(figures);
  for (const name of names) {
    const f = figures[name];
    const percent = percentOf(f);
    const b = baseline?.packages?.[name];
    const basePercent = b ? percentOf(b) : null;
    const threshold = thresholds[name] ?? null;
    rows.push({ name, ...f, percent, threshold, baseline: basePercent, diff: basePercent === null ? null : percent - basePercent });
    if (threshold !== null && f.found > 0 && percent < threshold - EPS) {
      problems.push(`${name}: coverage ${percent.toFixed(1)}% is below the threshold ${threshold.toFixed(1)}%`);
    }
    if (basePercent !== null && f.found > 0 && basePercent - percent > maxDrop + EPS) {
      problems.push(`${name}: coverage ${percent.toFixed(1)}% dropped ${(basePercent - percent).toFixed(1)} points against the baseline ${basePercent.toFixed(1)}% (at most ${maxDrop} allowed)`);
    }
    if (baseline && !b) errors.push(`${name}: not in the baseline file (run make coverage-baseline)`);
  }
  const sum = names.reduce((a, n) => ({ found: a.found + figures[n].found, hit: a.hit + figures[n].hit }), { found: 0, hit: 0 });
  const totalPercent = percentOf(sum);
  const bt = baseline?.total;
  const baseTotal = bt ? percentOf(bt) : null;
  const total = { name: 'TOTAL', ...sum, percent: totalPercent, threshold: null, baseline: baseTotal, diff: baseTotal === null ? null : totalPercent - baseTotal };
  if (baseTotal !== null && sum.found > 0 && baseTotal - totalPercent > maxDrop + EPS) {
    problems.push(`total: coverage ${totalPercent.toFixed(1)}% dropped ${(baseTotal - totalPercent).toFixed(1)} points against the baseline ${baseTotal.toFixed(1)}% (at most ${maxDrop} allowed)`);
  }
  return { rows, total, problems, errors };
}

/** The short table: package, lines covered, percent, threshold, baseline, difference. */
export function formatTable(rows) {
  const pct = (v) => (v === null ? '-' : `${v.toFixed(1)}%`);
  const diff = (v) => (v === null ? '-' : `${v >= 0 ? '+' : ''}${v.toFixed(1)}`);
  const cells = [['package', 'lines covered', 'percent', 'threshold', 'baseline', 'difference']];
  for (const r of rows) cells.push([r.name, `${r.hit}/${r.found}`, pct(r.percent), pct(r.threshold), pct(r.baseline), diff(r.diff)]);
  const widths = cells[0].map((_, c) => Math.max(...cells.map((row) => row[c].length)));
  return cells.map((row) => row.map((v, c) => (c === 0 ? v.padEnd(widths[c]) : v.padStart(widths[c]))).join('  ')).join('\n');
}
