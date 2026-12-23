import { When, Then, Before } from '@cucumber/cucumber';
import { spawnSync } from 'node:child_process';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';

// Steps of the dev-environment scenarios (FND-304). They run the real `make container-check`
// against this repository, with the inner check narrowed to the fast `trace` step
// (GOLPO_CHECK_STEPS is on the container allowlist), because the full check takes far too long
// under emulation on an Apple-silicon host. The "image is built if absent" path is proven with a
// fake podman in tools/container/test/run_test.sh (it must not build 4 GB inside a gate).
const repo = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const SLOW = { timeout: 15 * 60 * 1000 };

const podman = (...args) => spawnSync('podman', args, { encoding: 'utf8' });
const make = (target, env) =>
  spawnSync('make', [target], { cwd: repo, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024, env: { ...process.env, GOLPO_CONTAINER_NO_BUILD: '1', ...env } });

Before({ tags: '@host and @dev-environment' }, function () {
  // Opt-in: each run copies the tree into a per-worktree volume and installs dependencies under
  // emulation, so it must not run in every host gate. Enable with `make container-smoke`.
  if (process.env.GOLPO_CONTAINER_SCENARIOS !== '1') {
    process.stderr.write('dev-environment: skipped, opt-in scenario; run make container-smoke (GOLPO_CONTAINER_SCENARIOS=1) to enable\n');
    return 'skipped';
  }
  // Skip, loudly, where the container cannot run at all (no podman, machine stopped, no image yet).
  const info = podman('info');
  if (info.error || info.status !== 0) {
    process.stderr.write('dev-environment: skipped, podman is not available or its machine is not running\n');
    return 'skipped';
  }
  if (podman('image', 'exists', 'golpo-dev').status !== 0) {
    process.stderr.write('dev-environment: skipped, image golpo-dev is not built (run make container-build)\n');
    return 'skipped';
  }
  return undefined;
});

When('a contributor with only podman and make installed runs {string}', SLOW, function (command) {
  assert.equal(command, 'make container-check');
  const r = make('container-check', { GOLPO_CHECK_STEPS: 'trace' });
  this.result = { code: r.status ?? -1, stdout: r.stdout ?? '', stderr: r.stderr ?? '' };
});

Then('the image is built if absent and {string} runs inside it against the working tree', function (command) {
  assert.equal(command, 'make check');
  const out = this.result.stdout + this.result.stderr;
  assert.match(out, /container: (image golpo-dev is current|building golpo-dev|rebuilding golpo-dev)/);
  this.assertOutputContains('synced working tree into /work');
  this.assertOutputContains('PASS trace');
  this.assertExitCode(0);
});

Then('the exit code of the inner command is returned', SLOW, function () {
  const r = make('container-check', { GOLPO_CHECK_STEPS: 'no-such-step' });
  assert.notEqual(r.status, 0, 'an inner failure must fail make container-check');
});
