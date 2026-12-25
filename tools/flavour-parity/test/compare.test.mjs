// Rules of the flavour safety parity comparison (tools/flavour-parity/compare.mjs, OPN-109).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { compareRuns, keyOf, parseReporter } from '../compare.mjs';

const ev = (o) => JSON.stringify(o);
function reporter(tests, { loadFails = [] } = {}) {
  const lines = [ev({ type: 'suite', suite: { id: 1, path: '/r/test/a_test.dart' } })];
  let id = 10;
  lines.push(ev({ type: 'testStart', test: { id: ++id, name: 'loading /r/test/a_test.dart', suiteID: 1 } }));
  lines.push(ev({ type: 'testDone', testID: id, result: loadFails.length ? 'error' : 'success', hidden: true, skipped: false }));
  for (const [name, status] of tests) {
    lines.push(ev({ type: 'testStart', test: { id: ++id, name, suiteID: 1 } }));
    lines.push(ev({
      type: 'testDone', testID: id, hidden: false,
      skipped: status === 'skipped', result: status === 'failed' ? 'failure' : 'success',
    }));
  }
  lines.push('not json', '00:01 +1: noise');
  return lines.join('\n');
}
const rel = (p) => p.replace('/r/', '');
const run = (tests, opts) => parseReporter(reporter(tests, opts), rel);

test('parses visible tests and ignores hidden loading tests and noise', () => {
  const r = run([['a', 'passed'], ['b', 'skipped'], ['c', 'failed']]);
  assert.deepEqual(r.tests, [
    { file: 'test/a_test.dart', name: 'a', status: 'passed' },
    { file: 'test/a_test.dart', name: 'b', status: 'skipped' },
    { file: 'test/a_test.dart', name: 'c', status: 'failed', error: '' },
  ]);
  assert.deepEqual(r.loadErrors, []);
});

test('a suite that fails to load is reported', () => {
  const r = run([], { loadFails: ['x'] });
  assert.equal(r.loadErrors.length, 1);
  const c = compareRuns({ p: { store: r, open: run([['a', 'passed']]) } }, []);
  assert.equal(c.ok, false);
  assert.ok(c.problems.some((p) => p.includes('did not load')));
});

test('identical runs are at parity and counted per flavour', () => {
  const t = [['a', 'passed'], ['b', 'skipped']];
  const c = compareRuns({ p: { store: run(t), open: run(t) } }, []);
  assert.equal(c.ok, true, c.problems.join('\n'));
  assert.deepEqual(c.counts.p.store, { total: 2, passed: 1, skipped: 1, failed: 0 });
});

test('zero tests in either run fails', () => {
  const c = compareRuns({ p: { store: run([]), open: run([]) } }, []);
  assert.equal(c.ok, false);
  assert.ok(c.problems.some((p) => p.includes('(store): no test ran')));
  assert.ok(c.problems.some((p) => p.includes('(open): no test ran')));
});

test('a run in which every test was skipped fails', () => {
  const c = compareRuns({ p: { store: run([['a', 'skipped']]), open: run([['a', 'skipped']]) } }, []);
  assert.equal(c.ok, false);
});

test('a test that ran in only one flavour fails', () => {
  const c = compareRuns({ p: { store: run([['a', 'passed']]), open: run([['a', 'passed'], ['b', 'passed']]) } }, []);
  assert.deepEqual(c.problems, ['ran only in open: p:test/a_test.dart :: b']);
});

test('a test skipped in one flavour only fails unless listed', () => {
  const store = run([['a', 'passed'], ['b', 'skipped']]);
  const open = run([['a', 'passed'], ['b', 'passed']]);
  const c = compareRuns({ p: { store, open } }, []);
  assert.deepEqual(c.problems, ['different result: p:test/a_test.dart :: b (store=skipped open=passed)']);
  const key = keyOf('p', { file: 'test/a_test.dart', name: 'b' });
  const listed = compareRuns({ p: { store, open } }, [{ key, store: 'skipped', open: 'passed', reason: 'r' }]);
  assert.equal(listed.ok, true, listed.problems.join('\n'));
});

test('a failure in both flavours still fails', () => {
  const t = [['a', 'passed'], ['b', 'failed']];
  const c = compareRuns({ p: { store: run(t), open: run(t) } }, []);
  assert.equal(c.ok, false);
  assert.equal(c.problems.filter((p) => p.includes('failed: test/a_test.dart :: b')).length, 2);
});

test('a listed test whose difference disappeared, or that no longer exists, fails', () => {
  const t = [['a', 'passed'], ['b', 'passed']];
  const key = keyOf('p', { file: 'test/a_test.dart', name: 'b' });
  const stale = compareRuns({ p: { store: run(t), open: run(t) } }, [{ key, store: 'skipped', open: 'passed', reason: 'r' }]);
  assert.ok(stale.problems.some((p) => p.startsWith('flavour-specific entry no longer matches')));
  const gone = compareRuns({ p: { store: run(t), open: run(t) } }, [
    { key: 'p:test/a_test.dart :: zz', store: 'skipped', open: 'passed', reason: 'r' },
  ]);
  assert.ok(gone.problems.some((p) => p.startsWith('flavour-specific entry matches no test')));
});

test('a non-zero exit without a failing test fails', () => {
  const r = { ...run([['a', 'passed']]), exit: 1 };
  const c = compareRuns({ p: { store: r, open: run([['a', 'passed']]) } }, []);
  assert.ok(c.problems.some((p) => p.includes('exited 1 without a failing test')));
});

test('duplicate test names are compared as counts', () => {
  const c = compareRuns({ p: { store: run([['a', 'passed'], ['a', 'passed']]), open: run([['a', 'passed']]) } }, []);
  assert.equal(c.ok, false);
});
