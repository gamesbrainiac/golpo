// `make build-check` (bootstrap-foundation 7.4; the owner's decision of 2026-12-26: builds are checked on this Mac before a
// push, not on GitHub). Compares the work with a base, decides from the changed paths which builds matter, runs the existing
// build targets for them, checks what each one built, prints ONE line per build (PASS, FAIL, SKIP "not needed, because ..." or
// NOT CHECKED) and exits 1 on any failure.
//
//   make build-check                 BASE=origin/main by default
//   make build-check BASE=<ref>      compare with another ref
//   make build-check ALL=1           build everything, whatever changed
//   make build-check SKIP_IOS=1      on a machine without Xcode: the iOS build is reported NOT CHECKED, loudly, and does not fail
//
// Both flavours (add-open-distribution 1.12): the store and the open build of each platform get their own line, then
// `make guard-flavours` (release APKs, the artefact guard) and `make flavour-parity` get one line each; a failure in any fails
// the check, and the FAIL line names the flavour. Nothing runs on a hosted machine.
//
// Which paths need which build: classify.mjs. What is checked in an artefact: verify.mjs. The size of the last passing build of
// each kind is kept in build/build-check/last.json (git-ignored) to show the difference; nothing else is recorded.
// Environment for the tests (fake build commands and fixture repositories): BUILD_CHECK_ROOT, BUILD_CHECK_MAKE,
// BUILD_CHECK_XCODEBUILD, BUILD_CHECK_STATE.
import { spawnSync } from 'node:child_process';
import { closeSync, existsSync, mkdirSync, openSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { decide } from './classify.mjs';
import { readVersions, verifyAndroid, verifyIos } from './verify.mjs';

const here = dirname(fileURLToPath(import.meta.url));

const git = (root, args) => spawnSync('git', args, { cwd: root, encoding: 'utf8', maxBuffer: 1 << 28 });
const flag = (v) => v !== undefined && v !== '' && v !== '0' && v !== 'false';

export function formatDuration(ms) {
  if (ms < 60_000) return `${(ms / 1000).toFixed(1)}s`;
  const s = Math.round(ms / 1000);
  return `${Math.floor(s / 60)}m${String(s % 60).padStart(2, '0')}s`;
}

export function formatSize(bytes) {
  return `${(bytes / 1048576).toFixed(1)} MiB`;
}

function sizeDifference(bytes, last) {
  if (!last) return 'no earlier build recorded';
  const d = bytes - last.bytes;
  const pct = last.bytes ? ` (${d >= 0 ? '+' : ''}${((d / last.bytes) * 100).toFixed(1)}%)` : '';
  if (d === 0) return 'same size as the last recorded build';
  return `${d > 0 ? '+' : '-'}${formatSize(Math.abs(d))}${pct} against the last recorded build`;
}

/** The changed paths since the merge base with `base`, working tree and untracked files included. null when `base` is unknown. */
export function changedPaths(root, base) {
  if (git(root, ['rev-parse', '--verify', '--quiet', `${base}^{commit}`]).status !== 0) return null;
  const mb = git(root, ['merge-base', base, 'HEAD']);
  const from = mb.status === 0 ? mb.stdout.trim() : base;
  const tracked = git(root, ['diff', '--name-only', '--no-renames', '-z', from]);
  const untracked = git(root, ['ls-files', '--others', '--exclude-standard', '-z']);
  if (tracked.status !== 0) return null;
  const split = (s) => s.split('\0').filter(Boolean);
  return { from: from.slice(0, 9), paths: [...new Set([...split(tracked.stdout), ...split(untracked.stdout)])].sort() };
}

function tail(path, n) {
  try {
    return readFileSync(path, 'utf8').trimEnd().split('\n').slice(-n);
  } catch {
    return [];
  }
}

function xcodeProblem(env) {
  if (process.platform !== 'darwin') return `this machine is ${process.platform}, and iOS builds need macOS with Xcode`;
  const r = spawnSync(env.BUILD_CHECK_XCODEBUILD || 'xcodebuild', ['-version'], { encoding: 'utf8' });
  if (r.error || r.status !== 0) return 'Xcode is not installed or not selected (xcodebuild -version fails)';
  return null;
}

/** Runs the check. Returns the exit code. `out` receives every line. */
export function main(env = process.env, out = (line) => process.stdout.write(`${line}\n`)) {
  const root = resolve(env.BUILD_CHECK_ROOT || join(here, '../..'));
  const base = env.BASE || 'origin/main';
  const all = flag(env.ALL);
  const skipIos = flag(env.SKIP_IOS);
  const stateDir = env.BUILD_CHECK_STATE || join(root, 'build/build-check');
  const say = (line) => out(`build-check: ${line}`);

  if (!existsSync(join(root, 'tools/versions.env'))) {
    say(`${root} has no tools/versions.env: not a Golpo checkout`);
    return 2;
  }
  const v = readVersions(root);

  // 1. What changed, and so what is needed
  let need = { android: false, ios: false };
  let because = { android: '', ios: '' };
  let decision = null;
  if (all) {
    need = { android: true, ios: true };
    because = { android: 'ALL=1', ios: 'ALL=1' };
    say('ALL=1: building everything');
  } else {
    const changed = changedPaths(root, base);
    if (!changed) {
      need = { android: true, ios: true };
      because = { android: `${base} is not a known ref`, ios: `${base} is not a known ref` };
      say(`WARNING: ${base} is not a known ref here (git fetch, or BASE=<ref>), so nothing can be compared: building everything`);
    } else {
      decision = decide(changed.paths);
      say(`comparing with ${base} (merge base ${changed.from}): ${changed.paths.length} changed path${changed.paths.length === 1 ? '' : 's'}`);
      const named = (list) => `${list.slice(0, 3).join(', ')}${list.length > 3 ? `, and ${list.length - 3} more` : ''}`;
      for (const p of ['android', 'ios']) {
        need[p] = decision[p].length > 0;
        because[p] = need[p] ? `${named(decision[p])} changed` : '';
      }
      if (decision.unclassified.length > 0) {
        say(`WARNING: ${decision.unclassified.length} changed path${decision.unclassified.length === 1 ? ' is' : 's are'} in no rule of tools/build-check/classify.mjs, so both builds run: ${named(decision.unclassified)}`);
      }
      decision.count = changed.paths.length;
    }
  }
  const notNeeded = (p) => {
    const where = p === 'android' ? 'the Android app' : p === 'ios' ? 'the iPhone app' : 'either app';
    if (decision.count === 0) return `nothing changed since ${base}`;
    if (decision.none.length === decision.count) return `only documentation, plan text and tooling changed (${decision.count} file${decision.count === 1 ? '' : 's'})`;
    return `no changed path can reach ${where} (${decision.count} file${decision.count === 1 ? '' : 's'}; ${decision.none.length} need no build at all)`;
  };

  // 2. The builds
  mkdirSync(stateDir, { recursive: true });
  const lastPath = join(stateDir, 'last.json');
  let last = {};
  try {
    last = JSON.parse(readFileSync(lastPath, 'utf8'));
  } catch {
    // none recorded yet
  }
  const builds = [
    { key: 'android-store', label: 'android store', platform: 'android', target: 'build-android-store', artefact: join(root, v.APK_DEBUG_PATH_STORE), check: (a) => verifyAndroid({ apk: a, flavour: 'store', root, env }) },
    { key: 'android-open', label: 'android open', platform: 'android', target: 'build-android-open', artefact: join(root, v.APK_DEBUG_PATH_OPEN), check: (a) => verifyAndroid({ apk: a, flavour: 'open', root, env }) },
    { key: 'ios-store', label: 'ios store', platform: 'ios', target: 'build-ios-store', artefact: join(root, v.IOS_SIM_APP_PATH), check: (a) => verifyIos({ app: a, root, flavour: 'store' }) },
    { key: 'ios-open', label: 'ios open', platform: 'ios', target: 'build-ios-open', artefact: join(root, v.IOS_SIM_APP_PATH), check: (a) => verifyIos({ app: a, root, flavour: 'open' }) },
    // Not builds of one artefact but gates that judge both flavours (add-open-distribution 1.12). The guard builds its own RELEASE
    // APKs (a debug APK still holds unused code, so the debug ones above cannot be given to it) and so runs when the Android app
    // can be reached; the parity run compiles the safety tests once per flavour and runs when any app can be reached.
    { key: 'guard-flavours', label: 'guard flavours', platform: 'android', target: 'guard-flavours', artefact: null },
    { key: 'flavour-parity', label: 'flavour parity', platform: 'any', target: 'flavour-parity', artefact: null },
  ];
  need.any = need.android || need.ios;
  because.any = need.android ? because.android : because.ios;
  const results = [];
  const hr = (b, status, text) => {
    out(`${status.padEnd(11)} ${b.label.padEnd(14)} ${text}`);
    results.push({ key: b.key, status });
  };
  const logs = join(stateDir, 'logs');
  mkdirSync(logs, { recursive: true });

  for (const b of builds) {
    if (!need[b.platform]) {
      hr(b, 'SKIP', `not needed, because ${notNeeded(b.platform)}`);
      continue;
    }
    if (b.platform === 'ios') {
      const why = skipIos ? 'SKIP_IOS=1 was given' : xcodeProblem(env);
      if (why) {
        hr(
          b,
          skipIos ? 'NOT CHECKED' : 'FAIL',
          skipIos
            ? 'SKIP_IOS=1 was given: the iOS build was NOT checked'
            : `the iOS build could NOT be checked: ${why} (run make build-check on the Mac with Xcode, or give SKIP_IOS=1 to say so on purpose)`,
        );
        continue;
      }
    }
    say(`building ${b.label} (make ${b.target}; ${because[b.platform]}); output in ${join(logs, `${b.key}.log`)}`);
    if (b.artefact) rmSync(b.artefact, { recursive: true, force: true });
    const log = join(logs, `${b.key}.log`);
    const fd = openSync(log, 'w');
    const t0 = Date.now();
    const run = spawnSync(env.BUILD_CHECK_MAKE || 'make', [b.target], { cwd: root, stdio: ['ignore', fd, fd], env });
    closeSync(fd);
    const ms = Date.now() - t0;
    const took = formatDuration(ms);
    if (run.error || run.status !== 0) {
      const how = run.error ? `could not run ${env.BUILD_CHECK_MAKE || 'make'}: ${run.error.message}` : `make ${b.target} failed (exit ${run.status})`;
      const unchecked = b.platform === 'ios' && [10, 11, 12, 13].includes(run.status);
      hr(b, 'FAIL', `${took}  ${how}${unchecked ? ': the iOS build could NOT be checked on this machine' : ''}`);
      for (const line of tail(log, 12)) out(`              | ${line}`);
      continue;
    }
    if (!b.artefact) {
      hr(b, 'PASS', `${took}  both flavours`);
      continue;
    }
    const r = b.check(b.artefact);
    if (r.problems.length > 0) {
      hr(b, 'FAIL', `${took}  ${r.bytes ? `${formatSize(r.bytes)}  ` : ''}built, but the artefact is wrong:`);
      for (const p of r.problems) out(`              - ${p}`);
      continue;
    }
    hr(b, 'PASS', `${took}  ${formatSize(r.bytes)}  ${sizeDifference(r.bytes, last[b.key])}`);
    for (const n of r.notes) out(`              ${n}`);
    last[b.key] = { bytes: r.bytes, at: new Date().toISOString() };
  }
  writeFileSync(lastPath, `${JSON.stringify(last, null, 2)}\n`);

  // 3. The verdict
  const failed = results.filter((r) => r.status === 'FAIL').map((r) => r.key);
  const unchecked = results.filter((r) => r.status === 'NOT CHECKED').map((r) => r.key);
  if (failed.length > 0) {
    say(`FAIL: ${failed.join(', ')}${unchecked.length ? `; NOT CHECKED: ${unchecked.join(', ')}` : ''}`);
    return 1;
  }
  if (unchecked.length > 0) say(`PASS, but NOT CHECKED: ${unchecked.join(', ')} (SKIP_IOS=1)`);
  else if (results.every((r) => r.status === 'SKIP')) say('PASS: no build was needed');
  else say('PASS');
  return 0;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  process.exitCode = main();
}
