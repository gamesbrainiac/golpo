import { When, Then, Before } from '@cucumber/cucumber';
import { spawnSync } from 'node:child_process';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, statSync, symlinkSync, writeFileSync } from 'node:fs';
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

// "Listing targets" and "Check aggregates the gates" (FND-301): the real Makefile and the real
// tools/check.sh, the latter in a temporary tree whose gate scripts are stubs, so no gate really runs.
// "Docker is never invoked": the real guard over this repository, and over a planted docker invocation.
When('a contributor runs {string} in a fresh clone', function (command) {
  assert.equal(command, 'make help');
  const r = spawnSync('make', ['help'], { cwd: repo, encoding: 'utf8' });
  this.result = { code: r.status ?? -1, stdout: r.stdout ?? '', stderr: r.stderr ?? '' };
  this.assertExitCode(0);
});

// The spec names `build-android` and `build-ios`; since add-open-distribution 1.3 those are
// flavoured (`build-android-store`, ...) and the bare name fails on purpose, so a name counts as
// listed when a listed target is that name or starts with it plus a dash.
const SURFACE = ['setup', 'format', 'analyze', 'test', 'bdd', 'check', 'build-android', 'build-ios', 'run', 'container-'];

Then('every target named above is listed with a description', function () {
  const rows = this.result.stdout.split('\n').map((l) => l.trim().split(/\s+/)).filter((p) => p[0]);
  for (const name of SURFACE) {
    const hit = rows.filter(([t, ...d]) => (name.endsWith('-') ? t.startsWith(name) : t === name || t.startsWith(`${name}-`)) && d.length > 0);
    assert.ok(hit.length > 0, `make help does not list ${name}\n${this.result.stdout}`);
  }
});

const checkTree = (world, failing) => {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-check-'));
  world.checkDir = dir;
  const put = (rel, body, mode = 0o755) => {
    mkdirSync(dirname(join(dir, rel)), { recursive: true });
    writeFileSync(join(dir, rel), body, { mode });
  };
  for (const f of ['tools/check.sh', 'tools/lib/toolchain.sh']) put(f, readFileSync(join(repo, f), 'utf8'));
  const stub = (name) => `#!/bin/sh\necho ${name} >> "${dir}/ran"\n${name === failing ? 'exit 1' : 'exit 0'}\n`;
  for (const n of ['format', 'analyze', 'test']) put(`tools/${n}.sh`, stub(n));
  put('tools/bdd/run.mjs', `import { appendFileSync } from 'node:fs';\nappendFileSync('${dir}/ran', 'bdd\\n');\nprocess.exit(${failing === 'bdd' ? 1 : 0});\n`, 0o644);
  put('tools/trace/trace.mjs', `import { appendFileSync } from 'node:fs';\nappendFileSync('${dir}/ran', 'trace\\n');\nprocess.exit(${failing === 'trace' ? 1 : 0});\n`, 0o644);
  // check.sh also runs the threat trace after trace.mjs; a stub keeps the fixture complete (it does not log a step name).
  put('tools/trace/threat-trace.mjs', 'process.exit(0);\n', 0o644);
  const env = { ...process.env, GOLPO_GATE_QUEUE: '0' };
  delete env.GOLPO_CHECK_STEPS;
  const r = spawnSync('bash', [join(dir, 'tools/check.sh')], { cwd: dir, encoding: 'utf8', env });
  world.result = { code: r.status ?? -1, stdout: r.stdout ?? '', stderr: r.stderr ?? '' };
  world.ran = existsSync(join(dir, 'ran')) ? readFileSync(join(dir, 'ran'), 'utf8').split('\n').filter(Boolean) : [];
  rmSync(dir, { recursive: true, force: true });
};

When('a contributor runs {string}', function (command) {
  assert.equal(command, 'make check');
  // the target is a plain call of tools/check.sh
  const dry = spawnSync('make', ['-n', 'check'], { cwd: repo, encoding: 'utf8' });
  assert.match(dry.stdout, /tools\/check\.sh/);
  checkTree(this, null);
});

Then('formatting, static analysis, unit tests, BDD tests and the traceability check all run', function () {
  assert.deepEqual(this.ran, ['format', 'analyze', 'test', 'bdd', 'trace']);
  for (const s of ['format', 'analyze', 'test', 'bdd', 'trace']) this.assertOutputContains(`PASS ${s}`);
  this.assertExitCode(0);
});

Then('the command exits non-zero if any of them fails', function () {
  for (const failing of ['format', 'analyze', 'test', 'bdd', 'trace']) {
    checkTree(this, failing);
    assert.notEqual(this.result.code, 0, `check exited 0 although ${failing} failed`);
    this.assertOutputContains(`FAIL ${failing}`);
    assert.equal(this.ran.length, 5, 'a failing step must not stop the others');
  }
});

When('any make target or script in the repository runs', function () {
  // The guard that make check runs, over this repository's tracked files.
  const r = spawnSync('sh', [join(repo, 'tools/guardrails/no-docker.sh')], { cwd: repo, encoding: 'utf8' });
  this.result = { code: r.status ?? -1, stdout: r.stdout ?? '', stderr: r.stderr ?? '' };
});

Then('no {string} command is executed', function (command) {
  assert.equal(command, 'docker');
  this.assertExitCode(0);
  this.assertOutputContains('no-docker: ok');
  // and the guard does fail on a fixture holding a docker command
  this.createFixtureRepo();
  const guard = readFileSync(join(repo, 'tools/guardrails/no-docker.sh'), 'utf8');
  this.writeFile('tools/guardrails/no-docker.sh', guard);
  this.writeFile('tools/build.sh', `#!/bin/sh\n${'dock' + 'er'} run --rm node:24 npm test\n`);
  this.run('git', ['add', '-A']);
  this.run('sh', ['tools/guardrails/no-docker.sh']);
  this.assertFailed();
  this.assertOutputContains('docker command');
});

// "Version mismatch" (FND-302): the real `make setup` against this repository, with only fake tools on
// PATH (no fvm, a Flutter whose SDK folder says it is another version). The doctor is the first thing
// setup runs and it fails the run, so nothing is fetched or installed. Fast proof of the doctor's
// other cases: tools/doctor/test/doctor_test.sh.
const pinnedFlutter = () => /"flutter"\s*:\s*"([^"]+)"/.exec(readFileSync(join(repo, '.fvmrc'), 'utf8'))[1];
const pinnedNode = () => /^NODE_VERSION=(.+)$/m.exec(readFileSync(join(repo, 'tools/versions.env'), 'utf8'))[1].trim();

When('"make setup" runs with a Flutter version different from the pinned one', function () {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-doctor-'));
  this.doctorDir = dir;
  this.wrongFlutter = '3.0.0';
  mkdirSync(join(dir, 'bin'), { recursive: true });
  mkdirSync(join(dir, 'flutter/bin/cache'), { recursive: true });
  writeFileSync(join(dir, 'flutter/bin/flutter'), '#!/bin/sh\nexit 97\n', { mode: 0o755 });
  writeFileSync(join(dir, 'flutter/bin/cache/flutter.version.json'), `{"frameworkVersion": "${this.wrongFlutter}", "dartSdkVersion": "2.19.0"}\n`);
  symlinkSync(join(dir, 'flutter/bin/flutter'), join(dir, 'bin/flutter'));
  writeFileSync(join(dir, 'bin/node'), `#!/bin/sh\necho v${pinnedNode()}\n`, { mode: 0o755 });
  const r = spawnSync('make', ['setup'], {
    cwd: repo,
    encoding: 'utf8',
    env: { PATH: `${join(dir, 'bin')}:/usr/bin:/bin`, HOME: join(dir, 'home'), GOLPO_DOCTOR_TIMEOUT: '5' },
  });
  rmSync(dir, { recursive: true, force: true });
  this.result = { code: r.status ?? -1, stdout: r.stdout ?? '', stderr: r.stderr ?? '' };
});

Then('it exits non-zero and prints the pinned version, the found version and how to switch', function () {
  assert.notEqual(this.result.code, 0, 'make setup must fail on a Flutter version mismatch');
  const out = this.result.stdout + this.result.stderr;
  assert.match(out, new RegExp(`found ${this.wrongFlutter.replaceAll('.', '\\.')}, expected ${pinnedFlutter().replaceAll('.', '\\.')}`));
  assert.match(out, /pinned in \.fvmrc/);
  assert.match(out, /Fix: /);
  assert.doesNotMatch(out, /Using flutter|Resolving dependencies/, 'setup went on past the doctor');
});
