// Release structure for updaters (add-open-distribution task 2.13, spec "Compatible with third-party updaters").
// A FAKE releases API on localhost answers for the releases Golpo will publish (asset names from assets.mjs, tags and
// the pre-release flag from version.mjs); the structure rules are checked on what the API says, and the same
// `releases/latest` answers are written to updater-compat/ and read again by the app's own update-check test
// (app/test/features/updates/updater_compat_test.dart), so the app's parsing and comparison run on these answers too.
// Regenerate the answers with `UPDATER_COMPAT_WRITE=1 npm test -- updater-compat` after changing a case.
import assert from 'node:assert/strict';
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { after, before, describe, it } from 'node:test';
import { ABIS, SUMS_NAME, apkNames, generateChecksums, ipaName, stageAssets } from '../assets.mjs';
import { cases, getJson, plannedRelease, publishedAssets, startFakeReleasesApi, structureProblems, updaterPattern } from './updater-compat-model.mjs';

const answers = join(dirname(fileURLToPath(import.meta.url)), 'updater-compat');
const write = process.env.UPDATER_COMPAT_WRITE === '1';
const dirs = [];
after(() => dirs.forEach((d) => rmSync(d, { recursive: true, force: true })));

let api;
before(async () => {
  api = await startFakeReleasesApi();
});
after(() => api.close());

/** What an updater reads from the fake: the owner's list and `latest`. */
async function observe(releases) {
  api.setReleases(releases);
  const all = (await getJson(`${api.base}?as=owner`)).body;
  const latest = await getJson(`${api.base}/latest`);
  return { all, latest, problems: structureProblems({ all, latest: latest.status === 200 ? latest.body : null }) };
}

describe('the fake releases API', () => {
  it('lists published releases newest first, hides drafts and answers latest like GitHub', async () => {
    const [stable, rc] = [plannedRelease('1.5.0', { id: 1, createdAt: '2026-12-20T10:00:00Z' }), plannedRelease('1.6.0-rc.1', { id: 2, createdAt: '2026-12-22T10:00:00Z' })];
    const draft = plannedRelease('1.7.0', { id: 3, createdAt: '2026-12-23T10:00:00Z', draft: true });
    api.setReleases([stable, rc, draft]);
    assert.deepEqual((await getJson(api.base)).body.map((r) => r.tag_name), ['v1.6.0-rc.1', 'v1.5.0']);
    assert.deepEqual((await getJson(`${api.base}?as=owner`)).body.map((r) => r.tag_name), ['v1.7.0', 'v1.6.0-rc.1', 'v1.5.0']);
    assert.equal((await getJson(`${api.base}/latest`)).body.tag_name, 'v1.5.0');
    assert.equal((await getJson(`${api.base}/tags/v1.7.0`)).status, 404);
    assert.equal((await getJson(`${api.base}/tags/v1.6.0-rc.1`)).body.prerelease, true);
    api.setReleases([rc]);
    assert.equal((await getJson(`${api.base}/latest`)).status, 404);
  });

  it('is on localhost only', () => {
    assert.match(api.base, /^http:\/\/127\.0\.0\.1:\d+\//);
  });
});

describe('the release structure', () => {
  const all = cases();
  for (const c of all) {
    it(`${c.name}: ${c.problems.length ? 'is refused' : 'works for updaters'}`, async () => {
      const { problems } = await observe(c.releases);
      if (c.problems.length === 0) assert.deepEqual(problems, []);
      else {
        assert.ok(problems.length > 0, 'no problem reported');
        for (const expected of c.problems) assert.ok(problems.some((p) => p.includes(expected)), `expected a problem with ${JSON.stringify(expected)}; got ${JSON.stringify(problems)}`);
      }
    });
  }

  it('one release per tag, every tag v<version>, release candidates flagged as pre-releases', async () => {
    const { all: seen } = await observe(all[1].releases);
    assert.equal(new Set(seen.map((r) => r.tag_name)).size, seen.length);
    for (const r of seen) assert.equal(r.prerelease, r.tag_name.includes('-rc.'), r.tag_name);
  });

  it('latest stays the stable release when a pre-release is newer', async () => {
    const { latest, all: seen } = await observe(all.find((c) => c.name === 'prerelease-newer-than-stable').releases);
    assert.equal(seen[0].tag_name, 'v1.6.0-rc.1', 'the pre-release is the newest release');
    assert.equal(latest.body.tag_name, 'v1.5.0');
  });

  it('an updater filtering by the pattern selects exactly one APK per ABI, and a different one for each', async () => {
    const { latest } = await observe(all[0].releases);
    const picked = ABIS.map((abi) => {
      const hits = latest.body.assets.filter((a) => updaterPattern(abi).test(a.name));
      assert.equal(hits.length, 1, abi);
      return hits[0].name;
    });
    assert.equal(new Set(picked).size, ABIS.length);
    assert.deepEqual(picked, apkNames('1.5.0'));
  });

  it('a release folder staged and summed by assets.mjs publishes exactly the names the fake releases use', () => {
    const dir = mkdtempSync(join(tmpdir(), 'golpo-compat-'));
    dirs.push(dir);
    const built = join(dir, 'built');
    mkdirSync(built);
    const apks = ABIS.map((abi) => {
      const file = join(built, `made-up-${abi}.bin`);
      writeFileSync(file, `made-up bytes of ${abi}`);
      return { abi, file };
    });
    const out = join(dir, 'out');
    stageAssets({ apks, version: '1.5.0', outDir: out });
    writeFileSync(join(out, ipaName('1.5.0')), 'a stand-in IPA');
    generateChecksums({ dir: out, version: '1.5.0', root: dir, check: () => ({ publishable: true, problems: [], notes: [], files: [] }) });
    const names = readdirSync(out).sort();
    assert.deepEqual(names, [...apkNames('1.5.0'), ipaName('1.5.0'), SUMS_NAME].sort());
    for (const n of names) assert.ok(publishedAssets('1.5.0').includes(n), n);
  });
});

describe('the answers of latest, shared with the app', () => {
  const manifest = [];
  for (const c of cases()) {
    it(`${c.name}`, async () => {
      const { latest } = await observe(c.releases);
      const file = `${c.name}.latest.json`;
      manifest.push({ name: c.name, installed: c.installed, status: latest.status, file, app: c.app, structure: c.problems.length ? 'broken' : 'ok', appAssetsPresent: !c.problems.some((p) => p.includes('asset ')) });
      const text = `${JSON.stringify(latest.body, null, 2)}\n`;
      if (write) {
        mkdirSync(answers, { recursive: true });
        writeFileSync(join(answers, file), text);
      }
      assert.equal(readFileSync(join(answers, file), 'utf8'), text, `${file} is out of date: run with UPDATER_COMPAT_WRITE=1`);
    });
  }
  it('the manifest the app test reads lists every case', () => {
    const text = `${JSON.stringify(manifest, null, 2)}\n`;
    if (write) writeFileSync(join(answers, 'cases.json'), text);
    assert.equal(readFileSync(join(answers, 'cases.json'), 'utf8'), text, 'cases.json is out of date: run with UPDATER_COMPAT_WRITE=1');
  });
});
