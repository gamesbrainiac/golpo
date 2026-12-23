// Static test of .circleci/config.yml (task FND-714). No network, no CircleCI account: it parses the
// file and checks the rules of the owner decision of 2026-12-23. When the `circleci` CLI happens to
// be installed it also runs `circleci config validate --skip-update-check` (offline); otherwise it
// says it was skipped. `yaml` comes from tools/node_modules (a dependency of an existing package).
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
const job = config.jobs?.['container-check'];
const commands = (job?.steps ?? []).flatMap((s) =>
  typeof s === 'object' && s.run ? [typeof s.run === 'string' ? s.run : s.run.command] : [],
);
const code = commands.join('\n');
// Comment-free view of the file for the "never" checks (the header comments name the rule).
const body = text.split('\n').filter((l) => !/^\s*#/.test(l)).join('\n');

test('parses as version 2.1 with the job container-check', () => {
  assert.equal(config.version, 2.1);
  assert.ok(job, 'job container-check exists');
});

test('a workflow runs the job on every push, with no branch or tag filter', () => {
  const wf = config.workflows?.push;
  assert.ok(wf, 'workflow push exists');
  const entries = wf.jobs.map((j) => (typeof j === 'string' ? { [j]: {} } : j));
  const entry = entries.find((e) => 'container-check' in e);
  assert.ok(entry, 'workflow runs container-check');
  const opts = entry['container-check'] ?? {};
  assert.equal(opts.filters, undefined);
  assert.equal(wf.when, undefined);
  assert.equal(wf.unless, undefined);
  assert.doesNotMatch(body, /^\s*(branches|tags)\s*:/m);
});

test('the job uses a machine executor with a resource class, never docker', () => {
  assert.ok(job.machine?.image, 'machine executor with an image');
  assert.match(job.machine.image, /^ubuntu-/);
  assert.ok(job.resource_class, 'resource_class is set');
  assert.equal(job.docker, undefined);
  assert.equal(job.macos, undefined);
});

test('builds the image and runs the containerised check with a timeout', () => {
  assert.match(code, /make container-build/);
  assert.match(code, /make container-check/);
  assert.ok(job.environment?.GOLPO_CONTAINER_TIMEOUT, 'GOLPO_CONTAINER_TIMEOUT is set');
  const check = job.steps.find((s) => s.run?.name === 'make container-check');
  assert.ok(check?.run.no_output_timeout, 'the check step has a no_output_timeout');
});

test('keys the image cache on the inputs hash script', () => {
  assert.match(code, /tools\/container\/inputs-hash\.sh/);
  assert.match(code, /podman save/);
  assert.match(code, /podman load/);
  assert.match(body, /restore_cache/);
  assert.match(body, /save_cache/);
});

test('never invokes docker and has no remote engine, contexts or secrets', () => {
  const dockerAsCommand =
    /(^|[;&|(`]|\$\(|\b(then|do|else|exec|sudo|xargs)\s|:\s|-\s)\s*(docker|docker-compose)(\s|$)/m;
  assert.doesNotMatch(body, dockerAsCommand);
  assert.doesNotMatch(body, /setup_remote_docker/);
  assert.doesNotMatch(body, /docker\.io|circleci\/\w+:|cimg\//);
  assert.doesNotMatch(body, /^\s*context\s*:/m);
  assert.doesNotMatch(body, /\b\w*(TOKEN|SECRET|PASSWORD|API_KEY|CREDENTIAL)\w*\b/i);
  assert.doesNotMatch(body, /podman\s+(login|push)\b/);
});

test('circleci config validate (only when the CLI is installed)', (t) => {
  const probe = spawnSync('circleci', ['version'], { encoding: 'utf8' });
  if (probe.error) {
    t.skip('circleci CLI not installed: skipped');
    return;
  }
  const r = spawnSync('circleci', ['config', 'validate', '--skip-update-check', path], {
    encoding: 'utf8',
  });
  assert.equal(r.status, 0, `${r.stdout}${r.stderr}`);
});
