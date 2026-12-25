// Static test of .circleci/config.yml (task FND-714). No network, no CircleCI account: it parses the
// file and checks the owner decisions of 2026-12-23 (CircleCI runs `make check` on every push in
// CircleCI's own container; podman is for local runs only). When the `circleci` CLI is installed it
// and GOLPO_CIRCLECI_VALIDATE=1, also runs `circleci config validate`; otherwise that test is skipped. `yaml` comes from
// tools/node_modules (a dependency of an existing package).
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { parse } from 'yaml';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..', '..');
const path = join(root, '.circleci', 'config.yml');
const text = readFileSync(path, 'utf8');
const config = parse(text);
const [jobName, job] = Object.entries(config.jobs ?? {})[0] ?? [];
const commands = (job?.steps ?? []).flatMap((s) =>
  typeof s === 'object' && s.run ? [typeof s.run === 'string' ? s.run : s.run.command] : [],
);
const code = commands.join('\n');
// Comment-free view of the file for the "never" checks (the header comments name the rules).
const body = text.split('\n').filter((l) => !/^\s*#/.test(l)).join('\n');

test('parses as version 2.1 with the check job first, then the docs, flavour-parity, mock-store, plugin-mock-store, sdk and plugins jobs', () => {
  assert.equal(config.version, 2.1);
  assert.deepEqual(Object.keys(config.jobs), ['check', 'docs', 'flavour-parity', 'mock-store', 'plugin-mock-store', 'sdk', 'plugins']);
  assert.ok(job.resource_class, 'resource_class is set (one line to resize)');
});

test('a workflow runs the job on every push, with no branch or tag filter', () => {
  const wf = Object.values(config.workflows).find((w) => Array.isArray(w?.jobs));
  assert.ok(wf, 'a workflow exists');
  const entries = wf.jobs.map((j) => (typeof j === 'string' ? { [j]: {} } : j));
  const entry = entries.find((e) => jobName in e);
  assert.ok(entry, `the workflow runs ${jobName}`);
  assert.equal((entry[jobName] ?? {}).filters, undefined);
  assert.equal(wf.when, undefined);
  assert.equal(wf.unless, undefined);
  assert.doesNotMatch(body, /^\s*(branches|tags)\s*:/m);
});

test('runs in a container executor from a digest-pinned image, no machine, no remote engine', () => {
  assert.ok(Array.isArray(job.docker) && job.docker.length >= 1, 'docker (container) executor');
  assert.match(job.docker[0].image, /@sha256:[0-9a-f]{64}$/);
  assert.equal(job.machine, undefined);
  assert.equal(job.macos, undefined);
  assert.doesNotMatch(body, /setup_remote_docker/);
});

test('installs the pinned toolchain and runs make check', () => {
  assert.match(code, /sh tools\/ci\/install-toolchain\.sh/);
  assert.match(code, /\bmake check\b/);
  const check = job.steps.find((s) => s.run?.name === 'make check');
  assert.ok(check?.run.no_output_timeout, 'the check step has a no_output_timeout');
  // FND-717: the test watchdog stops a silent run after 5 minutes; CI's limit is the 10 minute backstop.
  const m = /^(\d+)m$/.exec(String(check.run.no_output_timeout));
  assert.ok(m && Number(m[1]) > 5 && Number(m[1]) <= 10, `check no_output_timeout ${check.run.no_output_timeout} is above the 5 minute watchdog and at most 10m`);
  assert.equal(job.environment?.GOLPO_IN_CONTAINER, '1');
});

test('no podman, no docker command, no contexts, no secrets, no registry login', () => {
  assert.doesNotMatch(body, /podman/i);
  const dockerAsCommand =
    /(^|[;&|(`]|\$\(|\b(then|do|else|exec|sudo|xargs)\s|-\s)\s*(docker|docker-compose)(\s|$)/m;
  assert.doesNotMatch(body, dockerAsCommand);
  assert.doesNotMatch(body, /^\s*context\s*:/m);
  assert.doesNotMatch(body, /\b\w*(TOKEN|SECRET|PASSWORD|API_KEY|CREDENTIAL)\w*\b/i);
  assert.doesNotMatch(body, /\bauth\s*:|registry login/i);
});

// The CLI sends the file to CircleCI's service, so its answer depends on the network and the account,
// not on this repository: it runs only when asked for, for example after editing the config.
test('circleci config validate (only with GOLPO_CIRCLECI_VALIDATE=1 and the CLI installed)', (t) => {
  if (process.env.GOLPO_CIRCLECI_VALIDATE !== '1') {
    t.skip('asks the CircleCI service: set GOLPO_CIRCLECI_VALIDATE=1 to run it');
    return;
  }
  // CircleCI's own containers put a different program named `circleci` (the job agent) on PATH,
  // which has no `config` command: probe for the command itself, not just the name.
  const probe = spawnSync('circleci', ['config', 'validate', '--help'], { encoding: 'utf8' });
  if (probe.error || probe.status !== 0) {
    t.skip('circleci CLI with `config validate` not installed: skipped');
    return;
  }
  const r = spawnSync('circleci', ['config', 'validate', path], { encoding: 'utf8' });
  assert.equal(r.status, 0, `${r.stdout}${r.stderr}`);
});

test('the docs job builds the docs, runs every docs check and the offline package check, in a container', () => {
  const docs = config.jobs.docs;
  assert.ok(Array.isArray(docs.docker) && docs.docker.length >= 1, 'docker (container) executor');
  assert.match(docs.docker[0].image, /@sha256:[0-9a-f]{64}$/);
  const text = docs.steps.flatMap((s) => (s.run ? [typeof s.run === 'string' ? s.run : s.run.command] : [])).join('\n');
  assert.match(text, /npm run docs:build/);
  assert.match(text, /npm run check:docs\b/);
  assert.match(text, /npm run check:package/);
  assert.match(text, /golpo-plugin\.js docs/);
  const wf = Object.values(config.workflows).find((w) => Array.isArray(w?.jobs));
  assert.ok(wf.jobs.includes('docs'), 'the push workflow runs the docs job');
});

test('the mock-store job runs the store as plain Node and its contract tests, in a container, with no podman, docker, machine or context', () => {
  const store = config.jobs['mock-store'];
  assert.ok(Array.isArray(store.docker) && store.docker.length >= 1, 'docker (container) executor');
  assert.match(store.docker[0].image, /@sha256:[0-9a-f]{64}$/);
  assert.equal(store.machine, undefined);
  assert.equal(store.macos, undefined);
  const steps = store.steps.filter((s) => s.run);
  const text = steps.map((s) => (typeof s.run === 'string' ? s.run : s.run.command)).join('\n');
  const at = (re) => text.search(re);
  assert.match(text, /make mock-store-node\b/);
  assert.match(text, /\/healthz/, 'the health check is part of the job');
  assert.match(text, /npm --prefix tools\/mock-store test/);
  assert.match(text, /make mock-store-node-stop/);
  assert.ok(at(/make mock-store-node\b/) < at(/\/healthz/) && at(/\/healthz/) < at(/npm --prefix tools\/mock-store test/), 'start, health check, tests, in that order');
  const stop = steps.find((s) => /mock-store-node-stop/.test(typeof s.run === 'string' ? s.run : s.run.command));
  assert.equal(stop.run.when, 'always', 'the server is stopped even when the tests fail');
  assert.doesNotMatch(text, /podman|docker|setup_remote_docker/i);
  const section = text.split('\n').join(' ');
  assert.doesNotMatch(section, /\bcontext\b/);
  assert.ok(config.workflows['reference-plugins'].jobs.includes('mock-store'), 'the reference-plugins workflow runs the mock-store job, unfiltered');
});

test('the plugin-mock-store job runs the live conformance against the plain Node store, in a container, and keeps the log on failure', () => {
  const job = config.jobs['plugin-mock-store'];
  assert.ok(Array.isArray(job.docker) && job.docker.length >= 1, 'docker (container) executor');
  assert.match(job.docker[0].image, /@sha256:[0-9a-f]{64}$/);
  assert.equal(job.machine, undefined);
  assert.equal(job.macos, undefined);
  const runs = job.steps.filter((s) => s.run);
  const text = runs.map((s) => (typeof s.run === 'string' ? s.run : s.run.command)).join('\n');
  assert.match(text, /npm --prefix "\$d" ci/);
  assert.match(text, /plugins\/org\.golpo\.mockstore/);
  assert.match(text, /make mock-store-conformance\b/);
  assert.doesNotMatch(text, /podman|docker|setup_remote_docker|sudo|\/etc\/hosts/i);
  const stop = runs.find((s) => /mock-store-node-stop/.test(typeof s.run === 'string' ? s.run : s.run.command));
  assert.equal(stop.run.when, 'always', 'the store is stopped even when the run fails');
  const log = job.steps.find((s) => s.store_artifacts)?.store_artifacts;
  assert.equal(log.path, 'build/mock-store-node.log');
  assert.equal(log.when, 'on_fail');
  assert.ok(config.workflows['reference-plugins'].jobs.includes('plugin-mock-store'), 'the reference-plugins workflow runs the plugin-mock-store job, unfiltered');
});

test('the make target runs the live conformance script, which stops the store on exit and uses the harness-only --live option', () => {
  const make = readFileSync(join(root, 'Makefile'), 'utf8');
  assert.match(make, /^mock-store-conformance:.*\n\tsh tools\/mock-store\/conformance\.sh$/m);
  const script = readFileSync(join(root, 'tools', 'mock-store', 'conformance.sh'), 'utf8');
  assert.match(script, /trap stop_store EXIT/);
  assert.match(script, /--conformance .*--live conformance\/live\.json/);
  const code = script.split('\n').filter((l) => !/^\s*#/.test(l)).join('\n');
  assert.doesNotMatch(code, /sudo|\/etc\/hosts/);
});

const stepText = (j) => j.steps.flatMap((s) => (s.run ? [typeof s.run === 'string' ? s.run : s.run.command] : [])).join('\n');

test('the reference-plugins workflow runs the sdk, plugins, mock-store and plugin-mock-store jobs unfiltered, and no job runs in two workflows', () => {
  const wf = config.workflows['reference-plugins'];
  assert.deepEqual(wf.jobs, ['sdk', 'plugins', 'mock-store', 'plugin-mock-store']);
  assert.equal(wf.when, undefined);
  assert.equal(wf.unless, undefined);
  const seen = Object.values(config.workflows).flatMap((w) => (w?.jobs ?? []).map((j) => (typeof j === 'string' ? j : Object.keys(j)[0])));
  assert.equal(new Set(seen).size, seen.length, 'each job is in exactly one workflow, so nothing runs twice per push');
  assert.deepEqual(config.workflows.push.jobs, ['check', 'docs', 'flavour-parity']);
  assert.doesNotMatch(body, /\bandroid|emulator\b.*\bstart|avdmanager/i);
});

test('the mock-store job keeps the service log with store_artifacts on failure only', () => {
  const log = config.jobs['mock-store'].steps.find((s) => s.store_artifacts).store_artifacts;
  assert.equal(log.path, 'build/mock-store-node.log');
  assert.equal(log.when, 'on_fail');
});

for (const name of ['sdk', 'plugins']) {
  test(`the ${name} job uses the pinned image, the toolchain cache and the non-root user, with no podman, docker or context`, () => {
    const j = config.jobs[name];
    assert.match(j.docker[0].image, /@sha256:[0-9a-f]{64}$/);
    assert.equal(j.docker[0].image, config.jobs.check.docker[0].image, 'same image as the check job');
    assert.equal(j.machine, undefined);
    const keys = j.steps.filter((s) => s.restore_cache || s.save_cache);
    assert.equal(keys.length, 2, 'toolchain cache restored and saved');
    const text = stepText(j);
    assert.match(text, /sh tools\/ci\/install-toolchain\.sh/);
    assert.match(text, /runuser -u golpo/);
    assert.doesNotMatch(text, /podman|docker|setup_remote_docker|sudo|\bps\b|chromium/i);
    const own = JSON.stringify(j);
    assert.doesNotMatch(own, /context/);
  });
}

test('the sdk job runs lint, type check, type tests, snapshots, unit tests, the walkthrough runners and the pack check', () => {
  const text = stepText(config.jobs.sdk);
  for (const s of ['lint', 'typecheck', 'test:types', 'check:psl', 'check:engine', 'test', 'test:walkthrough', 'test:tutorial', 'check:package']) {
    assert.match(text, new RegExp(`npm --prefix packages/plugin_sdk run ${s.replace(':', ':')}(\\s|$)`), s);
  }
  assert.match(text, /npm --prefix packages\/plugin_sdk ci/);
});

test('the plugins job tests, validates and runs offline conformance for the first-party plugins, then the bundle drift check', () => {
  const text = stepText(config.jobs.plugins);
  for (const p of ['librivox', 'openlibrary', 'gutenberg', 'mockstore']) assert.match(text, new RegExp(`plugins/org\\.golpo\\.${p}`), p);
  assert.match(text, /npx vitest run/);
  assert.match(text, /npx golpo-plugin validate/);
  assert.match(text, /npx golpo-plugin test --conformance["\s]/);
  assert.doesNotMatch(text, /--live/, 'live conformance is the plugin-mock-store job');
  assert.match(text, /tools\/bundle-plugins\.sh --check/);
  assert.ok(text.indexOf('npm --prefix') < text.indexOf('vitest'), 'install before test');
});

test('the flavour-parity job runs make flavour-parity as the non-root user in the push workflow, beside check, in CircleCI\'s container', () => {
  const j = config.jobs['flavour-parity'];
  assert.equal(j.docker[0].image, config.jobs.check.docker[0].image, 'same image as the check job');
  assert.equal(j.resource_class, config.jobs.check.resource_class, 'same resource class as the check job');
  assert.equal(j.machine, undefined);
  assert.equal(j.macos, undefined);
  assert.equal(j.environment?.GOLPO_IN_CONTAINER, '1');
  assert.equal(j.steps.filter((s) => s.restore_cache || s.save_cache).length, 4, 'toolchain and dependency caches restored and saved');
  const text = stepText(j);
  assert.match(text, /sh tools\/ci\/install-toolchain\.sh/);
  assert.match(text, /sh tools\/ci\/prepare\.sh/);
  assert.match(text, /runuser -u golpo -- env HOME=\/home\/golpo make flavour-parity\b/);
  assert.doesNotMatch(text, /podman|docker|setup_remote_docker|sudo|chromium|emulator|adb/i);
  assert.doesNotMatch(text, /\bmake check\b/, 'the parity run is its own target, outside make check');
  const run = j.steps.find((s) => s.run?.name === 'make flavour-parity');
  assert.ok(run?.run.no_output_timeout, 'the parity step has a no_output_timeout');
  assert.ok(config.workflows.push.jobs.includes('flavour-parity'), 'the push workflow runs it, so in parallel with check');
  assert.equal(config.workflows.push.jobs.filter((x) => x === 'flavour-parity').length, 1);
  assert.doesNotMatch(JSON.stringify(j), /context/);
});
