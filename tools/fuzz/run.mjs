// `make fuzz`: every fuzz test of the repository, each under a time budget, with fresh seeds (add-plugin-runtime
// task 1.10; docs/ci.md, "Fuzz tests"). It runs on a developer's machine before a release and after a change to a
// parser or to the sandbox shim, never on a CI service and never in `make check`.
//
//   FUZZ_MINUTES=15   the budget of EACH fuzz test (default 15; `--minutes` does the same)
//   FUZZ_SEED_BASE=n  start every test at seed n instead of a random one (to repeat a run)
//
// A fuzz test is a Dart test file tagged `fuzz` (`@Tags(['fuzz'])` before `library;`). Each is run in its package
// as `dart test <file> --tags fuzz` (`flutter test` for a Flutter package) with FUZZ_BUDGET_SECONDS and
// FUZZ_SEED_BASE in the environment (test/fuzz/fuzz_support.dart of golpo_plugin_host reads them) and must print
// one `FUZZ-RESULT name=... cases=N seeds=a..b duration=Ts failures=K status=PASS|FAIL` line. A test that exits
// non-zero, prints no such line, reports a failure or outlives its budget by more than the grace time is a FAIL;
// finding no fuzz test at all is a failure too (discovery must not rot silently).
//
// Exit status: 0 every test passed, 1 one failed (or none found), 2 refused (bad FUZZ_MINUTES).
//
// For the tests of this tool: GOLPO_FUZZ_ROOT (the tree to search), GOLPO_FUZZ_COMMAND (a shell command run as
// `<command> <test file> <package dir>` in place of dart test), GOLPO_FUZZ_GRACE_SECONDS (default 120).
import { spawn } from 'node:child_process';
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const repoRoot = resolve(here, '../..');
const env = process.env;
const root = resolve(env.GOLPO_FUZZ_ROOT ?? repoRoot);
const SKIP = new Set(['node_modules', '.dart_tool', 'build', '.git', '.claude', '.fvm', '.gradle', 'Pods', '.idea']);
const TAG = /@Tags\(\s*\[[^\]]*['"]fuzz['"][^\]]*\]\s*\)/;

export function findFuzzTests(dir = root) {
  const found = [];
  const walk = (d) => {
    for (const name of readdirSync(d).sort()) {
      if (SKIP.has(name)) continue;
      const path = join(d, name);
      const st = statSync(path, { throwIfNoEntry: false });
      if (!st) continue;
      if (st.isDirectory()) walk(path);
      else if (name.endsWith('_test.dart') && TAG.test(readFileSync(path, 'utf8').slice(0, 4096))) found.push(path);
    }
  };
  walk(dir);
  return found;
}

function packageOf(file) {
  for (let d = dirname(file); d.startsWith(root); d = dirname(d)) {
    if (existsSync(join(d, 'pubspec.yaml'))) return d;
    if (d === root) break;
  }
  return dirname(file);
}

const isFlutter = (pkg) => /sdk:\s*flutter/.test(readFileSync(join(pkg, 'pubspec.yaml'), 'utf8'));

function commandFor(file, pkg) {
  if (env.GOLPO_FUZZ_COMMAND) return ['sh', ['-c', `${env.GOLPO_FUZZ_COMMAND} "$@"`, 'sh', file, pkg]];
  const tool = isFlutter(pkg) ? 'flutter_cmd test' : 'dart_cmd test';
  return [
    'bash',
    ['-c', `source "$1/tools/lib/toolchain.sh"; shift; ${tool} "$@"`, 'bash', repoRoot, relative(pkg, file), '--tags', 'fuzz'],
  ];
}

/**
 * A test that dies without its result line (a native crash, an abort) leaves the journal of its case behind:
 * `build/fuzz/<name>-current-seed.txt` (written by fuzz_support.dart before every case) and, for some tests, files
 * `<name>-current-*` with the input of that case. Returns what a crash report needs: the seed and those files.
 */
function crashJournal(pkg, since) {
  const dir = join(pkg, 'build/fuzz');
  if (!existsSync(dir)) return [];
  const found = [];
  for (const name of readdirSync(dir).sort()) {
    const m = /^(.+)-current-seed\.txt$/.exec(name);
    if (!m) continue;
    const st = statSync(join(dir, name), { throwIfNoEntry: false });
    if (!st || st.mtimeMs < since - 1000) continue; // left by an older run
    const seed = readFileSync(join(dir, name), 'utf8').trim();
    const files = readdirSync(dir).filter((f) => f.startsWith(`${m[1]}-current-`) && f !== name).map((f) => join(dir, f));
    found.push({ name: m[1], seed, files });
  }
  return found;
}

/** Ends the running test with everything it started: it has a process group of its own, which Ctrl-C does not reach. */
let endRunning = () => {};

function runOne(file, minutes, seedBase, graceSeconds) {
  const pkg = packageOf(file);
  const [cmd, args] = commandFor(file, pkg);
  const budgetSeconds = Math.max(1, Math.round(minutes * 60));
  const limitMs = budgetSeconds * 1000 + graceSeconds * 1000;
  return new Promise((done) => {
    const started = Date.now();
    const child = spawn(cmd, args, {
      cwd: pkg,
      detached: true,
      stdio: ['ignore', 'pipe', 'pipe'],
      env: { ...env, FUZZ_BUDGET_SECONDS: String(budgetSeconds), FUZZ_SEED_BASE: String(seedBase), FUZZ_SEED: '' },
    });
    const lines = [];
    let result = null;
    const failures = [];
    let timedOut = false;
    const onData = (buf) => {
      for (const line of buf.toString().split('\n')) {
        if (!line.trim()) continue;
        process.stdout.write(`  | ${line}\n`);
        lines.push(line);
        if (lines.length > 400) lines.shift();
        const m = /FUZZ-RESULT name=(\S+) cases=(\d+) seeds=(-?\d+)\.\.(-?\d+) duration=([\d.]+)s failures=(\d+) status=(PASS|FAIL)/.exec(line);
        if (m) result = { name: m[1], cases: Number(m[2]), first: m[3], last: m[4], duration: m[5], failures: Number(m[6]), status: m[7] };
        if (line.includes('FUZZ-FAILURE')) failures.push(line.trim());
      }
    };
    child.stdout.on('data', onData);
    child.stderr.on('data', onData);
    const killGroup = (signal) => {
      try {
        process.kill(-child.pid, signal);
      } catch {
        /* already gone */
      }
    };
    endRunning = () => killGroup('SIGKILL');
    const timer = setTimeout(() => {
      timedOut = true;
      killGroup('SIGTERM');
      setTimeout(() => killGroup('SIGKILL'), 2000).unref();
    }, limitMs);
    child.on('close', (code) => {
      clearTimeout(timer);
      endRunning = () => {};
      killGroup('SIGKILL'); // anything the test left behind in its own process group
      const seconds = ((Date.now() - started) / 1000).toFixed(1);
      let why = null;
      if (timedOut) why = `did not stop within its budget of ${budgetSeconds} s plus ${graceSeconds} s grace; killed`;
      else if (!result) why = `exit ${code} and no FUZZ-RESULT line (the test did not run its cases)`;
      else if (result.status !== 'PASS' || result.failures > 0) why = `${result.failures} failing case(s)`;
      else if (code !== 0) why = `exit ${code}`;
      else if (result.cases === 0) why = 'ran no case';
      const died = why && !result && !timedOut ? crashJournal(pkg, started) : [];
      done({ file, seconds, result, failures, why, tail: lines.slice(-30), seedBase, died });
    });
  });
}

async function main() {
  const raw = process.argv.includes('--minutes') ? process.argv[process.argv.indexOf('--minutes') + 1] : env.FUZZ_MINUTES;
  const minutes = raw === undefined || raw === '' ? 15 : Number(raw);
  if (!Number.isFinite(minutes) || minutes <= 0 || minutes > 600) {
    console.error(`refused: FUZZ_MINUTES must be a number of minutes above 0 and at most 600, not "${raw}"`);
    return 2;
  }
  const grace = Number(env.GOLPO_FUZZ_GRACE_SECONDS ?? 120);
  const files = findFuzzTests();
  if (files.length === 0) {
    console.error(`FAIL: no fuzz test found under ${root} (a Dart test tagged @Tags(['fuzz']))`);
    return 1;
  }
  console.log(`make fuzz: ${files.length} fuzz test(s), ${minutes} minute(s) each`);
  const outcomes = [];
  for (const file of files) {
    const seedBase = env.FUZZ_SEED_BASE ? Number(env.FUZZ_SEED_BASE) : 1 + Math.floor(Math.random() * 2_000_000_000);
    console.log(`\n== ${relative(root, file)} (seeds from ${seedBase}) ==`);
    outcomes.push(await runOne(file, minutes, seedBase, grace));
  }
  console.log('\nmake fuzz summary');
  let failed = 0;
  for (const o of outcomes) {
    const rel = relative(root, o.file);
    if (o.why) {
      failed++;
      const r = o.result;
      console.log(`FAIL ${rel}: ${o.why}${r ? ` (cases=${r.cases} seeds=${r.first}..${r.last} duration=${r.duration}s)` : ` (seeds from ${o.seedBase}, ${o.seconds}s)`}`);
      for (const f of o.failures.slice(0, 10)) console.log(`     ${f}`);
      if (!o.result) for (const l of o.tail.slice(-12)) console.log(`     ${l}`);
      for (const d of o.died) {
        console.log(`     the process died while running seed ${d.seed} of ${d.name} (replay: FUZZ_SEED=${d.seed})`);
        for (const f of d.files) console.log(`     case file: ${relative(root, f)}`);
      }
      console.log(`     replay one case: cd ${relative(root, packageOf(o.file)) || '.'} && FUZZ_SEED=<seed> fvm dart test ${relative(packageOf(o.file), o.file)} --tags fuzz`);
    } else {
      const r = o.result;
      console.log(`PASS ${rel}: cases=${r.cases} seeds=${r.first}..${r.last} duration=${r.duration}s`);
    }
  }
  console.log(failed === 0 ? `\nPASS make fuzz (${outcomes.length} test(s))` : `\nFAIL make fuzz (${failed} of ${outcomes.length} failed)`);
  return failed === 0 ? 0 : 1;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  for (const [signal, status] of [['SIGINT', 130], ['SIGTERM', 143]]) {
    process.on(signal, () => {
      endRunning();
      process.exit(status);
    });
  }
  main().then((code) => process.exit(code));
}
