import { test } from 'node:test';
import assert from 'node:assert/strict';
import { compare } from '../compare.mjs';

const sc = (name, extra = {}) => ({ name, line: 1, requirement: 'R', section: 'ADDED Requirements', tags: [], ...extra });
const spec = (capability, names, change = null) => ({ capability, change, path: `${capability}.md`, scenarios: names.map((n) => sc(n)) });
const feat = (capability, scenarios) => ({ path: `features/${capability}/a.feature`, capability, scenarios });

test('missing and covered, matching by normalised name', () => {
  const r = compare({
    specs: [spec('a', ['Switching tabs', 'Empty library.'])],
    features: [feat('a', [sc('empty  library')])],
  });
  assert.equal(r.ok, false);
  assert.deepEqual(r.missing.map((m) => m.name), ['Switching tabs']);
  assert.equal(r.missing[0].expectedDir, 'features/a/');
  assert.equal(r.totals.covered, 1);
});

test('change capability enforced only when listed; otherwise not yet enforced', () => {
  const specs = [spec('b', ['One', 'Two'], 'chg')];
  const off = compare({ specs, features: [] });
  assert.equal(off.ok, true);
  assert.deepEqual(off.notEnforced, [{ capability: 'b', change: 'chg', scenarios: 2 }]);
  const on = compare({ specs, features: [], inProgress: [{ change: 'chg', capability: 'b' }] });
  assert.equal(on.ok, false);
  assert.equal(on.totals.missing, 2);
});

test('removed scenarios are ignored', () => {
  const s = spec('a', ['Keep']);
  s.scenarios.push(sc('Gone', { section: 'REMOVED Requirements' }));
  const r = compare({ specs: [s], features: [feat('a', [sc('Keep')])] });
  assert.equal(r.ok, true);
  assert.equal(r.totals.specScenarios, 1);
});

test('orphans warn, @extra exempt, unknown dirs warn, exit ok', () => {
  const r = compare({
    specs: [spec('a', ['One'])],
    features: [feat('a', [sc('One'), sc('Stray'), sc('Bonus', { tags: [{ name: 'extra', value: null }] })]), feat('zzz', [sc('X')])],
  });
  assert.equal(r.ok, true);
  assert.deepEqual(r.orphans.map((o) => o.name), ['Stray']);
  assert.deepEqual(r.unknownFeatureDirs.map((u) => u.dir), ['zzz']);
});

test('duplicates are errors', () => {
  const r = compare({
    specs: [spec('a', ['One', 'one!'])],
    features: [feat('a', [sc('One'), sc('ONE')])],
  });
  assert.equal(r.ok, false);
  assert.equal(r.duplicates.length, 2);
});

test('@wip counts as covered and is listed as deferred', () => {
  const r = compare({
    specs: [spec('a', ['One'], 'chg')],
    features: [feat('a', [sc('One', { tags: [{ name: 'wip', value: 'FND-207' }] })])],
    inProgress: [{ change: 'chg', capability: 'a' }],
  });
  assert.equal(r.ok, true);
  assert.deepEqual(r.deferred.map((d) => d.taskId), ['FND-207']);
  assert.equal(r.totals.deferred, 1);
});

test('@wip without a task id fails and names the scenario', () => {
  const r = compare({
    specs: [spec('a', ['One'])],
    features: [feat('a', [sc('One', { tags: [{ name: 'wip', value: null }], line: 7 })])],
  });
  assert.equal(r.ok, false);
  assert.equal(r.wipErrors.length, 1);
  assert.equal(r.wipErrors[0].line, 7);
  assert.equal(r.wipErrors[0].path, 'features/a/a.feature');
});

test('@wip in an archived capability fails; in an in-progress one it is fine', () => {
  const wip = [{ name: 'wip', value: 'FND-9' }];
  const archived = compare({ specs: [spec('a', ['One'])], features: [feat('a', [sc('One', { tags: wip })])] });
  assert.equal(archived.ok, false);
  assert.deepEqual(archived.archivedWip.map((x) => x.name), ['One']);
  const active = compare({
    specs: [spec('a', ['One'], 'chg')],
    features: [feat('a', [sc('One', { tags: wip })])],
    inProgress: [{ change: 'chg', capability: 'a' }],
  });
  assert.equal(active.ok, true);
  assert.equal(active.archivedWip.length, 0);
});

test('@host and @owner-run count as covered and are listed', () => {
  const r = compare({
    specs: [spec('a', ['One', 'Two'])],
    features: [feat('a', [sc('One', { tags: [{ name: 'host', value: null }] }), sc('Two', { tags: [{ name: 'owner-run', value: null }] })])],
  });
  assert.equal(r.ok, true);
  assert.equal(r.totals.covered, 2);
  assert.deepEqual([r.totals.hostOnly, r.totals.ownerRun], [1, 1]);
});
