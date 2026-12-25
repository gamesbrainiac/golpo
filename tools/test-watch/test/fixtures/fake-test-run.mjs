// A stand-in for `dart test --reporter json` (FND-717): prints the reporter's events for one suite.
// Mode (argv[2]):
//   pass  two tests pass, exit 0
//   fail  one test fails, exit 1
//   hang  one test passes, a second starts and never finishes; a child process is started first
//         (its pid printed as "child pid <n>") so the test can check the whole group is killed;
//         it ignores SIGTERM, so only the watchdog's SIGKILL stops it.
//   hang-soft  as hang, but SIGTERM ends it (no kill grace to wait out).
import { spawn } from 'node:child_process';

const mode = process.argv[2];
const emit = (e) => process.stdout.write(`${JSON.stringify(e)}\n`);
const suite = '/work/app/test/features/fixture_test.dart';
emit({ type: 'start', protocolVersion: '0.1.1' });
emit({ type: 'suite', suite: { id: 0, platform: 'vm', path: suite } });
emit({ type: 'testStart', test: { id: 1, name: `loading ${suite}`, suiteID: 0, groupIDs: [] } });
emit({ type: 'testDone', testID: 1, result: 'success', skipped: false, hidden: true });
emit({ type: 'testStart', test: { id: 2, name: 'fixture group finishes', suiteID: 0, groupIDs: [] } });
emit({ type: 'print', testID: 2, messageType: 'print', message: 'hello from the fixture' });
emit({ type: 'testDone', testID: 2, result: 'success', skipped: false, hidden: false });

if (mode === 'pass') {
  emit({ type: 'testStart', test: { id: 3, name: 'fixture skipped', suiteID: 0, groupIDs: [] } });
  emit({ type: 'testDone', testID: 3, result: 'success', skipped: true, hidden: false });
  emit({ type: 'done', success: true });
  process.exit(0);
}
if (mode === 'fail') {
  emit({ type: 'testStart', test: { id: 3, name: 'fixture fails', suiteID: 0, groupIDs: [] } });
  emit({ type: 'error', testID: 3, error: 'Expected: 1\n  Actual: 2', stackTrace: 'fixture_test.dart 9:5', isFailure: true });
  emit({ type: 'testDone', testID: 3, result: 'failure', skipped: false, hidden: false });
  emit({ type: 'done', success: false });
  process.exit(1);
}
// hang
const kid = spawn(process.execPath, ['-e', 'setInterval(() => {}, 1000)'], { stdio: 'ignore' });
process.stdout.write(`child pid ${kid.pid}\n`);
emit({ type: 'testStart', test: { id: 3, name: 'fixture never finishes', suiteID: 0, groupIDs: [] } });
// Ignore SIGTERM, like a process blocked in native code would not act on it, so SIGKILL is needed.
if (mode === 'hang') process.on('SIGTERM', () => {});
setInterval(() => {}, 1000);
