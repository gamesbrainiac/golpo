#!/usr/bin/env node
// make bdd: runs the domain, widget and tooling BDD suites, always all of them,
// writes the combined result file and prints a readable summary.
//
// Result file: <root>/build/bdd/results.json
//   {
//     generatedAt: ISO timestamp,
//     summary: { total, passed, failed, pending, skipped, undefined, ambiguous,
//                deferred, ownerRun, hostSkipped },
//     suites: [{
//       suite: 'domain' | 'widget' | 'tooling',
//       summary: { total, passed, failed, pending, skipped, undefined, ambiguous },
//       error: string | null,          // set when the suite could not run
//       results: [{ capability, feature, scenario, file, line, tags,
//                   status, taskId, failingStep, message }]
//     }]
//   }
// `capability` is the directory under features/. `status` is one of passed,
// failed, pending, skipped, undefined, ambiguous. `failingStep` is the
// "<Keyword> <text>" of the first step that did not pass, or null.
// Tag rules (tools/bdd/tags.mjs) add three statuses, set from the scenario tags:
// `deferred` (@wip, with `taskId`), `owner-run` (@owner-run) and `host-skipped`
// (@host while GOLPO_IN_CONTAINER=1). None of them is executed.
//
// Exit status: 1 when any scenario is failed, pending, undefined or ambiguous, a
// suite could not run, or a feature has a tag error (@wip without a task id, or no layer tag).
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
import { classify, featureTagErrors, fromStrings, inContainer } from './tags.mjs';
import { findFeatureFiles, readFeatureFile } from '../trace/parse-feature.mjs';

const REPO = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const ROOT = process.env.GOLPO_BDD_ROOT || REPO;
const SUITES = (process.env.GOLPO_BDD_SUITES || 'domain,widget,tooling').split(',').map((s) => s.trim()).filter(Boolean);
const RESULT_FILE = join(ROOT, 'build', 'bdd', 'results.json');
const CONTAINER = inContainer();
// status -> summary key
const STATUS_KEYS = {
  passed: 'passed', failed: 'failed', pending: 'pending', skipped: 'skipped', undefined: 'undefined',
  ambiguous: 'ambiguous', deferred: 'deferred', 'owner-run': 'ownerRun', 'host-skipped': 'hostSkipped',
};
const STATUSES = Object.keys(STATUS_KEYS);
const FAILING = new Set(['failed', 'pending', 'undefined', 'ambiguous']);
const KIND_STATUS = { deferred: 'deferred', 'owner-run': 'owner-run', 'host-only': 'host-skipped' };

const tmp = mkdtempSync(join(tmpdir(), 'golpo-bdd-'));
process.on('exit', () => rmSync(tmp, { recursive: true, force: true }));

function summarize(results) {
  const s = { total: results.length };
  for (const [status, key] of Object.entries(STATUS_KEYS)) s[key] = results.filter((r) => r.status === status).length;
  return s;
}

/** Tags of a parsed feature scenario as strings ('@wip', '@FND-208'). */
function tagStrings(tags) {
  return tags.flatMap((t) => [`@${t.name}`, ...(t.value ? [`@${t.value}`] : [])]);
}

/**
 * Applies the shared tag rules to a suite result that was not executed (status
 * skipped): deferred, owner-run and host-skipped scenarios get their own status.
 */
function relabel(result) {
  const c = classify(fromStrings(result.tags), { container: CONTAINER });
  if (c.kind === 'run' || result.status !== 'skipped') return { taskId: null, ...result };
  return { ...result, status: KIND_STATUS[c.kind], taskId: c.taskId };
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

/** Steps per scenario, keyed by the scenario's line (used to map widget failures back to a step). */
function stepsByLine(path) {
  const steps = new Map();
  let current = null;
  readFileSync(path, 'utf8').split('\n').forEach((raw, i) => {
    const t = raw.trim();
    if (/^(Scenario|Scenario Outline|Example):/.test(t)) steps.set(i + 1, (current = []));
    else if (/^(Given|When|Then|And|But)\s/.test(t) && current) current.push(t);
  });
  return steps;
}

/** Fails fast on tag mistakes in any feature file (tools/bdd/tags.mjs: `@wip` needs a task id, a layer tag is needed). */
function tagErrors() {
  const errors = [];
  for (const file of findFeatureFiles(ROOT)) {
    const feature = readFeatureFile(file);
    for (const sc of feature.scenarios) {
      for (const message of featureTagErrors(sc.tags)) errors.push(`${relative(ROOT, file)}:${sc.line}: ${sc.name}: ${message}`);
    }
  }
  return errors;
}

// ------------------------------------------------------------------ domain suite

// Packages that each run a share of the @domain scenarios; `domainSuiteOf` in
// packages/golpo_bdd assigns every feature file to exactly one of them.
const DOMAIN_PACKAGES = ['packages/golpo_core', 'packages/golpo_plugin_host'];

function runDomain() {
  const parts = DOMAIN_PACKAGES.map(runDomainPackage);
  const errors = parts.filter((p) => p.error).map((p) => p.error);
  return { error: errors.length ? errors.join('\n') : null, results: parts.flatMap((p) => p.results) };
}

function runDomainPackage(pkg) {
  const out = join(tmp, `domain-${basename(pkg)}.json`);
  // -x fuzz: fuzz tests (tagged `fuzz`) run only under make fuzz (add-plugin-runtime 1.10).
  const r = toolchain('dart', ['test', '-x', 'fuzz', pkg], REPO, { GOLPO_BDD_RESULTS: out });
  if (!existsSync(out)) {
    return { error: `domain suite (${pkg}) did not produce results (exit ${r.status})\n${tail(r.stdout + r.stderr)}`, results: [] };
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
  return { error: failedTests ? `domain suite (${pkg}) exited ${r.status}\n${tail(r.stdout + r.stderr)}` : null, results };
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
  const excluded = CONTAINER ? 'wip || owner-run || host' : 'wip || owner-run';
  // Through the test-run watchdog (FND-717): live compact progress in the gate log (this run used to be
  // silent for minutes, longer than CI's no-output limit allows) and the stuck tests named after 5
  // minutes without a test event. The watchdog writes the reporter events to a file for the parse below.
  const eventsFile = join(tmp, 'widget.ndjson');
  const script = `source "${join(REPO, 'tools/lib/toolchain.sh')}"; cd "$1"; shift; flutter_cmd "$@"`;
  const r = spawnSync(
    process.execPath,
    [join(REPO, 'tools/test-watch/watch.mjs'), '--label', 'bdd widget', '--json-out', eventsFile, '--',
      'bash', '-c', script, 'bash', app, 'test', '--reporter', 'json', '--exclude-tags', excluded, 'test/bdd'],
    { encoding: 'utf8', stdio: ['ignore', 'inherit', 'pipe'], maxBuffer: 256 * 1024 * 1024 },
  );
  r.stdout = existsSync(eventsFile) ? readFileSync(eventsFile, 'utf8') : '';
  const events = r.stdout.split('\n').flatMap((l) => {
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
    const feature = readFeatureFile(file);
    if (!feature.tags.some((t) => t.name === 'widget')) continue;
    const steps = stepsByLine(file);
    const rel = relative(ROOT, file);
    const copy = join(REPO, 'app/test/bdd/features', relative(join(ROOT, 'features'), file));
    const generated = copy.replace(/\.feature$/, '_test.dart');
    for (const sc of feature.scenarios) {
      const t = visible.find((x) => x.name === `${feature.name} ${sc.name}`);
      const tags = tagStrings(sc.tags);
      const base = { capability: capabilityOf(rel), feature: feature.name, scenario: sc.name, file: rel, line: sc.line, tags, failingStep: null, message: '' };
      // Deferred, owner-run and (in the container) host-only scenarios are excluded by tag, so no test ran.
      if (!t && classify(sc.tags, { container: CONTAINER }).kind !== 'run') results.push({ ...base, status: 'skipped' });
      else if (!t) results.push({ ...base, status: 'undefined', message: 'no generated widget test ran for this scenario' });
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
          failingStep: widgetFailingStep(generated, { name: sc.name, steps: steps.get(sc.line) ?? [] }, t.name, log || err.stack),
          message: (thrown ? thrown[1] : err.error).trim(),
        });
      }
    }
  }
  // flutter test exits 79 when every scenario was excluded by tag; that is not an error.
  const unknown = r.status !== 0 && r.status !== 79 && !results.some((x) => FAILING.has(x.status));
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
  imports.push(join(toolsDir, 'bdd/tooling-skip.js')); // skips deferred scenarios before any step runs
  // The heartbeat formatter prints a short progress line on stdout about every 30 s (FND-717): this run
  // used to be silent for minutes, longer than CI's no-output limit allows.
  const args = ['--config', config, '--tags', '@tooling', '--format', `message:${messages}`, '--format', './bdd/heartbeat-formatter.cjs'];
  for (const i of imports) args.push('--import', i);
  args.push(...featureFiles(join(ROOT, 'features')));
  const r = spawnSync(join(toolsDir, 'node_modules/.bin/cucumber-js'), args, {
    cwd: toolsDir,
    encoding: 'utf8',
    stdio: ['ignore', 'inherit', 'pipe'],
  });
  r.stdout = '';
  if (!existsSync(messages)) return { error: `tooling suite did not produce results (exit ${r.status})\n${tail(r.stdout + r.stderr)}`, results: [] };

  const docs = new Map();
  const pickles = new Map();
  const testCases = new Map();
  const definitions = new Map();
  const started = new Map();
  const stepResults = new Map();
  const order = [];
  for (const line of readFileSync(messages, 'utf8').split('\n')) {
    if (!line.trim()) continue;
    const e = JSON.parse(line);
    if (e.gherkinDocument) docs.set(e.gherkinDocument.uri, e.gherkinDocument);
    else if (e.pickle) pickles.set(e.pickle.id, e.pickle);
    else if (e.stepDefinition) definitions.set(e.stepDefinition.id, e.stepDefinition);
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
      if (worst === 'AMBIGUOUS' && !message) {
        // cucumber reports no text for ambiguity; name every matching definition instead.
        const defs = (ts?.stepDefinitionIds ?? []).map((d) => definitions.get(d)).filter(Boolean);
        message = `Ambiguous step: ${defs.length} step definitions match\n${defs
          .map((d) => `  ${d.pattern.source} (${relative(ROOT, join(toolsDir, d.sourceReference.uri))}:${d.sourceReference.location.line})`)
          .join('\n')}`;
      }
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
  const parts = STATUSES.filter((k) => s[STATUS_KEYS[k]] > 0).map((k) => `${s[STATUS_KEYS[k]]} ${k}`);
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
  const named = doc.suites.flatMap((s) => s.results.map((r) => ({ suite: s.suite, ...r })));
  const listed = (status) => named.filter((r) => r.status === status);
  const deferred = listed('deferred');
  if (deferred.length) {
    out.push('', `Deferred (@wip), ${deferred.length}:`);
    const byTask = new Map();
    for (const r of deferred) byTask.set(r.taskId ?? '(no task id)', [...(byTask.get(r.taskId ?? '(no task id)') ?? []), r]);
    for (const [task, rs] of [...byTask].sort(([a], [b]) => a.localeCompare(b))) {
      out.push(`  ${task}:`);
      for (const r of rs) out.push(`    ${r.suite}: ${r.feature} / ${r.scenario} (${r.file}:${r.line})`);
    }
  }
  for (const [status, title] of [['owner-run', 'Owner-run (@owner-run)'], ['host-skipped', 'Skipped (host-only, @host in the container)']]) {
    const rs = listed(status);
    if (!rs.length) continue;
    out.push('', `${title}, ${rs.length}:`);
    for (const r of rs) out.push(`  ${r.suite}: ${r.feature} / ${r.scenario} (${r.file}:${r.line})`);
  }
  const quiet = new Set(['passed', 'deferred', 'owner-run', 'host-skipped']);
  const notPassing = named.filter((r) => !quiet.has(r.status));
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

const badTags = tagErrors();
if (badTags.length) {
  console.log(`Tag errors:\n${badTags.map((e) => `  ${e}`).join('\n')}\nbdd: FAIL`);
  process.exit(1);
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
  const results = outcome.results.map(relabel);
  suites.push({ suite: name, summary: summarize(results), error: outcome.error, results });
}
const all = suites.flatMap((s) => s.results);
const doc = { generatedAt: new Date().toISOString(), summary: summarize(all), suites };
mkdirSync(dirname(RESULT_FILE), { recursive: true });
writeFileSync(RESULT_FILE, `${JSON.stringify(doc, null, 2)}\n`);
console.log(printSummary(doc));
const failed = suites.some((s) => s.error) || all.some((r) => FAILING.has(r.status));
console.log(failed ? 'bdd: FAIL' : 'bdd: PASS');
process.exit(failed ? 1 : 0);
