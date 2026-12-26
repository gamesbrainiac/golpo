// `make coverage` / `make coverage-baseline` (bootstrap-foundation 5.6; docs/ci.md "Coverage").
//
// Runs the Dart and Flutter suites with coverage, one after the other, merges the line coverage into one lcov file and
// prints one table. Developer machine only: the suites hold torrent and debrid tests, so it refuses to run on a hosted CI
// service, and it is in no workflow and not in `make check`.
//
//   node tools/coverage/run.mjs [--baseline <file>] [--write-baseline] [--from <dir>] [--out <dir>] [--config <file>] [--thresholds <file>]
//
//   --baseline <file>   compare with this baseline (default tools/coverage/baseline.json; a missing default file means "no
//                       baseline yet" and is said so; a missing file that was asked for is an error)
//   --write-baseline    write the baseline file from this run instead of judging it (suites must still all pass)
//   --from <dir>        do not run suites: read <dir>/<package>.lcov for every package (fixtures and tests)
//   --out <dir>         where the lcov files go (default build/coverage, git-ignored): <package>.lcov and lcov.info (merged)
// Exit 0 passed, 1 a package is below its threshold or dropped against the baseline, 2 could not measure or refused.
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { CoverageError, applyExclusions, evaluate, formatTable, lineFigures, mergeFiles, normalisePath, parseLcov, toLcov } from './lcov.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const repoRoot = resolve(here, '../..');

/** The same rule as tools/e2e-android/run.mjs, plus the variable GitHub sets. */
export const onHostedCi = (env) => (env.CI && env.CI !== 'false' && env.CI !== '0') || env.GITHUB_ACTIONS === 'true';

const readJson = (file, what) => {
  try {
    return JSON.parse(readFileSync(file, 'utf8'));
  } catch (e) {
    throw new CoverageError(`${what} ${file}: ${e.code === 'ENOENT' ? 'does not exist' : e.message}`);
  }
};

function parseArgs(argv) {
  const o = { writeBaseline: false };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    const val = () => {
      if (i + 1 >= argv.length) throw new CoverageError(`${a} needs a value`);
      return argv[++i];
    };
    if (a === '--baseline') o.baseline = val();
    else if (a === '--write-baseline') o.writeBaseline = true;
    else if (a === '--from') o.from = val();
    else if (a === '--out') o.out = val();
    else if (a === '--config') o.config = val();
    else if (a === '--thresholds') o.thresholds = val();
    else throw new CoverageError(`unknown argument ${a}`);
  }
  return o;
}

/** Run one suite with coverage; returns after it wrote `lcovFile` or throws. */
function runSuite(pkg, lcovFile, env) {
  const dir = join(repoRoot, pkg.dir);
  rmSync(lcovFile, { force: true });
  const tool = pkg.runner === 'flutter' ? 'flutter_cmd test --reporter json --coverage' : 'dart_cmd test --reporter json';
  console.log(`coverage: running ${pkg.name} (${pkg.runner} test) ...`);
  const r = spawnSync(
    'node',
    [
      join(repoRoot, 'tools/test-watch/watch.mjs'), '--label', pkg.name, '--',
      'bash', '-c', `source "$1/tools/lib/toolchain.sh"; cd "$2"; ${tool} --coverage-path "$3"`, 'bash', repoRoot, dir, lcovFile,
    ],
    { stdio: 'inherit', env },
  );
  if (r.status !== 0) throw new CoverageError(`${pkg.name}: the test suite failed (exit ${r.status ?? r.signal}); no figure is better than a wrong one`);
  if (!existsSync(lcovFile)) throw new CoverageError(`${pkg.name}: the suite passed but wrote no lcov file`);
}

export async function main(argv, env = process.env, out = console.log) {
  if (onHostedCi(env)) throw new CoverageError('refused: make coverage runs torrent and debrid tests and never runs on a hosted CI service (CI is set)');
  const o = parseArgs(argv);
  const config = readJson(resolve(o.config ?? join(here, 'config.json')), 'config');
  const thresholds = readJson(resolve(o.thresholds ?? join(here, 'thresholds.json')), 'thresholds');
  const outDir = resolve(o.out ?? join(repoRoot, 'build/coverage'));
  const defaultBaseline = join(here, 'baseline.json');
  const baselineFile = resolve(o.baseline ?? defaultBaseline);
  mkdirSync(outDir, { recursive: true });

  const parsed = [];
  const figures = {};
  const excludedAll = [];
  for (const pkg of config.packages) {
    const lcovFile = o.from ? join(resolve(o.from), `${pkg.name}.lcov`) : join(outDir, `${pkg.name}.lcov`);
    if (o.from) {
      if (!existsSync(lcovFile)) throw new CoverageError(`${pkg.name}: no lcov file ${lcovFile}`);
    } else runSuite(pkg, lcovFile, env);
    const raw = parseLcov(readFileSync(lcovFile, 'utf8'), `${pkg.name}.lcov`);
    const paths = new Map([...raw].map(([f, l]) => [normalisePath(f, pkg.dir, repoRoot), l]));
    // `dart test` reports every package the tests load (a path dependency such as golpo_core), not just the one under test.
    // A file counts only for the package whose folder holds it.
    const own = new Map([...paths].filter(([f]) => f.startsWith(`${pkg.dir}/`)));
    const { files, excluded } = applyExclusions(own, config.exclude.map((e) => e.glob));
    excludedAll.push(...excluded);
    parsed.push(files);
    figures[pkg.name] = lineFigures(files);
  }
  writeFileSync(join(outDir, 'lcov.info'), toLcov(mergeFiles(parsed)));

  let baseline = null;
  let note = null;
  if (!o.writeBaseline) {
    if (existsSync(baselineFile)) baseline = readJson(baselineFile, 'baseline');
    else if (o.baseline) throw new CoverageError(`baseline ${baselineFile}: does not exist`);
    else note = 'no baseline file yet (tools/coverage/baseline.json): the drop is not checked; make coverage-baseline writes it';
  }
  const result = evaluate({ figures, thresholds, baseline });
  out(formatTable([...result.rows, result.total]));
  for (const n of config.notMeasured ?? []) out(`not measured: ${n.name}: ${n.why}`);
  out(`excluded as generated: ${excludedAll.length} file(s); merged lcov: ${join(outDir, 'lcov.info')}`);
  if (note) out(`note: ${note}`);
  if (result.errors.length) {
    for (const e of result.errors) out(`ERROR ${e}`);
    return 2;
  }
  if (o.writeBaseline) {
    const entry = (f) => ({ found: f.found, hit: f.hit });
    const data = { packages: Object.fromEntries(Object.entries(figures).map(([k, f]) => [k, entry(f)])), total: entry(result.total) };
    writeFileSync(baselineFile, `${JSON.stringify(data, null, 2)}\n`);
    out(`baseline written: ${baselineFile}`);
    return 0;
  }
  for (const p of result.problems) out(`FAIL ${p}`);
  out(result.problems.length ? `coverage: FAIL (${result.problems.length} problem(s))` : 'coverage: PASS');
  return result.problems.length ? 1 : 0;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main(process.argv.slice(2)).then(
    (code) => process.exit(code),
    (e) => {
      console.error(e instanceof CoverageError ? `coverage: ERROR ${e.message}` : e);
      process.exit(2);
    },
  );
}
