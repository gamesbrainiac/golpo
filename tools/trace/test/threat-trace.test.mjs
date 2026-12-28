import { test } from 'node:test';
import assert from 'node:assert/strict';
import { cpSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { checkThreats, parseThreatTable, findCalls, DESIGN_PATH, SCAN_ROOTS } from '../threat-trace.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '../../..');

const design = (ids) => [
  '# Design', '', '### D11. Something else', '', '| # | x |', '| --- | --- |', '| T99 | not in D12 |', '',
  '### D12. Threat model', '', '| # | Malicious plugin goal | Mitigations | Residual risk |', '| --- | --- | --- | --- |',
  ...ids.map((id) => `| ${id} | goal | mitigation | residual |`), '',
  '### D13. Next', '', '| T77 | after the table |',
].join('\n');

// A scratch repository: the design file (with the given threat ids) and one Dart test file.
function fixture({ ids = ['T1', 'T2'], dart = '', designText } = {}) {
  const dir = mkdtempSync(join(tmpdir(), 'threat-trace-'));
  mkdirSync(join(dir, dirname(DESIGN_PATH)), { recursive: true });
  writeFileSync(join(dir, DESIGN_PATH), designText ?? design(ids));
  const testDir = join(dir, SCAN_ROOTS[0]);
  mkdirSync(testDir, { recursive: true });
  writeFileSync(join(testDir, 'a_test.dart'), dart);
  mkdirSync(join(dir, SCAN_ROOTS[1]), { recursive: true });
  return { dir, cleanup: () => rmSync(dir, { recursive: true, force: true }) };
}

const run = (dart, opts) => {
  const f = fixture({ ...opts, dart });
  try { return checkThreats(f.dir); } finally { f.cleanup(); }
};

test('the real tree: every D12 threat has a tagged live test', () => {
  const r = checkThreats(root);
  assert.equal(r.ok, true, r.lines.join('\n'));
  assert.equal(r.lines.at(-1), 'PASS: every D12 threat has a tagged test');
});

test('the ids are read from the D12 table, not a fixed list', () => {
  assert.deepEqual(parseThreatTable(design(['T1', 'T2', 'T10'])), { ids: ['T1', 'T2', 'T10'] });
});

test('a tag in a live group title or a live test title counts, also an interpolated title', () => {
  const dart = [
    "void main() {",
    "  group('outer (T1)', () {",
    "    test('plain', () {});",
    "  });",
    "  test('${1 + 1} (T2)', () {});",
    "}",
  ].join('\n');
  assert.equal(run(dart).ok, true);
});

test('a threat with no tagged test fails and is named', () => {
  const r = run("void main() { group('x (T1)', () {}); }", { ids: ['T1', 'T2'] });
  assert.equal(r.ok, false);
  assert.match(r.errors.join('\n'), /T2 has no live test tagged with its id/);
});

test('removing a real tag from a copy of the tree fails the check and names the id', () => {
  const dir = mkdtempSync(join(tmpdir(), 'threat-trace-copy-'));
  try {
    mkdirSync(join(dir, dirname(DESIGN_PATH)), { recursive: true });
    cpSync(join(root, DESIGN_PATH), join(dir, DESIGN_PATH));
    for (const r of SCAN_ROOTS) {
      cpSync(join(root, r), join(dir, r), {
        recursive: true,
        filter: (src) => statSync(src).isDirectory() || src.endsWith('.dart'),
      });
    }
    // Strip every T5 tag from the copied titles, as if the tags had been removed.
    const strip = (d) => {
      for (const e of readdirSync(d, { withFileTypes: true })) {
        const p = join(d, e.name);
        if (e.isDirectory()) strip(p);
        else if (p.endsWith('.dart')) {
          const s = readFileSync(p, 'utf8');
          if (/\bT5\b/.test(s)) writeFileSync(p, s.replace(/\bT5\b/g, ''));
        }
      }
    };
    for (const r of SCAN_ROOTS) strip(join(dir, r));
    const result = checkThreats(dir);
    assert.equal(result.ok, false);
    assert.ok(result.errors.some((e) => e.startsWith('T5 has no live test')), result.errors.join('\n'));
    assert.ok(result.lines.includes('FAIL: 1 problem'), result.lines.join('\n'));
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test('a title naming an id that is not in the table fails and names the test', () => {
  const r = run("void main() { test('covers T9 too (T1)', () {}); }", { ids: ['T1'] });
  assert.equal(r.ok, false);
  assert.match(r.errors.join('\n'), /names T9, which is not a threat in D12/);
});

test('a commented-out test does not count', () => {
  const dart = [
    "void main() {",
    "  // test('x (T1)', () {});",
    "  /* group('y (T1)', () {}); */",
    "}",
  ].join('\n');
  const r = run(dart, { ids: ['T1'] });
  assert.equal(r.ok, false);
  assert.match(r.errors.join('\n'), /T1 has no live test/);
});

test('a skipped test does not count, and neither does a test in a skipped group', () => {
  const dart = [
    "void main() {",
    "  test('x (T1)', () {}, skip: 'later');",
    "  group('y (T1)', () {", "    test('z', () {});", "  }, skip: 'later');",
    "}",
  ].join('\n');
  assert.equal(run(dart, { ids: ['T1'] }).ok, false);
});

test('skip: false is not a skip', () => {
  const dart = "void main() { test('x (T1)', () {}, skip: false); }";
  assert.equal(run(dart, { ids: ['T1'] }).ok, true);
});

test('Dart strings with interpolation and quotes do not hide the calls after them', () => {
  const dart = [
    "void main() {",
    "  test('${flag ? 'yes' : 'no'}: plain', () {});",
    "  test('''a triple (T1)''', () {});",
    "  test(r'raw \\ text', () {});",
    "}",
  ].join('\n');
  const calls = findCalls(dart).calls.map((c) => c.title);
  assert.deepEqual(calls, ['${flag ? \'yes\' : \'no\'}: plain', 'a triple (T1)', 'raw \\ text']);
  assert.equal(run(dart, { ids: ['T1'] }).ok, true);
});

test('a table that cannot be found fails', () => {
  const r = run('', { designText: '# Design\n\n### D11. Other\n\n| T1 | x |\n' });
  assert.equal(r.ok, false);
  assert.match(r.errors[0], /no "### D12" heading/);
});

test('a D12 section with no table fails', () => {
  const r = run('', { designText: '### D12. Threat model\n\nNo table here.\n\n### D13. Next\n\n| T1 | x |\n' });
  assert.equal(r.ok, false);
  assert.match(r.errors[0], /no threat table under the D12 heading/);
});

test('a table with no T rows fails', () => {
  const r = run('', { designText: '### D12. Threat model\n\n| # | Goal |\n| --- | --- |\n' });
  assert.equal(r.ok, false);
  assert.match(r.errors[0], /holds no T rows/);
});

test('a missing design file fails', () => {
  const f = fixture({ dart: '' });
  try {
    rmSync(join(f.dir, DESIGN_PATH));
    const r = checkThreats(f.dir);
    assert.equal(r.ok, false);
    assert.match(r.errors[0], /not found/);
  } finally { f.cleanup(); }
});

test('a threat id listed twice fails', () => {
  const r = run('', { designText: design(['T1', 'T1']) });
  assert.equal(r.ok, false);
  assert.match(r.errors[0], /lists T1 twice/);
});
