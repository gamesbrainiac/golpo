import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { test } from 'node:test';
import { CoverageError, applyExclusions, evaluate, formatTable, lineFigures, mergeFiles, normalisePath, parseLcov } from '../lcov.mjs';
import { main, onHostedCi } from '../run.mjs';

const fixtures = join(dirname(fileURLToPath(import.meta.url)), 'fixtures');
const lcov = (file, hits) => `TN:\nSF:${file}\n${hits.map((h, i) => `DA:${i + 1},${h}`).join('\n')}\nend_of_record\n`;

async function run(args, env = {}) {
  const lines = [];
  const code = await main(args, env, (l) => lines.push(l));
  return { code, out: lines.join('\n') };
}
const tmp = () => mkdtempSync(join(tmpdir(), 'golpo-coverage-'));

test('merging: hits of the same file add up, figures count lines once', () => {
  const a = parseLcov(lcov('lib/a.dart', [1, 0, 0]));
  const b = parseLcov(lcov('lib/a.dart', [0, 2, 0]) + lcov('lib/b.dart', [1]));
  const merged = mergeFiles([a, b]);
  assert.deepEqual(lineFigures(merged), { found: 4, hit: 3 });
  assert.equal(merged.get('lib/a.dart').get(2), 2);
});

test('exclusions: generated code does not count', () => {
  const files = parseLcov(lcov('lib/a.dart', [1, 1]) + lcov('lib/db/x.g.dart', [0, 0, 0]) + lcov('dist/index.js', [0]) + lcov('plugins/p/dist/b.js', [0]));
  const { files: kept, excluded } = applyExclusions(files, ['**/*.g.dart', '**/dist/**', 'dist/**']);
  assert.deepEqual([...kept.keys()], ['lib/a.dart']);
  assert.equal(excluded.length, 3);
});

test('paths: package-relative and absolute paths both become repository-relative', () => {
  assert.equal(normalisePath('lib/a.dart', 'app', '/r'), 'app/lib/a.dart');
  assert.equal(normalisePath('/r/packages/x/lib/a.dart', 'packages/x', '/r'), 'packages/x/lib/a.dart');
});

test('broken lcov files are errors that name the line', () => {
  assert.throws(() => parseLcov('SF:a.dart\nDA:1,1\n', 'x.lcov'), /no end_of_record/);
  assert.throws(() => parseLcov('DA:1,1\nend_of_record\n', 'x.lcov'), /x\.lcov:1: DA outside a record/);
  assert.throws(() => parseLcov('SF:a\nDA:one,1\nend_of_record\n', 'x.lcov'), /x\.lcov:2: not a line record/);
  assert.throws(() => parseLcov('SF:a\nSF:b\nend_of_record\n', 'x.lcov'), CoverageError);
  assert.throws(() => parseLcov('garbage\n', 'x.lcov'), /not an lcov line/);
});

const fig = (hit, found = 100) => ({ found, hit });
const base = (core, app) => ({ packages: { core: fig(core), app: fig(app) }, total: fig(core + app, 200) });

test('exactly at the threshold and at the drop limit passes', () => {
  const r = evaluate({ figures: { core: fig(85), app: fig(70) }, thresholds: { core: 85, app: 70 }, baseline: base(86, 71) });
  assert.deepEqual(r.problems, []);
  assert.deepEqual(r.errors, []);
});

test('below the threshold fails and names package, coverage and threshold', () => {
  const r = evaluate({ figures: { core: fig(80), app: fig(90) }, thresholds: { core: 85, app: 70 }, baseline: null });
  assert.equal(r.problems.length, 1);
  assert.match(r.problems[0], /core: coverage 80\.0% is below the threshold 85\.0%/);
});

test('a drop of more than one point against the baseline fails, for a package and for the total', () => {
  const r = evaluate({ figures: { core: fig(88), app: fig(80) }, thresholds: { core: 85, app: 70 }, baseline: base(90, 82) });
  assert.match(r.problems.join('\n'), /core: .*dropped 2\.0 points/);
  assert.match(r.problems.join('\n'), /app: .*dropped 2\.0 points/);
  assert.match(r.problems.join('\n'), /total: .*dropped 2\.0 points/);
});

test('an improvement passes and shows a positive difference', () => {
  const r = evaluate({ figures: { core: fig(95), app: fig(90) }, thresholds: { core: 85, app: 70 }, baseline: base(90, 80) });
  assert.deepEqual(r.problems, []);
  assert.match(formatTable([...r.rows, r.total]), /\+5\.0/);
});

test('a package without a figure, or an empty one, is an error and never 0 percent', () => {
  const missing = evaluate({ figures: { core: fig(90) }, thresholds: { core: 85, app: 70 }, baseline: null });
  assert.match(missing.errors.join('\n'), /app: has a threshold but no coverage figure/);
  const empty = evaluate({ figures: { core: fig(0, 0), app: fig(90) }, thresholds: { core: 85, app: 70 }, baseline: null });
  assert.match(empty.errors.join('\n'), /core: no measurable lines/);
  const unlisted = evaluate({ figures: { core: fig(90), app: fig(90), extra: fig(1) }, thresholds: { core: 85, app: 70 }, baseline: null });
  assert.match(unlisted.errors.join('\n'), /extra: measured but has no threshold/);
});

test('the table has the six columns', () => {
  const r = evaluate({ figures: { core: fig(80), app: fig(90) }, thresholds: { core: 85, app: 70 }, baseline: base(86, 90) });
  const table = formatTable([...r.rows, r.total]).split('\n');
  assert.match(table[0], /package\s+lines covered\s+percent\s+threshold\s+baseline\s+difference/);
  assert.match(table[1], /^core\s+80\/100\s+80\.0%\s+85\.0%\s+86\.0%\s+-6\.0$/);
});

test('main: the fixture drop fails with exit 1 and reports package, coverage and threshold', async () => {
  const r = await run(['--from', join(fixtures, 'drop'), '--config', join(fixtures, 'config.json'), '--thresholds', join(fixtures, 'thresholds.json'), '--baseline', join(fixtures, 'baseline.json'), '--out', tmp()]);
  assert.equal(r.code, 1, r.out);
  assert.match(r.out, /FAIL golpo_core: coverage 80\.0% is below the threshold 85\.0%/);
  assert.match(r.out, /not measured: plugin_sdk/);
});

test('main: steady fixture passes and writes the merged lcov', async () => {
  const out = tmp();
  const r = await run(['--from', join(fixtures, 'steady'), '--config', join(fixtures, 'config.json'), '--thresholds', join(fixtures, 'thresholds.json'), '--baseline', join(fixtures, 'baseline.json'), '--out', out]);
  assert.equal(r.code, 0, r.out);
  assert.match(readFileSync(join(out, 'lcov.info'), 'utf8'), /SF:packages\/golpo_core\/lib\/model\.dart/);
  rmSync(out, { recursive: true });
});

test('main: a missing package lcov file, a broken one and a missing baseline are errors (exit 2 or thrown)', async () => {
  const args = (from, baseline) => ['--from', from, '--config', join(fixtures, 'config.json'), '--thresholds', join(fixtures, 'thresholds.json'), '--baseline', baseline, '--out', tmp()];
  const dir = tmp();
  writeFileSync(join(dir, 'app.lcov'), lcov('lib/a.dart', [1]));
  await assert.rejects(run(args(dir, join(fixtures, 'baseline.json'))), /golpo_core: no lcov file/);
  writeFileSync(join(dir, 'golpo_core.lcov'), 'SF:lib/a.dart\nDA:1,1\n');
  await assert.rejects(run(args(dir, join(fixtures, 'baseline.json'))), /no end_of_record/);
  await assert.rejects(run(args(join(fixtures, 'steady'), join(dir, 'nope.json'))), /does not exist/);
});

test('main: --write-baseline writes figures, which then judge the same run as passing', async () => {
  const dir = tmp();
  const common = ['--from', join(fixtures, 'steady'), '--config', join(fixtures, 'config.json'), '--thresholds', join(fixtures, 'thresholds.json'), '--out', dir];
  const file = join(dir, 'b.json');
  assert.equal((await run([...common, '--write-baseline', '--baseline', file])).code, 0);
  assert.deepEqual(JSON.parse(readFileSync(file, 'utf8')).packages.app, { found: 100, hit: 90 });
  assert.equal((await run([...common, '--baseline', file])).code, 0);
});

test('main: refuses on hosted CI', async () => {
  await assert.rejects(run([], { CI: 'true' }), /never runs on a hosted CI/);
  await assert.rejects(run([], { GITHUB_ACTIONS: 'true' }), /hosted CI/);
  assert.equal(onHostedCi({ CI: 'false' }), false);
  assert.equal(onHostedCi({}), false);
});

test('main: files of other packages in a package\'s lcov do not count for it', async () => {
  const dir = tmp();
  writeFileSync(join(dir, 'golpo_core.lcov'), lcov('lib/a.dart', [1, 1]));
  writeFileSync(join(dir, 'app.lcov'), lcov('lib/main.dart', [1, 0]) + lcov('/x/y/packages/golpo_core/lib/a.dart', [1, 1, 1, 1]).replace('/x/y/', '/'));
  const r = await run(['--from', dir, '--config', join(fixtures, 'config.json'), '--thresholds', join(fixtures, 'thresholds.json'), '--baseline', join(fixtures, 'baseline.json'), '--out', tmp()]);
  assert.match(r.out, /app\s+1\/2\s+50\.0%/);
});
