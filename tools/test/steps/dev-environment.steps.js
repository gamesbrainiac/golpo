import { When, Then, Before } from '@cucumber/cucumber';
import { spawnSync } from 'node:child_process';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import { existsSync, mkdtempSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';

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

Before({ tags: '@host and @dev-environment and not @android and not @ios' }, function () {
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

// "Building the APK" (FND-307). A real Gradle build takes minutes (and under emulation far longer
// in the container), so it is opt-in and skipped loudly in every normal gate:
//   make android-smoke                        GOLPO_ANDROID_SCENARIOS=1: runs `make build-android-store` on
//                                             the host (the recipe the container runs) and checks
//                                             APK_DEBUG_PATH_STORE
//   GOLPO_ANDROID_SCENARIOS=container ...     runs the real `make container-build-android-store` and checks
//                                             build/container-out/<APK_DEBUG_PATH_STORE>
// The store flavour: the one the CI build jobs are to build (add-open-distribution 1.3).
// The fast, always-on proof of both targets is tools/android/test/build_android_test.sh and
// tools/container/test/run_test.sh (fake flutter / fake podman).
const apkRelative = () => /^APK_DEBUG_PATH_STORE=(.+)$/m.exec(readFileSync(join(repo, 'tools/versions.env'), 'utf8'))[1].trim();

Before({ tags: '@host and @android' }, function () {
  const mode = process.env.GOLPO_ANDROID_SCENARIOS;
  if (mode !== '1' && mode !== 'container') {
    process.stderr.write('android: skipped, opt-in scenario; run make android-smoke (GOLPO_ANDROID_SCENARIOS=1) to enable\n');
    return 'skipped';
  }
  return undefined;
});

When('`make container-build-android-store` completes successfully', { timeout: 90 * 60 * 1000 }, function () {
  const container = process.env.GOLPO_ANDROID_SCENARIOS === 'container';
  const r = make(container ? 'container-build-android-store' : 'build-android-store', {});
  this.result = { code: r.status ?? -1, stdout: r.stdout ?? '', stderr: r.stderr ?? '' };
  this.apkRoot = container ? join(repo, 'build/container-out') : repo;
  this.assertExitCode(0);
});

Then('a debug APK exists at the documented output path', function () {
  const apk = join(this.apkRoot, apkRelative());
  assert.ok(existsSync(apk), `no APK at ${apk}`);
  assert.ok(statSync(apk).size > 1_000_000, `APK at ${apk} is implausibly small`);
});

// "Building for the simulator" (FND-308): a real unsigned Xcode build, minutes, macOS only; opt-in
// like the Android one (make ios-smoke, GOLPO_IOS_SCENARIOS=1) and skipped loudly otherwise.
// "Non-macOS host" is always on: on Linux it runs the real `make build-ios-store`; on macOS it runs it
// with a fake `uname` first on PATH, so the refusal is exercised locally too. Fast proof of the
// script: tools/ios/test/build_ios_test.sh.
const iosAppRelative = () => /^IOS_SIM_APP_PATH=(.+)$/m.exec(readFileSync(join(repo, 'tools/versions.env'), 'utf8'))[1].trim();

Before({ tags: '@host and @ios' }, function () {
  if (process.env.GOLPO_IOS_SCENARIOS !== '1') {
    process.stderr.write('ios: skipped, opt-in scenario; run make ios-smoke (GOLPO_IOS_SCENARIOS=1) to enable\n');
    return 'skipped';
  }
  if (process.platform !== 'darwin') {
    process.stderr.write('ios: skipped, the simulator build needs a macOS host\n');
    return 'skipped';
  }
  return undefined;
});

When('`make build-ios-store` runs on a macOS host with the pinned Xcode', { timeout: 90 * 60 * 1000 }, function () {
  const r = make('build-ios-store', {});
  this.result = { code: r.status ?? -1, stdout: r.stdout ?? '', stderr: r.stderr ?? '' };
  this.assertExitCode(0);
});

Then('an unsigned simulator build of the app is produced', function () {
  const app = join(repo, iosAppRelative());
  assert.ok(existsSync(join(app, 'Info.plist')), `no simulator app at ${app}`);
  assert.ok(!existsSync(join(app, '_CodeSignature')), `${app} is signed`);
});

When('`make build-ios-store` runs on Linux', function () {
  let env = {};
  if (process.platform !== 'linux') {
    // not Linux here: put a fake `uname` that says Linux first on PATH
    const dir = mkdtempSync(join(tmpdir(), 'golpo-uname-'));
    writeFileSync(join(dir, 'uname'), '#!/bin/sh\necho Linux\n', { mode: 0o755 });
    env = { PATH: `${dir}:${process.env.PATH}` };
  }
  const r = make('build-ios-store', env);
  this.result = { code: r.status ?? -1, stdout: r.stdout ?? '', stderr: r.stderr ?? '' };
});

Then('it exits non-zero with a message that iOS builds need macOS', function () {
  assert.notEqual(this.result.code, 0);
  this.assertOutputContains('iOS builds need macOS');
});
