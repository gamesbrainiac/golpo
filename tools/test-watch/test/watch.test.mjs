// The test-run watchdog (FND-717): compact output from reporter events, the hang report and the kill.
// The end-to-end cases run a fake reporter (fixtures/fake-test-run.mjs) with a 1 s idle limit, so the
// file takes a few seconds. GOLPO_WATCH_REAL_DART=1 adds a real `dart test` run whose test blocks the
// isolate synchronously (a hang the test framework's own timeout cannot catch).
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

import { TestTracker, WATCHDOG_EXIT_CODE, parseArgs, run } from '../watch.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const fake = join(here, 'fixtures/fake-test-run.mjs');
const repo = join(here, '../../..');

async function watched(command, idleLimitSeconds = 1) {
  const lines = [];
  const started = Date.now();
  const code = await run({ command, idleLimitSeconds, progressSeconds: 30, label: 'fixture', write: (l) => lines.push(l) });
  return { code, out: lines.join('\n'), seconds: (Date.now() - started) / 1000 };
}

const alive = (pid) => {
  try {
    process.kill(pid, 0);
    return true;
  } catch {
    return false;
  }
};

test('the tracker counts, names open tests with their files, and reports failures', () => {
  const t = new TestTracker({ cwd: '/work/app' });
  const events = [
    { type: 'suite', suite: { id: 0, path: '/work/app/test/a_test.dart' } },
    { type: 'suite', suite: { id: 1, path: '/work/app/test/b_test.dart' } },
    { type: 'testStart', test: { id: 1, name: 'a passes', suiteID: 0 } },
    { type: 'testStart', test: { id: 2, name: 'b hangs', suiteID: 1 } },
    { type: 'testDone', testID: 1, result: 'success', skipped: false, hidden: false },
    { type: 'testStart', test: { id: 3, name: 'a fails', suiteID: 0 } },
  ];
  events.forEach((e, i) => t.handle(e, i * 1000));
  const failLines = t.handle({ type: 'error', testID: 3, error: 'boom', stackTrace: 'at x' }, 7000);
  t.handle({ type: 'testDone', testID: 3, result: 'failure', skipped: false, hidden: false }, 7000);
  assert.deepEqual(failLines, ['00:07 FAIL test/a_test.dart: a fails', '  boom', '  at x']);
  assert.equal(t.counts(), '+1 -1');
  assert.deepEqual(t.running(10000), ['test/b_test.dart: b hangs (running for 00:07)']);
  assert.match(t.progress(10000), /^00:10 \+1 -1: 1 running, oldest test\/b_test.dart: b hangs/);
  assert.deepEqual(t.summary(10000, 1), ['Failed tests:', '  test/a_test.dart: a fails', '00:10 +1 -1: Some tests failed.']);
});

test('the idle limit and options parse, with the environment as the default', () => {
  assert.equal(parseArgs(['--', 'x']).idleLimitSeconds, 300);
  assert.equal(parseArgs(['--', 'x'], { GOLPO_TEST_IDLE_LIMIT: '7' }).idleLimitSeconds, 7);
  const o = parseArgs(['--idle-limit', '2', '--label', 'app', '--json-out', '/x.ndjson', '--', 'flutter', 'test']);
  assert.deepEqual([o.idleLimitSeconds, o.label, o.jsonOut, o.command], [2, 'app', '/x.ndjson', ['flutter', 'test']]);
  assert.throws(() => parseArgs(['flutter']));
  assert.throws(() => parseArgs(['--idle-limit', '0', '--', 'x']));
});

test('a passing run keeps its exit code and ends with the usual line', async () => {
  const { code, out } = await watched([process.execPath, fake, 'pass']);
  assert.equal(code, 0);
  assert.match(out, /hello from the fixture/);
  assert.match(out, /\+1 ~1: All tests passed!$/);
  assert.doesNotMatch(out, /"type"/, 'no raw JSON in the output');
});

test('--json-out keeps every reporter event for another reader', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-watch-json-'));
  try {
    const file = join(dir, 'events.ndjson');
    const lines = [];
    const code = await run({ command: [process.execPath, fake, 'pass'], idleLimitSeconds: 5, progressSeconds: 30, label: '', jsonOut: file, write: (l) => lines.push(l) });
    assert.equal(code, 0);
    const events = readFileSync(file, 'utf8').trim().split('\n').map((l) => JSON.parse(l));
    assert.equal(events.at(-1).type, 'done');
    assert.equal(events.filter((e) => e.type === 'testDone').length, 3);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test('a failing run prints the failure and exits non-zero', async () => {
  const { code, out } = await watched([process.execPath, fake, 'fail']);
  assert.equal(code, 1);
  assert.match(out, /FAIL \/work\/app\/test\/features\/fixture_test.dart: fixture fails/);
  assert.match(out, /Expected: 1/);
  assert.match(out, /Failed tests:\n {2}.*fixture fails/);
  assert.match(out, /Some tests failed\./);
});

test('a hanging test is named with its file, its process group is killed and the run fails within the limit', async () => {
  const { code, out, seconds } = await watched([process.execPath, fake, 'hang'], 1);
  assert.equal(code, WATCHDOG_EXIT_CODE);
  assert.match(out, /WATCHDOG: no test event for 1 s/);
  assert.match(out, /Tests still running:\n {2}.*fixture_test\.dart: fixture never finishes \(running for 00:0\d\)/);
  assert.doesNotMatch(out, /Tests still running:[\s\S]*fixture group finishes/, 'finished tests are not listed');
  assert.match(out, /WATCHDOG: killing process group \d+/);
  // 1 s limit, up to 1 s tick, 3 s SIGTERM grace (the fixture ignores SIGTERM).
  assert.ok(seconds < 8, `stopped after ${seconds} s`);
  const kid = Number(/child pid (\d+)/.exec(out)?.[1]);
  assert.ok(kid > 0, 'the fixture printed its child pid');
  for (let i = 0; i < 50 && alive(kid); i++) await new Promise((r) => setTimeout(r, 100));
  assert.equal(alive(kid), false, 'the child of the test command was killed with its group');
});

test('the command line entry point exits non-zero on a hang', () => {
  const r = spawnSync(process.execPath, [join(here, '../watch.mjs'), '--idle-limit', '1', '--', process.execPath, fake, 'hang-soft'], {
    encoding: 'utf8',
    timeout: 20000,
  });
  assert.equal(r.status, WATCHDOG_EXIT_CODE, r.stdout + r.stderr);
  assert.match(r.stdout, /fixture never finishes/);
});

test('a real dart test that blocks its isolate is named and stopped (GOLPO_WATCH_REAL_DART=1)', { skip: process.env.GOLPO_WATCH_REAL_DART !== '1' }, async () => {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-watch-'));
  try {
    writeFileSync(join(dir, 'pubspec.yaml'), 'name: watch_fixture\nenvironment:\n  sdk: ^3.0.0\ndev_dependencies:\n  test: any\n');
    // fvm picks the SDK from the working folder: pin the repository's version there too.
    copyFileSync(join(repo, '.fvmrc'), join(dir, '.fvmrc'));
    mkdirSync(join(dir, 'test'));
    writeFileSync(
      join(dir, 'test/hang_test.dart'),
      [
        "import 'dart:io';",
        "import 'package:test/test.dart';",
        'void main() {',
        "  test('quick one', () {});",
        "  test('blocks the isolate', () => sleep(const Duration(hours: 1)), timeout: const Timeout(Duration(seconds: 2)));",
        '}',
        '',
      ].join('\n'),
    );
    const dart = ['bash', '-c', `source "${repo}/tools/lib/toolchain.sh"; cd "$1"; dart_cmd pub get --offline >/dev/null && dart_cmd test --reporter json`, 'bash', dir];
    const { code, out, seconds } = await watched(dart, 20);
    assert.equal(code, WATCHDOG_EXIT_CODE, out);
    assert.match(out, /Tests still running:\n {2}.*hang_test\.dart: blocks the isolate/);
    assert.ok(seconds < 90, `stopped after ${seconds} s`);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
