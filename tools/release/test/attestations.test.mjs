// The attestation seam (task 4.15) against a stubbed releases API: nothing here publishes anything.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { AttestationError, REQUIRED_BEFORE_ATTEST, attest, attestBeforePublish, checkStepOrder } from '../attest.mjs';

const assets = ['golpo-open-1.4.0-universal.apk', 'golpo-open-1.4.0-arm64-v8a.apk', ...REQUIRED_BEFORE_ATTEST];

function stubApi() {
  const calls = [];
  return { calls, publishDraft: async (list, records) => { calls.push({ list, records }); return 'published'; } };
}

test('attest returns no records in this version', async () => {
  assert.deepEqual(await attest(assets), []);
});

test('a hook with no records publishes the same assets unchanged', async () => {
  const api = stubApi();
  const before = structuredClone(assets);
  const result = await attestBeforePublish({ assets, api });
  assert.deepEqual(result, { records: [], published: 'published' });
  assert.equal(api.calls.length, 1);
  assert.deepEqual(api.calls[0].list, before);
  assert.deepEqual(api.calls[0].records, []);
});

test('a failing hook publishes nothing and the failure names the asset', async () => {
  const api = stubApi();
  const hook = async () => {
    throw Object.assign(new Error('the host refused'), { asset: 'golpo-open-1.4.0-arm64-v8a.apk' });
  };
  await assert.rejects(attestBeforePublish({ assets, api, hook }), (error) => {
    assert.ok(error instanceof AttestationError);
    assert.equal(error.asset, 'golpo-open-1.4.0-arm64-v8a.apk');
    assert.match(error.message, /golpo-open-1\.4\.0-arm64-v8a\.apk/);
    assert.match(error.message, /nothing was published/);
    return true;
  });
  assert.equal(api.calls.length, 0);
});

test('a failing hook that names no asset names every asset', async () => {
  const api = stubApi();
  await assert.rejects(attestBeforePublish({ assets, api, hook: async () => { throw new Error('boom'); } }), (error) => {
    for (const name of assets) assert.ok(error.message.includes(name), name);
    return true;
  });
  assert.equal(api.calls.length, 0);
});

test('the hook runs after checksums and signing and before the publish', async () => {
  const order = [];
  const api = { publishDraft: async () => { order.push('publish'); } };
  await attestBeforePublish({ assets, api, hook: async () => { order.push('attest'); return []; } });
  assert.deepEqual(order, ['attest', 'publish']);
});

test('without the checksum and signing steps the hook is not called and nothing is published', async () => {
  for (const missing of REQUIRED_BEFORE_ATTEST) {
    const api = stubApi();
    let called = false;
    const unsigned = assets.filter((n) => n !== missing);
    await assert.rejects(attestBeforePublish({ assets: unsigned, api, hook: async () => { called = true; return []; } }), (e) => e.message.includes(missing));
    assert.equal(called, false, missing);
    assert.equal(api.calls.length, 0, missing);
  }
  assert.throws(() => checkStepOrder([]), AttestationError);
});

test('a hook that returns something else than records publishes nothing', async () => {
  const api = stubApi();
  await assert.rejects(attestBeforePublish({ assets, api, hook: async () => undefined }), /array of records/);
  assert.equal(api.calls.length, 0);
});
