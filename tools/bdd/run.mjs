#!/usr/bin/env node
// make bdd: runs the domain, widget and tooling BDD suites, always all of them,
// writes the combined result file and prints a readable summary.
//
// Result file: <root>/build/bdd/results.json
//   {
//     generatedAt: ISO timestamp,
//     summary: { total, passed, failed, pending, skipped, undefined, ambiguous },
//     suites: [{
//       suite: 'domain' | 'widget' | 'tooling',
//       summary: { total, passed, failed, pending, skipped, undefined, ambiguous },
//       error: string | null,          // set when the suite could not run
//       results: [{ capability, feature, scenario, file, line, tags,
//                   status, failingStep, message }]
//     }]
//   }
// `capability` is the directory under features/. `status` is one of passed,
// failed, pending, skipped, undefined, ambiguous. `failingStep` is the
// "<Keyword> <text>" of the first step that did not pass, or null.
//
// Exit status: 1 when any scenario is failed, undefined or ambiguous, or a suite
// could not run. Pending tooling scenarios do NOT fail the run yet: task 2.7
// replaces pending with explicit `@wip <task-id>` deferral, after which pending
// should become a failure here too.
//
// Environment overrides (used by the tooling tests, not needed day to day):
//   GOLPO_BDD_ROOT            directory whose features/ is read and whose
//                             build/bdd/results.json is written (default: repo root).
//                             The domain and widget suites always run the repository's
//                             own projects; fixtures should select only `tooling`.
//   GOLPO_BDD_SUITES          comma list of suites to run (default domain,widget,tooling)
//   GOLPO_BDD_TOOLING_IMPORT  comma list of files/globs imported as cucumber support
//                             and steps, replacing tools/test/support and tools/test/steps
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { basename, dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

const REPO = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const ROOT = process.env.GOLPO_BDD_ROOT || REPO;
const SUITES = (process.env.GOLPO_BDD_SUITES || 'domain,widget,tooling').split(',').map((s) => s.trim()).filter(Boolean);
const RESULT_FILE = join(ROOT, 'build', 'bdd', 'results.json');
const STATUSES = ['passed', 'failed', 'pending', 'skipped', 'undefined', 'ambiguous'];
const FAILING = new Set(['failed', 'undefined', 'ambiguous']);

const tmp = mkdtempSync(join(tmpdir(), 'golpo-bdd-'));
process.on('exit', () => rmSync(tmp, { recursive: true, force: true }));

function summarize(results) {
  const s = { total: results.length };
  for (const k of STATUSES) s[k] = results.filter((r) => r.status === k).length;
  return s;
}

/** Run a toolchain command (flutter_cmd / dart_cmd from tools/lib/toolchain.sh) in `cwd`. */
function toolchain(kind, args, cwd, env = {}) {
  const script = `source "${join(REPO, 'tools/lib/toolchain.sh')}"; cd "$1"; shift; ${kind}_cmd "$@"`;
  return spawnSync('bash', ['-c', script, 'bash', cwd, ...args], {
    encoding: 'utf8',
    maxBuffer: 256 * 1024 * 1024,
    env: { ...process.env, ...env },
  });
}

function capabilityOf(file) {
  const m = /(?:^|\/)features\/([^/]+)\//.exec(file);
  return m ? m[1] : '';
}

// ---------------------------------------------------------------- feature files

function featureFiles(dir) {
  if (!existsSync(dir)) return [];
  return readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    const p = join(dir, e.name);
    return e.isDirectory() ? featureFiles(p) : e.name.endsWith('.feature') ? [p] : [];
  });
}

/** Minimal Gherkin read: feature name, tags and per-scenario line, tags and steps. */
function parseFeature(path) {
  const lines = readFileSync(path, 'utf8').split('\n');
  const feature = { name: '', tags: [], scenarios: [] };
  let pending = [];
  let current = null;
  lines.forEach((raw, i) => {
    const t = raw.trim();
    if (t.startsWith('@')) pending.push(...t.split(/\s+/).filter((x) => x.startsWith('@')));
    else if (t.startsWith('Feature:')) {
      feature.name = t.slice(8).trim();
      feature.tags = pending;
      pending = [];
    } else if (/^(Scenario|Scenario Outline|Example):/.test(t)) {
      current = { name: t.replace(/^[^:]+:/, '').trim(), line: i + 1, tags: [...feature.tags, ...pending], steps: [] };
      feature.scenarios.push(current);
      pending = [];
    } else if (/^(Given|When|Then|And|But)\s/.test(t) && current) current.steps.push(t);
    else if (t && !t.startsWith('#')) pending = [];
  });
  return feature;
}

// ------------------------------------------------------------------ domain suite

function runDomain() {
  const out = join(tmp, 'domain.json');
  const r = toolchain('dart', ['test', 'packages/golpo_core'], REPO, { GOLPO_BDD_RESULTS: out });
  if (!existsSync(out)) {
    return { error: `domain suite did not produce results (exit ${r.status})\n${tail(r.stdout + r.stderr)}`, results: [] };
  }
  const doc = JSON.parse(readFileSync(out, 'utf8'));
  const results = doc.results.map((x) => {
    const [first, ...rest] = (x.message || '').split('\n');
    const isStep = /^(Step failed|Undefined step|Ambiguous step):/.test(first);
    return {
      capability: capabilityOf(x.file),
      feature: x.feature,
      scenario: x.scenario,
      file: x.file,
      line: x.line,
      tags: x.tags || [],
      status: x.status,
      failingStep: isStep ? first.replace(/^[^:]+:\s*/, '') : null,
      message: isStep ? rest.join('\n').trim() : x.message || '',
    };
  });
  // The runner output is authoritative; a crashed test process with no failures is an error.
  const failedTests = r.status !== 0 && !results.some((x) => FAILING.has(x.status));
  return { error: failedTests ? `domain suite exited ${r.status}\n${tail(r.stdout + r.stderr)}` : null, results };
}

// ------------------------------------------------------------------ widget suite

function runWidget() {
  const check = spawnSync('bash', [join(REPO, 'tools/bdd/sync-features.sh'), '--check'], { encoding: 'utf8' });
  if (check.status !== 0) {
    return {
      error: `widget feature copies are stale (run: tools/bdd/sync-features.sh)\n${tail(check.stdout + check.stderr)}`,
      results: [],
    };
  }
  const app = join(REPO, 'app');
  const r = toolchain('flutter', ['test', '--reporter', 'json', 'test/bdd'], app);
  const events = (r.stdout || '').split('\n').flatMap((l) => {
    try {
      return [JSON.parse(l)];
    } catch {
      return [];
    }
  });
  const tests = new Map();
  for (const e of events) {
    if (e.type === 'testStart') tests.set(e.test.id, { name: e.test.name, hidden: false, errors: [], prints: [] });
    else if (e.type === 'error') {
      const t = tests.get(e.testID);
      if (t) t.errors.push({ error: e.error, stack: e.stackTrace });
    } else if (e.type === 'print') {
      tests.get(e.testID)?.prints.push(e.message);
    } else if (e.type === 'testDone') {
      const t = tests.get(e.testID);
      if (t) Object.assign(t, { hidden: e.hidden, skipped: e.skipped, result: e.result });
    }
  }
  const broken = [...tests.values()].filter((t) => t.hidden && t.result !== 'success');
  if (broken.length) {
    return { error: `widget tests could not load\n${broken.map((t) => `${t.name}: ${t.errors[0]?.error ?? ''}`).join('\n')}`, results: [] };
  }
  const visible = [...tests.values()].filter((t) => !t.hidden);
  const results = [];
  for (const file of featureFiles(join(ROOT, 'features'))) {
    const feature = parseFeature(file);
    if (!feature.tags.includes('@widget')) continue;
    const rel = relative(ROOT, file);
    const copy = join(REPO, 'app/test/bdd/features', relative(join(ROOT, 'features'), file));
    const generated = copy.replace(/\.feature$/, '_test.dart');
    for (const sc of feature.scenarios) {
      const t = visible.find((x) => x.name === `${feature.name} ${sc.name}`);
      const base = { capability: capabilityOf(rel), feature: feature.name, scenario: sc.name, file: rel, line: sc.line, tags: sc.tags, failingStep: null, message: '' };
      if (!t) results.push({ ...base, status: 'undefined', message: 'no generated widget test ran for this scenario' });
      else if (t.skipped) results.push({ ...base, status: 'skipped' });
      else if (t.result === 'success') results.push({ ...base, status: 'passed' });
      else {
        // flutter_test reports the assertion text in a print event ("exception logs above").
        const log = t.prints.find((p) => p.includes('EXCEPTION CAUGHT')) ?? '';
        const thrown = /thrown running a test:\n([\s\S]*?)\n\nWhen the exception was thrown/.exec(log);
        const err = t.errors[0] ?? { error: `test ${t.result}`, stack: '' };
        results.push({
          ...base,
          status: 'failed',
          failingStep: widgetFailingStep(generated, sc, t.name, log || err.stack),
          message: (thrown ? thrown[1] : err.error).trim(),
        });
      }
    }
  }
  const unknown = r.status !== 0 && !results.some((x) => FAILING.has(x.status));
  return { error: unknown ? `widget suite exited ${r.status}\n${tail(r.stdout + r.stderr)}` : null, results };
}

/** Maps the failing line in a generated *_test.dart back to the scenario step by statement order. */
function widgetFailingStep(generated, scenario, fullName, stack) {
  if (!existsSync(generated)) return null;
  const m = new RegExp(`${basename(generated).replace('.', '\\.')}:(\\d+):`).exec(stack || '');
  if (!m) return null;
  const lines = readFileSync(generated, 'utf8').split('\n');
  const title = fullName.slice(fullName.indexOf(scenario.name));
  const start = lines.findIndex((l) => l.includes(`'''${title}'''`));
  if (start < 0) return null;
  let idx = -1;
  for (let i = start + 1; i < lines.length; i++) {
    if (/^\s*\}\);/.test(lines[i])) break;
    if (/^\s*await /.test(lines[i])) idx++;
    if (i + 1 === Number(m[1])) return scenario.steps[idx] ?? null;
  }
  return null;
}

// ----------------------------------------------------------------- tooling suite

const STATUS_RANK = ['PASSED', 'SKIPPED', 'PENDING', 'UNDEFINED', 'AMBIGUOUS', 'FAILED'];

function runTooling() {
  const toolsDir = join(REPO, 'tools');
  const messages = join(tmp, 'tooling.ndjson');
  const config = 'bdd/cucumber.empty.cjs'; // cucumber resolves it against cwd (tools/)
  const imports = process.env.GOLPO_BDD_TOOLING_IMPORT
    ? process.env.GOLPO_BDD_TOOLING_IMPORT.split(',')
    : [join(toolsDir, 'test/support/**/*.js'), join(toolsDir, 'test/steps/**/*.js')];
  const args = ['--config', config, '--tags', '@tooling', '--format', `message:${messages}`];
  for (const i of imports) args.push('--import', i);
  args.push(...featureFiles(join(ROOT, 'features')));
  const r = spawnSync(join(toolsDir, 'node_modules/.bin/cucumber-js'), args, { cwd: toolsDir, encoding: 'utf8' });
  if (!existsSync(messages)) return { error: `tooling suite did not produce results (exit ${r.status})\n${tail(r.stdout + r.stderr)}`, results: [] };

  const docs = new Map();
  const pickles = new Map();
  const testCases = new Map();
  const started = new Map();
  const stepResults = new Map();
  const order = [];
  for (const line of readFileSync(messages, 'utf8').split('\n')) {
    if (!line.trim()) continue;
    const e = JSON.parse(line);
    if (e.gherkinDocument) docs.set(e.gherkinDocument.uri, e.gherkinDocument);
    else if (e.pickle) pickles.set(e.pickle.id, e.pickle);
    else if (e.testCase) testCases.set(e.testCase.id, e.testCase);
    else if (e.testCaseStarted) {
      started.set(e.testCaseStarted.id, e.testCaseStarted);
      stepResults.set(e.testCaseStarted.id, []);
      order.push(e.testCaseStarted.id);
    } else if (e.testStepFinished) stepResults.get(e.testStepFinished.testCaseStartedId)?.push(e.testStepFinished);
  }
  const results = [];
  for (const id of order) {
    const tc = testCases.get(started.get(id).testCaseId);
    const pickle = pickles.get(tc.pickleId);
    const doc = docs.get(pickle.uri);
    const uri = relative(ROOT, join(toolsDir, pickle.uri)); // cucumber reports uris relative to its cwd
    const astIndex = new Map();
    const scenarioNodes = new Map();
    for (const child of doc.feature.children) {
      const nodes = child.scenario ? [child.scenario] : [];
      for (const n of nodes) {
        scenarioNodes.set(n.id, n);
        for (const s of n.steps) astIndex.set(s.id, s);
      }
    }
    const scenario = scenarioNodes.get(pickle.astNodeIds[0]);
    const pickleStepAst = new Map(pickle.steps.map((s) => [s.id, s]));
    const stepOf = new Map(tc.testSteps.map((s) => [s.id, s]));
    const finished = stepResults.get(id);
    let worst = 'PASSED';
    let bad = null;
    for (const f of finished) {
      if (STATUS_RANK.indexOf(f.testStepResult.status) > STATUS_RANK.indexOf(worst)) {
        worst = f.testStepResult.status;
        bad = f;
      }
    }
    let failingStep = null;
    let message = '';
    if (bad && worst !== 'SKIPPED') {
      const ts = stepOf.get(bad.testStepId);
      const ps = ts?.pickleStepId ? pickleStepAst.get(ts.pickleStepId) : null;
      const node = ps ? astIndex.get(ps.astNodeIds[0]) : null;
      failingStep = ps ? `${(node?.keyword ?? '').trim()} ${ps.text}`.trim() : null;
      message = (bad.testStepResult.message || '').trim();
    }
    results.push({
      capability: capabilityOf(uri),
      feature: doc.feature.name,
      scenario: pickle.name,
      file: uri,
      line: scenario?.location.line ?? 0,
      tags: pickle.tags.map((t) => t.name),
      status: worst.toLowerCase(),
      failingStep,
      message,
    });
  }
  return { error: null, results };
}

// ---------------------------------------------------------------------- output

function tail(text, n = 40) {
  return text.trim().split('\n').slice(-n).join('\n');
}

function counts(s) {
  const parts = STATUSES.filter((k) => s[k] > 0).map((k) => `${s[k]} ${k}`);
  return parts.length ? parts.join(', ') : 'none';
}

function indent(text, pad) {
  return text.split('\n').map((l) => pad + l).join('\n');
}

function resultPath() {
  const rel = relative(process.cwd(), RESULT_FILE);
  return rel.startsWith('..') ? RESULT_FILE : rel;
}

function printSummary(doc) {
  const out = [];
  for (const suite of doc.suites) {
    out.push(`${suite.suite} suite: ${suite.error ? 'COULD NOT RUN' : counts(suite.summary)}`);
    if (suite.error) out.push(indent(suite.error, '    '));
    const byFeature = new Map();
    for (const r of suite.results) {
      const key = `${r.capability}/${r.feature}`;
      byFeature.set(key, [...(byFeature.get(key) ?? []), r]);
    }
    for (const [key, rs] of byFeature) out.push(`  ${key}: ${counts(summarize(rs))}`);
  }
  const notPassing = doc.suites.flatMap((s) => s.results.filter((r) => r.status !== 'passed').map((r) => ({ suite: s.suite, ...r })));
  if (notPassing.length) {
    out.push('', 'Not passing:');
    for (const r of notPassing) {
      out.push(`  [${r.status.toUpperCase()}] ${r.suite}: ${r.feature} / ${r.scenario} (${r.file}:${r.line})`);
      if (r.failingStep) out.push(`      step: ${r.failingStep}`);
      if (r.message) out.push(indent(r.message, '      '));
    }
  }
  const s = doc.summary;
  out.push('', `Total: ${s.total} scenarios: ${counts(s)}`, `Results: ${resultPath()}`);
  return out.join('\n');
}

const runners = { domain: runDomain, widget: runWidget, tooling: runTooling };
const suites = [];
for (const name of SUITES) {
  let outcome;
  try {
    if (!runners[name]) throw new Error(`unknown suite "${name}"`);
    outcome = runners[name]();
  } catch (e) {
    outcome = { error: `suite crashed: ${e.stack || e}`, results: [] };
  }
  suites.push({ suite: name, summary: summarize(outcome.results), error: outcome.error, results: outcome.results });
}
const all = suites.flatMap((s) => s.results);
const doc = { generatedAt: new Date().toISOString(), summary: summarize(all), suites };
mkdirSync(dirname(RESULT_FILE), { recursive: true });
writeFileSync(RESULT_FILE, `${JSON.stringify(doc, null, 2)}\n`);
console.log(printSummary(doc));
const failed = suites.some((s) => s.error) || all.some((r) => FAILING.has(r.status));
console.log(failed ? 'bdd: FAIL' : 'bdd: PASS');
process.exit(failed ? 1 : 0);
