// "No binaries in the code repository" (task 4.16): the check against a fake API, never the real GitHub.
import assert from 'node:assert/strict';
import { after, describe, it } from 'node:test';
import { apiBase, checkNoBinaries, codeRepoSlug } from '../no-binaries.mjs';
import { startFakeApi } from './prepare-fixture.mjs';

const apis = [];
after(async () => { for (const a of apis) await a.close(); });
const fake = async (opts) => { const a = await startFakeApi(opts); apis.push(a); return a; };
const release = (tag, ...names) => ({ tag_name: tag, assets: names.map((name) => ({ name })) });

describe('no binaries in the code repository', () => {
  it('is clean for releases without an APK (notes, checksums, source archives)', async () => {
    const a = await fake({ releases: [release('v1.0.0', 'SHA256SUMS', 'notes.md'), release('v1.1.0')] });
    const r = await checkNoBinaries({ slug: 'owner/code', api: a.url });
    assert.equal(r.status, 'clean');
    assert.deepEqual(a.requests, ['/repos/owner/code/releases?per_page=100&page=1']);
  });

  it('finds an APK by its name in any case, by its type, and on a later page', async () => {
    const many = Array.from({ length: 100 }, (_, i) => release(`v0.0.${i}`));
    const a = await fake({ releases: [...many, release('v2.0.0', 'App.APK')] });
    const r = await checkNoBinaries({ slug: 'owner/code', api: a.url });
    assert.equal(r.status, 'found');
    assert.deepEqual(r.apks, ['v2.0.0: App.APK']);
    const typed = await fake({ body: [{ tag_name: 'v1', assets: [{ name: 'download', content_type: 'application/vnd.android.package-archive' }] }] });
    assert.equal((await checkNoBinaries({ slug: 'owner/code', api: typed.url })).status, 'found');
  });

  it('leaves out the test build of a push, and only exactly that', async () => {
    const build = { ...release('test-71bc829d', 'Golpo-Open-test-71bc829d.apk'), prerelease: true };
    const status = async (r) => (await checkNoBinaries({ slug: 'owner/code', api: (await fake({ releases: [r] })).url })).status;
    assert.equal(await status(build), 'clean');
    for (const [why, change] of Object.entries({
      'a full release': { prerelease: false },
      'nothing said about it': { prerelease: undefined },
      'a version tag': { tag_name: 'v1.0.0' },
      'another tag': { tag_name: 'test-00000000' },
      'another file': { assets: [{ name: 'golpo-open-1.0.0-universal.apk' }] },
      'a second file': { assets: [...build.assets, { name: 'golpo-open-1.0.0-universal.apk' }] },
    })) assert.equal(await status({ ...build, ...change }), 'found', why);
  });

  it('says it could not check, never clean, for a refusal, a non-list answer, no network and a bad slug', async () => {
    for (const opts of [{ status: 404 }, { status: 403 }, { body: { message: 'x' } }]) {
      const a = await fake(opts);
      assert.equal((await checkNoBinaries({ slug: 'owner/code', api: a.url })).status, 'unchecked');
    }
    assert.equal((await checkNoBinaries({ slug: 'owner/code', api: 'http://127.0.0.1:9' })).status, 'unchecked');
    assert.equal((await checkNoBinaries({ slug: 'owner/../x' })).status, 'unchecked');
    assert.equal((await checkNoBinaries({ slug: null })).status, 'unchecked');
  });

  it('prints untrusted asset and tag names as plain short text', async () => {
    const a = await fake({ releases: [release('v1\u001b[31m', `${'x'.repeat(300)}.apk`)] });
    const r = await checkNoBinaries({ slug: 'owner/code', api: a.url });
    assert.ok(!r.apks[0].includes('\u001b'));
    assert.ok(r.apks[0].length < 140);
  });

  it('only api.github.com or a local fake may be asked, and the repository comes from strict patterns', () => {
    assert.equal(apiBase(undefined), 'https://api.github.com');
    assert.equal(apiBase('http://127.0.0.1:8080'), 'http://127.0.0.1:8080');
    for (const bad of ['https://evil.example', 'http://example.com', 'http://127.0.0.1:1@evil.example', 'ftp://127.0.0.1', 'http://127.0.0.1:1/?x=1']) {
      assert.equal(apiBase(bad), null, bad);
    }
    assert.equal(codeRepoSlug('/nonexistent', 'owner/code'), 'owner/code');
    assert.equal(codeRepoSlug('/nonexistent', 'owner/code;rm'), null);
    assert.equal(codeRepoSlug('/nonexistent'), null);
  });
});
