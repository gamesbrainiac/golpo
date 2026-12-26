import { test } from 'node:test';
import assert from 'node:assert/strict';
import { classify, featureTagErrors, fromStrings, inContainer, layerError } from '../tags.mjs';

const tags = (...s) => fromStrings(s);

test('fromStrings attaches a task id tag to a preceding @wip', () => {
  assert.deepEqual(tags('@wip', '@FND-208', '@x'), [{ name: 'wip', value: 'FND-208' }, { name: 'x', value: null }]);
  assert.deepEqual(tags('@FND-208', '@wip'), [{ name: 'wip', value: 'FND-208' }]); // order does not matter
  assert.deepEqual(tags('@FND-208'), [{ name: 'FND-208', value: null }]); // no @wip, no argument
});

test('@wip with an id is deferred and carries the id', () => {
  assert.deepEqual(classify(tags('@wip', '@FND-208')), { kind: 'deferred', taskId: 'FND-208', error: null });
});

test('@wip without a valid id is an error', () => {
  for (const t of [['@wip'], ['@wip', '@later'], ['@wip', '@FND-']]) {
    const c = classify(tags(...t));
    assert.equal(c.kind, 'deferred');
    assert.equal(c.taskId, null);
    assert.match(c.error, /task id/);
  }
});

test('@owner-run is listed regardless of the container', () => {
  assert.equal(classify(tags('@owner-run')).kind, 'owner-run');
  assert.equal(classify(tags('@owner-run'), { container: true }).kind, 'owner-run');
});

test('@host runs on the host and is skipped only in the container', () => {
  assert.equal(classify(tags('@host')).kind, 'run');
  assert.equal(classify(tags('@host'), { container: true }).kind, 'host-only');
});

test('@wip wins over @host and @owner-run; plain scenarios run', () => {
  assert.equal(classify(tags('@host', '@wip', '@FND-1'), { container: true }).kind, 'deferred');
  assert.equal(classify(tags('@owner-run', '@wip', '@FND-1')).kind, 'deferred');
  assert.equal(classify(tags('@tooling')).kind, 'run');
});

test('inContainer reads GOLPO_IN_CONTAINER=1 only', () => {
  assert.equal(inContainer({ GOLPO_IN_CONTAINER: '1' }), true);
  assert.equal(inContainer({ GOLPO_IN_CONTAINER: '0' }), false);
  assert.equal(inContainer({}), false);
});

test('a scenario needs one of the layer tags, on itself or inherited from its Feature', () => {
  for (const layer of ['domain', 'widget', 'tooling']) {
    assert.deepEqual(featureTagErrors(tags(`@${layer}`)), [], layer);
  }
  assert.match(layerError(tags('@host')), /no layer tag/);
  assert.match(featureTagErrors(tags('@owner-run'))[0], /no layer tag/); // @owner-run is no exemption
  assert.deepEqual(featureTagErrors(tags('@owner-run', '@domain')), []);
  assert.deepEqual(featureTagErrors(tags('@wip'))[0], '@wip needs a task id, e.g. "@wip @FND-208"');
  assert.equal(featureTagErrors(tags('@wip')).length, 2); // a bad @wip and no layer are reported separately
});
