#!/usr/bin/env node
// Threat traceability check: every T-row of the threat model table in design
// D12 needs at least one live Dart test whose title carries its id (`T5`,
// written as a whole word, e.g. `group('... (T5)', () {`).
//
// The ids come from the table itself, so a new row is covered at once. Fails
// when the D12 heading or its table cannot be found, when the table holds no
// T rows or a row id twice, when a row has no live tagged test, and when a test
// title names an id that is not in the table. A tag counts only on a live
// test: a comment does not count, and neither does a call whose `skip:` is set
// or that sits inside a skipped group.
//
// Usage: node tools/trace/threat-trace.mjs [--root <dir>]
//   --root <dir>  repository root (default: the checkout this file lives in)
// Exit codes: 0 every threat is tagged; 1 the check fails; 2 usage error.
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

export const DESIGN_PATH = 'openspec/changes/add-plugin-runtime/design.md';
export const SCAN_ROOTS = ['packages/golpo_plugin_host/test', 'packages/golpo_core/test'];
const CALLS = new Set(['group', 'test', 'testWidgets']);
const TAG = /\bT(\d+)\b/g;

// Parses the T rows of the table under the `### D12` heading.
// Returns { ids: ['T1', ...] } or { error: '...' }.
export function parseThreatTable(text) {
  const lines = text.split('\n');
  const head = lines.findIndex((l) => /^###\s+D12\b/.test(l));
  if (head === -1) return { error: `no "### D12" heading in ${DESIGN_PATH}` };
  let start = -1;
  for (let i = head + 1; i < lines.length; i++) {
    if (/^#{1,3}\s/.test(lines[i])) break;
    if (lines[i].startsWith('|')) { start = i; break; }
  }
  if (start === -1) return { error: 'no threat table under the D12 heading' };
  const ids = [];
  for (let i = start; i < lines.length && lines[i].startsWith('|'); i++) {
    const first = lines[i].split('|')[1]?.trim() ?? '';
    if (/^T\d+$/.test(first)) ids.push(first);
  }
  if (ids.length === 0) return { error: 'the D12 threat table holds no T rows' };
  const dup = ids.find((id, n) => ids.indexOf(id) !== n);
  if (dup) return { error: `the D12 threat table lists ${dup} twice` };
  return { ids };
}

// Dart lexing, just enough for test titles and call arguments: comments are
// dropped, string literals (with ${...} interpolation) become one token each.
function readString(src, i, raw) {
  const q = src[i];
  const triple = src.startsWith(q.repeat(3), i);
  const close = triple ? q.repeat(3) : q;
  let j = i + close.length;
  while (j < src.length) {
    if (!raw && src[j] === '\\') { j += 2; continue; }
    if (src[j] === '$' && src[j + 1] === '{') { j = lexCode(src, j + 2, true).end; continue; }
    if (src.startsWith(close, j)) return { value: src.slice(i + close.length, j), end: j + close.length };
    j++;
  }
  return { value: src.slice(i + close.length), end: src.length };
}

function lexCode(src, start, inInterpolation) {
  const tokens = [];
  let braces = 0;
  let i = start;
  while (i < src.length) {
    const c = src[i];
    if (/\s/.test(c)) { i++; continue; }
    if (c === '/' && src[i + 1] === '/') { const e = src.indexOf('\n', i); i = e === -1 ? src.length : e; continue; }
    if (c === '/' && src[i + 1] === '*') { const e = src.indexOf('*/', i + 2); i = e === -1 ? src.length : e + 2; continue; }
    if (c === '"' || c === "'") {
      const s = readString(src, i, false);
      tokens.push({ type: 'str', value: s.value, pos: i });
      i = s.end;
      continue;
    }
    if (/[A-Za-z_$]/.test(c)) {
      let j = i;
      while (j < src.length && /[A-Za-z0-9_$]/.test(src[j])) j++;
      const word = src.slice(i, j);
      if ((word === 'r' || word === 'R') && (src[j] === '"' || src[j] === "'")) {
        const s = readString(src, j, true);
        tokens.push({ type: 'str', value: s.value, pos: i });
        i = s.end;
      } else {
        tokens.push({ type: 'id', value: word, pos: i });
        i = j;
      }
      continue;
    }
    if (c === '{') braces++;
    if (c === '}') {
      if (inInterpolation && braces === 0) return { tokens, end: i + 1 };
      braces--;
    }
    tokens.push({ type: 'punct', value: c, pos: i });
    i++;
  }
  return { tokens, end: src.length };
}

// Every group/test/testWidgets call in one Dart file.
export function findCalls(src) {
  const tokens = lexCode(src, 0, false).tokens;
  const calls = [];
  for (let k = 0; k < tokens.length; k++) {
    const t = tokens[k];
    if (t.type !== 'id' || !CALLS.has(t.value)) continue;
    if (tokens[k + 1]?.value !== '(' || tokens[k - 1]?.value === '.') continue;
    let title = null;
    if (tokens[k + 2]?.type === 'str') {
      title = '';
      for (let m = k + 2; tokens[m]?.type === 'str'; m++) title += tokens[m].value;
    }
    let depth = 0;
    let end = tokens.length - 1;
    let skipped = false;
    for (let m = k + 1; m < tokens.length; m++) {
      const x = tokens[m];
      if (x.type === 'punct' && '([{'.includes(x.value)) depth++;
      else if (x.type === 'punct' && ')]}'.includes(x.value)) {
        depth--;
        if (depth === 0) { end = m; break; }
      } else if (depth === 1 && x.type === 'id' && x.value === 'skip' && tokens[m + 1]?.value === ':') {
        skipped = tokens[m + 2]?.value !== 'false';
      }
    }
    calls.push({ name: t.value, title, skipped, pos: t.pos, start: k, end });
  }
  return { calls, tokens };
}

function lineOf(src, pos) {
  let line = 1;
  for (let i = 0; i < pos; i++) if (src.charCodeAt(i) === 10) line++;
  return line;
}

function tagsIn(title) {
  return [...(title ?? '').matchAll(TAG)].map((m) => `T${m[1]}`);
}

function listDart(dir) {
  if (!existsSync(dir)) return [];
  return readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    const p = join(dir, e.name);
    if (e.isDirectory()) return listDart(p);
    return e.name.endsWith('.dart') ? [p] : [];
  }).sort();
}

// Collects the tags of every test title under the scan roots.
// Returns { live: Map<id, [{where, title}]>, mentions: [{id, where, title}] }.
export function collectTags(root, scanRoots = SCAN_ROOTS) {
  const live = new Map();
  const mentions = [];
  for (const r of scanRoots) {
    for (const file of listDart(join(root, r))) {
      const src = readFileSync(file, 'utf8');
      const { calls } = findCalls(src);
      const where = (c) => `${relative(root, file)}:${lineOf(src, c.pos)}`;
      for (const c of calls) {
        const ids = tagsIn(c.title);
        for (const id of ids) mentions.push({ id, where: where(c), title: c.title });
        if (ids.length === 0) continue;
        const inSkipped = calls.some((d) => d !== c && d.skipped && d.start < c.start && c.end < d.end);
        if (c.skipped || inSkipped) continue;
        for (const id of ids) {
          if (!live.has(id)) live.set(id, []);
          live.get(id).push({ where: where(c), title: c.title });
        }
      }
    }
  }
  return { live, mentions };
}

// Runs the whole check. Returns { ok, errors: [string], lines: [string] }.
export function checkThreats(root, { scanRoots = SCAN_ROOTS } = {}) {
  const designFile = join(root, DESIGN_PATH);
  if (!existsSync(designFile)) return { ok: false, errors: [`${DESIGN_PATH} not found`], lines: [] };
  const table = parseThreatTable(readFileSync(designFile, 'utf8'));
  if (table.error) return { ok: false, errors: [table.error], lines: [] };
  const { live, mentions } = collectTags(root, scanRoots);
  const errors = [];
  const lines = [`threat trace: ${table.ids.length} threats in ${DESIGN_PATH} D12`];
  for (const id of table.ids) {
    const hits = live.get(id) ?? [];
    if (hits.length === 0) {
      errors.push(`${id} has no live test tagged with its id`);
      lines.push(`  ${id}  MISSING`);
      continue;
    }
    lines.push(`  ${id}  ${hits.length} test${hits.length === 1 ? '' : 's'}`);
    for (const h of hits) lines.push(`      ${h.where}  ${JSON.stringify(h.title)}`);
  }
  for (const m of mentions) {
    if (!table.ids.includes(m.id)) {
      errors.push(`${m.where} names ${m.id}, which is not a threat in D12 (${JSON.stringify(m.title)})`);
    }
  }
  for (const e of errors) lines.push(`FAIL: ${e}`);
  lines.push(errors.length ? `FAIL: ${errors.length} problem${errors.length === 1 ? '' : 's'}` : 'PASS: every D12 threat has a tagged test');
  return { ok: errors.length === 0, errors, lines };
}

function main(argv) {
  let root = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === '--root' && argv[i + 1]) root = resolve(argv[++i]);
    else {
      console.error(`threat-trace: unknown argument "${argv[i]}"`);
      return 2;
    }
  }
  const r = checkThreats(root);
  console.log(r.lines.join('\n'));
  return r.ok ? 0 : 1;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  process.exit(main(process.argv.slice(2)));
}
