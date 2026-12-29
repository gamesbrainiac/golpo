// Task 4.9: `make release-publish` (`npm test -- publish`) against a fake GitHub on 127.0.0.1, with throwaway keys and a made-up
// token. The three refusals come before any secret; a failure at any step leaves no published release and an unchanged source.
import assert from 'node:assert/strict';
import { appendFileSync, chmodSync, copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { after, describe, it } from 'node:test';
import { validateSource } from '../schema/validate.mjs';
import { verifyRelease } from '../provenance.mjs';
import { publicKeyLine } from '../release-signature.mjs';
import { allowedAssets } from '../release-structure.mjs';
import { ApiError, addresses, checkedPath, createReleasesApi } from '../releases-api.mjs';
import { accountOfThisMac, createStop, reason } from '../owner-run.mjs';
import { parseOptions } from '../release-publish.mjs';
import { createPlanStep } from '../plan-step.mjs';
import { REAL_ROOT } from './android-open-fixture.mjs';
import { NOTES, OWNER, approved, createPublishFixture, makeToken, oldRelease, startFakeGitHub, withRelease } from './publish-fixture.mjs';
import { git, keyNeedles, leaksIn } from './sign-apk-fixture.mjs';

const TIMEOUT = { timeout: 180_000 };
const cleanups = [];
after(async () => {
  for (const c of cleanups) await c();
});
const fixture = (options) => {
  const f = createPublishFixture(options);
  cleanups.push(() => f.cleanup());
  return f;
};
const github = async (f, state = withRelease()) => {
  const g = await startFakeGitHub({ token: f.token, ...state });
  cleanups.push(() => g.close());
  return g;
};
const R = '/repos/gamesbrainiac/golpo-releases';
const names = (r) => r.assets.map((a) => a.name).sort();
/** What everybody sees of the releases repository. */
const view = (g) => ({ releases: g.state.releases.filter((r) => !r.draft).map((r) => [r.tag_name, names(r)]), files: { ...g.state.files }, commits: g.state.commits.length });
const withFile = async (file, change, body) => {
  const bytes = existsSync(file) ? readFileSync(file) : null;
  try {
    change(file);
    await body();
  } finally {
    if (bytes) writeFileSync(file, bytes);
    else rmSync(file, { force: true });
  }
};

describe('a good run', TIMEOUT, () => {
  const f = fixture();
  it('publishes a stable release with all its assets, and lists it in one last commit', async () => {
    const g = await github(f);
    const r = await f.run(g);
    assert.equal(r.error, null, r.out);
    assert.deepEqual(r.asked, ['plan', 'tag', 'token', 'apks', 'release'], 'the refusals first, then the token, then the keys');
    const [old, made] = g.state.releases;
    assert.equal(old.tag_name, 'v1.3.2');
    assert.deepEqual([made.tag_name, made.draft, made.prerelease, made.latest, made.name], ['v1.4.0', false, false, true, 'Golpo 1.4.0']);
    assert.deepEqual(names(made), [...allowedAssets('1.4.0')].sort());
    assert.ok(made.body.includes(NOTES.trim()), 'the approved notes, word for word');
    assert.match(made.body, /ssh-keygen -Y verify/);
    // the assets on GitHub are a genuine release
    const dir = mkdtempSync(join(f.base, 'downloaded-'));
    for (const a of made.assets) writeFileSync(join(dir, a.name), a.data);
    assert.deepEqual(verifyRelease({ dir, tag: 'v1.4.0', publicKeyText: publicKeyLine(f.signingKey.raw) }).problems, []);
    // one commit, after the publication
    assert.equal(g.state.commits.length, 2);
    const { message, files } = g.state.commits[1];
    assert.equal(message, 'release: v1.4.0');
    assert.deepEqual(Object.keys(files).sort(), ['altstore/source.json', 'checksums/1.4.0/SHA256SUMS', 'checksums/1.4.0/SHA256SUMS.sig']);
    assert.equal(files['checksums/1.4.0/SHA256SUMS'], readFileSync(join(dir, 'SHA256SUMS'), 'utf8'));
    const source = JSON.parse(files['altstore/source.json']);
    assert.deepEqual(validateSource(source), []);
    assert.deepEqual(source.apps[0].versions.map((v) => v.version), ['1.4.0', '1.3.2']);
    assert.equal(source.apps[0].versions[0].size, made.assets.find((a) => a.name.endsWith('.ipa')).size);
    const lines = g.requests.map((q) => q.line);
    const at = (line) => lines.lastIndexOf(line);
    assert.ok(at(`PATCH ${R}/releases/${made.id}`) < at(`POST ${R}/git/trees`), 'the source comes after the publication');
    assert.equal(lines.at(-1), `PATCH ${R}/git/refs/heads/main`, 'and is the last thing that happens');
    assert.deepEqual(f.leftovers(), ['public']);
  });
  it('is not done twice: the signed files, the release and the ledger each stop it', async () => {
    const g = await github(f);
    assert.match((await f.run(g)).error.message, /public exists: an earlier run signed files there/);
    assert.deepEqual(g.requests, []);
    f.reset();
    assert.equal((await f.run(g)).error, null);
    f.reset();
    const again = await f.run(g);
    assert.match(again.error.message, /v1\.4\.0 was released before \(checksums\/1\.4\.0 exists\)\. A version is never released twice/);
    assert.deepEqual(again.asked, ['plan', 'tag', 'token'], 'no key was asked for');
  });
  it('the very first release starts the source from the app\'s base source', async () => {
    const g = await github(f, {});
    const r = await f.run(g);
    assert.equal(r.error, null, r.out);
    const source = JSON.parse(g.state.files['altstore/source.json']);
    assert.deepEqual(source.apps[0].versions.map((v) => v.version), ['1.4.0']);
    f.reset();
  });
  it('a problem that was on the releases page before is no reason to stop', async () => {
    const state = withRelease();
    state.releases.push(oldRelease('1.2.0', { id: 12, createdAt: '2026-11-01T10:00:00Z', names: ['SHA256SUMS'] }));
    const g = await github(f, state);
    assert.equal((await f.run(g)).error, null);
    f.reset();
  });
  it('the token goes to the releases repository and to /user, is in no address and never reaches the host of the files', async () => {
    const g = await github(f);
    assert.equal((await f.run(g)).error, null);
    for (const q of g.requests) {
      assert.ok(!q.url.includes(f.token), q.line);
      if (q.authorization === null) assert.match(q.line, /^(?:HEAD \/web|GET \/blob)\//);
      else assert.match(q.line, /^(?:GET \/user$|\w+ (?:\/uploads)?\/repos\/gamesbrainiac\/golpo-releases(?:\/|$))/);
    }
    assert.equal(g.requests.filter((q) => q.line.startsWith('GET /blob/')).length, 10, 'every asset was downloaded again');
    f.reset();
  });
});

describe('a pre-release', TIMEOUT, () => {
  it('is marked as one, does not become the latest and is recorded in the ledger, not in the source', async () => {
    const f = fixture({ tag: 'v1.5.0-rc.1' });
    const g = await github(f);
    const before = g.state.files['altstore/source.json'];
    const r = await f.run(g);
    assert.equal(r.error, null, r.out);
    const made = g.state.releases[1];
    assert.deepEqual([made.tag_name, made.draft, made.prerelease, made.latest], ['v1.5.0-rc.1', false, true, undefined]);
    assert.deepEqual(Object.keys(g.state.commits[1].files).sort(), ['checksums/1.5.0-rc.1/SHA256SUMS', 'checksums/1.5.0-rc.1/SHA256SUMS.sig']);
    assert.equal(g.state.files['altstore/source.json'], before);
  });
});

describe('the refusals, all before a secret is read', TIMEOUT, () => {
  const f = fixture();
  let g;
  /** Refused: nothing secret was asked for, no request was made, and the key files were not even looked at. */
  const refused = async (pattern, options = {}) => {
    g ??= await github(f);
    const r = await f.run(g, { keystore: '/nowhere/a', signingKey: '/nowhere/b', ...options });
    assert.match(r.error?.message ?? 'no refusal', pattern);
    assert.deepEqual(r.asked.filter((a) => !['plan', 'tag'].includes(a)), []);
    assert.deepEqual(g.requests, []);
    assert.deepEqual(f.leftovers(), []);
    assert.ok(!(r.out + r.error.message).includes(f.code()), 'the right plan code is not given away');
    return r;
  };
  it('another GitHub account than the owner\'s, or none', async () => {
    const r = await refused(/the GitHub account of this Mac is somebody-else\. Only gamesbrainiac may run this/, { account: async () => 'somebody-else' });
    assert.deepEqual(r.asked, [], 'this is the first check');
    await refused(/account of this Mac is not known/, { account: async () => null });
    // the check that asks gh: a name from its settings, never its token
    f.gh('somebody-else');
    assert.equal(accountOfThisMac({ env: f.env }), 'somebody-else');
    f.gh(null);
    assert.equal(accountOfThisMac({ env: f.env }), null);
    f.gh(OWNER);
    assert.equal(accountOfThisMac({ env: f.env }), OWNER);
    assert.equal(accountOfThisMac({ env: { PATH: '/nowhere' } }), null);
    assert.deepEqual([...new Set(readFileSync(join(f.base, 'gh.log'), 'utf8').trim().split('\n'))], ['gh config get -h github.com user']);
  });
  it('no terminal', async () => assert.deepEqual((await refused(/needs the owner at a terminal/, { isTerminal: false })).asked, []));
  it('no plan: no code typed, no build result, notes that are not approved', async () => {
    await refused(/no plan code was typed: run `make release-prepare`/, { answers: { plan: ' ' } });
    const code = f.code();
    renameSync(f.result, `${f.result}.away`);
    const r = await f.run(g, { answers: { plan: code } });
    assert.match(r.error.message, /there is no plan to publish: there is no build result/);
    renameSync(`${f.result}.away`, f.result);
    await withFile(f.notes, (p) => writeFileSync(p, `<!-- golpo-release-notes status=draft -->\n${NOTES}`), () => refused(/NOT APPROVED/));
    await withFile(f.notes, (p) => appendFileSync(p, 'x'), () => refused(/was changed after the owner approved it/));
  });
  it('a plan that changed: other notes, also approved ones, another build output, another build', async () => {
    const plan = f.code();
    const changed = /this is not the plan that you read/;
    await withFile(f.notes, (p) => writeFileSync(p, approved(`${NOTES}- More.\n`)), () => refused(changed, { answers: { plan } }));
    for (const file of ['ios-open/golpo-open-1.4.0.ipa', 'android-open/PLACEHOLDER-DEBUG-SIGNED-golpo-open-1.4.0-arm64-v8a.apk', 'android-open/BUILD-RECORD.json', 'android-store/golpo-store-1.4.0.aab']) {
      await withFile(join(f.result, file), (p) => appendFileSync(p, ' '), () => refused(changed, { answers: { plan } }));
    }
    await withFile(join(f.result, 'BUILD-IDENTITY.json'), (p) => writeFileSync(p, readFileSync(p, 'utf8').replace('1a2b3c4d', '1a2b3c4e')), () => refused(changed, { answers: { plan } }));
    await refused(changed, { answers: { plan: '0000-0000-0000-0000-0000' } });
  });
  it('the tag was not typed', async () => {
    for (const tag of ['', 'yes', 'v1.4', 'v1.4.1', 'V1.4.0']) assert.deepEqual((await refused(/the tag was not typed/, { answers: { tag } })).asked, ['plan', 'tag']);
  });
  it('a source that is not the clean, tagged commit, a bad tag, a tag that is not on the default branch', async () => {
    await withFile(join(f.root, 'CHANGELOG.md'), (p) => appendFileSync(p, 'x'), () => refused(/uncommitted changes: CHANGELOG\.md/));
    git(f, 'commit', '-q', '--allow-empty', '-m', 'later');
    await refused(/the checked-out commit is not the one tag v1\.4\.0 points at/);
    git(f, 'reset', '-q', '--hard', 'HEAD~1');
    git(f, 'branch', 'elsewhere', git(f, 'commit-tree', '-m', 'x', 'HEAD^{tree}'));
    await refused(/is not on the default branch elsewhere/, { defaultBranch: 'elsewhere' });
    await refused(/is not v<major>/, { tag: '1.4.0' });
  });
  it('a key file that others can read, after the refusals and before the token', async () => {
    chmodSync(f.key.file, 0o644);
    const r = await f.run(g);
    chmodSync(f.key.file, 0o600);
    assert.match(r.error.message, /the keystore can be read by others/);
    assert.deepEqual(r.asked, ['plan', 'tag']);
  });
  it('the code may be typed without hyphens or in capitals', async () => {
    const r = await f.run(g, { answers: { plan: f.code().replaceAll('-', '').toUpperCase(), tag: 'no' } });
    assert.match(r.error.message, /the tag was not typed/);
  });
});

describe('the plan code in the plan of release-prepare', TIMEOUT, () => {
  const f = fixture();
  const plan = async (dryRun) => {
    let out = '';
    assert.equal(createPlanStep().run({ root: f.root, tag: f.tag, dryRun, notesFile: f.notes, io: { write: (t) => (out += t) } }), null);
    return out;
  };
  it('is printed, and is the one that release-publish computes', async () => {
    const out = await plan(false);
    assert.match(f.code(), /^(?:[0-9a-f]{4}-){4}[0-9a-f]{4}$/);
    assert.ok(out.includes(`plan code      ${f.code()}\n`));
  });
  it('a dry run has none', async () => assert.ok(!(await plan(true)).includes(f.code())));
});

describe('what the releases repository says before anything is signed', TIMEOUT, () => {
  const f = fixture();
  const refused = async (change, pattern, answers) => {
    const state = withRelease();
    const g = await github(f, state);
    change(g.state);
    const before = view(g);
    const r = await f.run(g, { answers });
    assert.match(r.error?.message ?? 'no refusal', pattern);
    assert.deepEqual(r.asked, ['plan', 'tag', 'token'], 'no key was asked for');
    assert.deepEqual(view(g), before);
    assert.ok(g.requests.every((q) => q.line.startsWith('GET ')), 'it only read');
    assert.deepEqual(f.leftovers(), []);
    assert.ok(!(r.out + r.error.message).includes(f.token));
  };
  it('a token of another account, and one that GitHub does not know', async () => {
    await refused((s) => (s.login = 'somebody-else'), /the token belongs to somebody-else, not to gamesbrainiac/);
    await refused(() => {}, /GitHub answered 401 to GET \/user/, { token: makeToken() });
  });
  it('a repository that is another one, private or archived', async () => {
    await refused((s) => (s.repo.full_name = 'gamesbrainiac/golpo'), /GitHub answered for gamesbrainiac\/golpo, not for/);
    await refused((s) => (s.repo.private = true), /is not public/);
    await refused((s) => (s.repo.archived = true), /is archived/);
  });
  it('a draft of the same version, a published one, an equal or higher version in the releases or in the ledger', async () => {
    await refused((s) => s.releases.push(oldRelease('1.4.0', { id: 14, draft: true })), /there is a draft of v1\.4\.0 already, left by a run that failed/);
    await refused((s) => s.releases.push(oldRelease('1.4.0', { id: 14 })), /v1\.4\.0 is published already/);
    await refused((s) => s.releases.push(oldRelease('1.5.0-rc.1', { id: 15 })), /v1\.5\.0-rc\.1 was released already, and v1\.4\.0 is not higher/);
    await refused((s) => (s.files['checksums/2.0.0/SHA256SUMS'] = 'withdrawn'), /v2\.0\.0 was released already/);
    await refused((s) => (s.files['checksums/notes/x'] = 'x'), /holds vnotes, which is no version/);
  });
  it('control and direction characters from the source or a tag never reach the terminal', async () => {
    const nasty = '\u001b[2J\u009b31m\u202eX\u2066';
    const inSource = (change) => (s) => { const j = JSON.parse(s.files['altstore/source.json']); change(j.apps[0]); s.files['altstore/source.json'] = JSON.stringify(j); };
    // the pattern takes the whole message: nothing but printable characters
    const clean = /^(?=[\s\S]*(?:\?|\\u001b)\[2J\?31m\?X\?)[\x20-\x7e\n]*$/;
    await refused(inSource((app) => (app[nasty] = 1)), clean);
    await refused(inSource((app) => (app.versions[0].minOSVersion = nasty)), clean);
    await refused(inSource((app) => (app.versions[0].version = nasty)), clean);
    await refused((s) => s.releases.push({ ...oldRelease('1.2.0', { id: 9 }), tag_name: nasty }), clean);
  });
  it('a source that is broken or lists the version already', async () => {
    await refused((s) => (s.files['altstore/source.json'] = '{'), /altstore\/source\.json of the releases repository is not JSON/);
    await refused((s) => (s.files['altstore/source.json'] = s.files['altstore/source.json'].replaceAll('1.3.2', '1.4.0').replace('1030299', '1040099')), /version 1\.4\.0 is already listed/);
  });
});

describe('a failure at any step leaves no published release and an unchanged source', TIMEOUT, () => {
  const f = fixture();
  /** Runs into the fault. `draftLeft`: the release was public for a moment and is a draft again. */
  async function fails(set, pattern, { draftLeft = false, options, code = 1 } = {}) {
    const g = await github(f);
    const before = view(g);
    const more = set(g) ?? {};
    const r = await f.run(g, { ...options, ...more });
    assert.match(r.error ? reason(r.error) : 'no failure', pattern, r.out);
    assert.equal(r.error.code ?? 1, code);
    assert.deepEqual(view(g), before, 'nothing that people see has changed');
    assert.deepEqual(g.state.releases.filter((x) => x.draft).map((x) => x.tag_name), draftLeft ? ['v1.4.0'] : []);
    assert.deepEqual(f.leftovers(), [], 'no signed file is left');
    assert.match(r.out, draftLeft ? /v1\.4\.0 is a draft again.*\n.*altstore\/source\.json and checksums\/ are unchanged/ : /Nothing was changed on GitHub|(?:draft|release) of this run (?:is|was found and) deleted|GitHub refused to make the draft|No draft of this run was seen, but GitHub did not answer whether it made one, and it may still appear/);
    assert.ok(!(r.out + r.error.message).includes(f.token), 'the token is not shown');
    return { g, r };
  }
  const at = (method, path) => new RegExp(`^${method} (?:/uploads)?${R}${path}$`);

  it('signing: the owner stops it, a command fails, a file is changed between plan and signing', async () => {
    await fails(() => ({ sign: { ...f.sign, apks: async () => 1 } }), /signing the APKs failed/);
    await fails(() => ({ sign: { ...f.sign, release: async () => 130 } }), /signing SHA256SUMS failed/, { code: 130 });
    const ipa = join(f.result, 'ios-open/golpo-open-1.4.0.ipa');
    await withFile(ipa, () => {}, () => fails((g) => g.fault(at('GET', '/releases/latest'), () => appendFileSync(ipa, 'x')), /golpo-open-1\.4\.0\.ipa changed after the plan was checked/));
  });
  it('signing: files that do not verify', async () => {
    await fails(() => ({ sign: { ...f.sign, release: async (o) => { await f.sign.release(o); writeFileSync(join(o.dir, 'SHA256SUMS.sig'), 'x'); return 0; } } }), /the signed release does not verify:\s+SHA256SUMS\.sig: not a signature/);
    await fails(() => ({ sign: { ...f.sign, release: async () => 0 } }), /does not hold exactly the files of a release/);
    await fails(() => ({ sign: { ...f.sign, apks: async (o) => { await f.sign.apks(o); copyFileSync(join(o.input, 'PLACEHOLDER-DEBUG-SIGNED-golpo-open-1.4.0-x86_64.apk'), join(o.out, 'golpo-open-1.4.0-x86_64.apk')); return 0; } } }), /x86_64\.apk/);
  });
  it('the draft: refused, cut off, created although the answer was lost', async () => {
    await fails((g) => g.fault(at('POST', '/releases'), 422), /GitHub answered 422 to POST/);
    await fails((g) => g.fault(at('POST', '/releases'), 'drop'), /POST .*\/releases: ECONNRESET/);
    const { g } = await fails((x) => x.fault(at('POST', '/releases'), 'lost'), /ECONNRESET/);
    assert.ok(g.requests.some((q) => q.line.startsWith('DELETE ')), 'the draft was found and deleted');
  });
  it('an upload: refused, cut off, lost, another size, the file changed', async () => {
    const upload = at('POST', '/releases/\\d+/assets');
    for (const [what, pattern] of [[500, /GitHub answered 500 to POST/], ['drop', /ECONNRESET|EPIPE/], ['lost', /ECONNRESET|EPIPE/]]) await fails((g) => g.fault(upload, what), pattern);
    const third = (g, what) => (g.fault(upload, () => {}, 2), g.fault(upload, what));
    const { g } = await fails((x) => third(x, 502), /GitHub answered 502/);
    assert.equal(g.requests.filter((q) => upload.test(q.line)).length, 3, 'it was not tried again');
    await fails((x) => x.fault(at('POST', '/releases'), () => appendFileSync(join(f.result, 'publishing/public/golpo-open-1.4.0.ipa'), 'x')), /golpo-open-1\.4\.0\.ipa|assets: /);
  });
  const draftOf = (s) => s.releases.at(-1);
  it('the check of the hashes: other bytes, a download that fails or is sent elsewhere', async () => {
    const asset = at('GET', '/releases/assets/\\d+');
    await fails((g) => g.fault(asset, (s) => (draftOf(s).assets[2].served = Buffer.from('other'))), /golpo-open-1\.4\.0-arm64-v8a\.apk: what GitHub gives back is not what was uploaded/);
    await fails((g) => g.fault(asset, 500, 3), /GitHub answered 500 to GET/);
    await fails((g) => g.fault(asset, (s) => (s.sendTo = 'https://example.invalid/x')), /was sent to example\.invalid, which is not a host of GitHub's files/);
  });
  it('the structure check: an asset that is missing, foreign or not complete, a wrong flag', async () => {
    const read = at('GET', '/releases/\\d+');
    const with_ = (change) => (g) => g.fault(read, (s) => change(draftOf(s)));
    await fails(with_((d) => d.assets.splice(3, 1)), /does not hold exactly the files of the release/);
    await fails(with_((d) => (d.assets[4].name = 'golpo-open-1.4.0-universal-signed.apk')), /does not hold exactly the files/);
    await fails(with_((d) => (d.assets[4].state = 'starter')), /updaters could not work with this release:\s+v1\.4\.0: golpo-open-1\.4\.0-universal\.apk is not completely uploaded/);
    await fails(with_((d) => (d.prerelease = true)), /the draft on GitHub is not the one that was asked for/);
  });
  it('the attestation seam', async () => {
    await fails(() => ({ hook: async () => { throw Object.assign(new Error('no'), { asset: 'golpo-open-1.4.0.ipa' }); } }), /attestation failed for asset golpo-open-1\.4\.0\.ipa/);
  });
  const patch = at('PATCH', '/releases/\\d+');
  it('the publication: refused, cut off, published although the answer was lost', async () => {
    await fails((g) => g.fault(patch, 422), /GitHub answered 422 to PATCH/);
    await fails((g) => g.fault(patch, 'drop'), /ECONNRESET/);
    // nobody can say whether it is public: it is taken for public
    await fails((g) => (g.fault(patch, 'lost'), g.fault(at('GET', '/releases/\\d+'), () => {}), g.fault(at('GET', '/releases/\\d+'), 503, 3)), /ECONNRESET/, { draftLeft: true });
    // the answer was lost, but GitHub says that it is public: the run goes on
    const g = await github(f);
    g.fault(patch, 'lost');
    assert.equal((await f.run(g)).error, null);
    assert.equal(g.state.commits.length, 2);
    f.reset();
  });
  it('the published release: not to be downloaded without signing in, or not the latest', async () => {
    await fails((g) => g.fault(/^HEAD \/web/, 404, 1000), /cannot be downloaded without signing in/, { draftLeft: true });
    await fails((g) => g.fault(patch, (s) => (s.latestIs = 'v1.3.2')), /not as it must be:\s+.*v1\.3\.2/, { draftLeft: true });
  });
  it('the last commit: each of its requests, and a change that somebody else made meanwhile', async () => {
    for (const path of ['/git/trees', '/git/commits']) {
      await fails((g) => g.fault(at('POST', path), 500), /GitHub answered 500 to POST/, { draftLeft: true });
    }
    const ref = at('PATCH', '/git/refs/heads/main');
    await fails((g) => g.fault(ref, 422), /GitHub answered 422 to PATCH/, { draftLeft: true });
    // cut off once: the same update is sent again, and that is enough
    const cut = await github(f);
    cut.fault(ref, 'drop');
    assert.equal((await f.run(cut)).error, null);
    assert.equal(cut.state.commits.length, 2);
    f.reset();
    await fails((g) => g.fault(ref, (s) => s.commitByOther()), /not a fast forward/, { draftLeft: true });
    // it was made, only the answer was lost: that is no failure
    const g = await github(f);
    g.fault(ref, 'lost');
    const r = await f.run(g);
    assert.equal(r.error, null, r.out);
    assert.ok(g.state.files['checksums/1.4.0/SHA256SUMS']);
    f.reset();
  });
  it('a signal: during an upload and after the publication', async () => {
    for (const [match, draftLeft, pattern, code] of [[at('POST', '/releases/\\d+/assets'), false, /ABORT_ERR/, 1], [patch, true, /stopped \(SIGINT\)/, 130]]) {
      const stop = createStop();
      await fails((g) => g.fault(match, () => stop.request('SIGINT')), pattern, { draftLeft, options: { stop }, code });
    }
  });
  it('when it cannot be undone, it says what to look at', async () => {
    const g = await github(f);
    g.fault(at('POST', '/git/trees'), 500);
    g.fault(patch, () => {});
    g.fault(patch, 500, 4);
    const r = await f.run(g);
    assert.match(r.out, /LOOK AT https:\/\/github\.com\/gamesbrainiac\/golpo-releases\/releases NOW: v1\.4\.0 may be PUBLIC/);
    const h = await github(f);
    h.fault(at('POST', '/releases/\\d+/assets'), 500);
    h.fault(at('DELETE', '/releases/\\d+'), 500, 4);
    assert.match((await f.run(h)).out, /The draft of v1\.4\.0 may be left .*delete it on/);
    const p = await github(f);
    p.fault(patch, 'drop');
    p.fault(at('DELETE', '/releases/\\d+'), 500, 4);
    assert.match((await f.run(p)).out, /LOOK AT .* NOW: v1\.4\.0 could not be deleted .* may still make it PUBLIC/);
    const k = await github(f);
    k.fault(at('PATCH', '/git/refs/heads/main'), 'lost');
    k.fault(at('PATCH', '/git/refs/heads/main'), 503, 1000);
    k.fault(at('GET', '/git/ref/heads/main'), () => {}, 3);
    k.fault(at('GET', '/git/ref/heads/main'), 503, 1000);
    const { out } = await f.run(k);
    assert.match(out, /NOT KNOWN whether altstore\/source\.json and checksums\/ changed.*it may still happen/);
    assert.match(out, /AltStore LISTS 1\.4\.0, AND ITS DOWNLOAD ANSWERS 404/);
    assert.doesNotMatch(out, /are unchanged/);
  });
});

describe('what GitHub does later than it answers, and what is not this run\'s', TIMEOUT, () => {
  const f = fixture();
  const at = (method, path) => new RegExp(`^${method} ${R}${path}$`);
  const [CREATE, PUBLISH, REF, HEAD] = [at('POST', '/releases'), at('PATCH', '/releases/\\d+'), at('PATCH', '/git/refs/heads/main'), at('GET', '/git/ref/heads/main')];
  const run = async (g, options) => {
    const r = await f.run(g, options);
    f.reset();
    return { ...r, listed: JSON.parse(g.state.files['altstore/source.json'] ?? '{"apps":[{"versions":[]}]}').apps[0].versions.some((v) => v.version === '1.4.0'), of: g.state.releases.filter((x) => x.tag_name === 'v1.4.0') };
  };

  it('the last commit is carried out late, or others committed on top of it: that is a good release', async () => {
    for (const late of [1, 2, 4]) {
      const g = await github(f);
      g.fault(REF, { late });
      const r = await run(g);
      assert.equal(r.error, null, r.out);
      assert.ok(r.listed && !r.of[0].draft, `after ${late}`);
      assert.equal(g.state.commits.length, 2, 'made once');
    }
    const g = await github(f);
    g.fault(REF, 'lost');
    g.fault(HEAD, () => {}, 3); // the start, the check of the source, the head that the commit is made from
    g.fault(HEAD, (s) => s.commitByOther());
    assert.equal((await run(g)).error, null);
  });
  it('the last commit is made only after the run gave up: the release is a draft, and the run says that its download answers 404', async () => {
    const g = await github(f);
    g.fault(REF, { late: 1000 });
    g.fault(REF, 503, 1000);
    const r = await run(g);
    assert.match(r.out, /NOT KNOWN whether.*AltStore LISTS 1\.4\.0, AND ITS DOWNLOAD ANSWERS 404.*look again after some minutes/);
    assert.doesNotMatch(r.out, /unchanged/);
    // made while the release was taken back
    const h = await github(f);
    h.fault(REF, 503, 1000);
    h.fault(PUBLISH, () => {});
    h.fault(PUBLISH, (s) => { s.commitMade(); });
    const made = await run(h);
    assert.ok(made.of[0].draft);
    assert.match(made.out, /the commit "release: v1\.4\.0" \([0-9a-f]{12}\) was made after all\. AltStore LISTS 1\.4\.0, AND ITS DOWNLOAD ANSWERS 404.*Publish the draft on/);
  });
  it('the branch went another way: the commit can never be made, and only then "unchanged" is said', async () => {
    const g = await github(f);
    g.fault(REF, 'drop');
    g.fault(HEAD, () => {}, 3);
    g.fault(HEAD, (s) => s.commitByOther());
    const r = await run(g);
    assert.match(r.error.message, /went another way meanwhile/);
    assert.match(r.out, /source\.json and checksums\/ are unchanged/);
    assert.ok(!r.listed && r.of[0].draft);
  });
  it('the draft appears late: it is found and deleted, or the run says that it may still appear', async () => {
    const g = await github(f);
    g.fault(CREATE, { late: 3 });
    const found = await run(g);
    assert.match(found.out, /The draft of this run was found and deleted/);
    assert.deepEqual(found.of, []);
    const h = await github(f);
    h.fault(CREATE, { late: 1000 });
    const never = await run(h);
    assert.match(never.out, /No draft of this run was seen, but GitHub did not answer.*it may still appear\. Look at .*whose text ends with <!-- release-publish run [0-9a-f]{32} -->/);
    assert.doesNotMatch(never.out, /No draft is left/);
  });
  it('a draft that somebody else made is never deleted', async () => {
    const foreign = oldRelease('1.4.0', { id: 77, draft: true });
    // before the creation: the run stops
    const g = await github(f);
    const early = await run(g, { sign: { ...f.sign, release: async (o) => { g.state.releases.push(foreign); return f.sign.release(o); } } });
    assert.match(early.error.message, /a draft of v1\.4\.0 appeared during the run \(id 77\), and this run did not make it/);
    assert.deepEqual(early.of.map((x) => x.id), [77]);
    // at the same moment as the creation, which gets no answer
    for (const what of ['lost', 'drop']) {
      const h = await github(f);
      h.fault(CREATE, what);
      h.fault(at('GET', '/releases'), () => {}, 2);
      h.fault(at('GET', '/releases'), (s) => s.releases.push(foreign));
      const r = await run(h);
      assert.deepEqual(r.of.map((x) => x.id), [77], `${what}: only this run's draft is deleted`);
      assert.match(r.out, /There is a draft of v1\.4\.0 \(id 77\) that this run did not make\. It was left alone/);
    }
  });
  it('the mark of the run is never public', async () => {
    const g = await github(f);
    const r = await run(g);
    assert.equal(r.error, null, r.out);
    assert.doesNotMatch(r.of[0].body, /release-publish run/);
    assert.ok(r.of[0].body.includes(NOTES.trim()));
  });
  it('the publication is carried out late: it is deleted before, or made a draft again', async () => {
    const g = await github(f);
    g.fault(PUBLISH, { late: 2 });
    const r = await run(g);
    assert.deepEqual(r.of, []);
    assert.doesNotMatch(r.out, /Nothing was published/);
    const h = await github(f);
    h.fault(PUBLISH, { late: 8 });
    h.fault(at('GET', '/releases/\\d+'), () => {});
    h.fault(at('GET', '/releases/\\d+'), 503, 3);
    const again = await run(h);
    assert.match(again.out, /v1\.4\.0 is a draft again/);
    assert.deepEqual(again.of.map((x) => x.draft), [true]);
    assert.equal(h.requests.filter((q) => PUBLISH.test(q.line)).length, 3, 'published, taken back, taken back again');
  });
  it('a missing source.json is refused after a stable release, in the ledger or on the releases page, and at the last commit', async () => {
    const without = (change = () => {}) => { const s = withRelease(); delete s.files['altstore/source.json']; change(s); return s; };
    for (const state of [without(), without((s) => (s.releases = [])), without((s) => delete s.files['checksums/1.3.2/SHA256SUMS'])]) {
      const g = await github(f, state);
      const r = await run(g);
      assert.match(r.error?.message ?? 'no refusal', /altstore\/source\.json is missing in .* although a stable version was released before/);
      assert.ok(!r.asked.includes('apks'));
      assert.equal(g.state.commits.length, 1);
    }
    const g = await github(f);
    g.fault(PUBLISH, (s) => delete s.files['altstore/source.json']);
    assert.match((await run(g)).error?.message ?? 'no refusal', /is missing in/);
    // only pre-releases before: this is the first entry
    const h = await github(f, { releases: [oldRelease('1.4.0-rc.1', { id: 5 })] });
    const first = await run(h);
    assert.equal(first.error, null, first.out);
    assert.ok(first.listed);
  });
  it('immutable releases: asked about before anything is signed, refused on the draft, named when nothing can be taken back', async () => {
    const immutable = () => { const s = withRelease(); s.releases[0].immutable = true; return s; };
    const g = await github(f, immutable());
    const r = await run(g);
    assert.match(r.error?.message ?? 'no refusal', /"Immutable releases" must be off/);
    assert.deepEqual(r.asked, ['plan', 'tag', 'token', 'immutable']);
    assert.equal((await run(await github(f, immutable()), { answers: { immutable: 'off' } })).error, null, 'the owner looked: it is off now');
    const h = await github(f);
    h.fault(at('GET', '/releases/\\d+'), (s) => (s.releases.at(-1).immutable = true));
    const draft = await run(h);
    assert.match(draft.error?.message ?? 'no refusal', /shows the draft as immutable/);
    assert.deepEqual(draft.of, []);
    const k = await github(f);
    k.state.immutableReleases = true;
    k.fault(at('POST', '/git/trees'), 500);
    const stuck = await run(k);
    assert.match(stuck.out, /may be PUBLIC, and it could not be made a draft again .*GitHub shows it as IMMUTABLE, and that is why: "Immutable releases" is on/);
    const m = await github(f);
    m.fault(at('POST', '/git/trees'), 500);
    m.fault(PUBLISH, () => {});
    m.fault(PUBLISH, 500, 4);
    assert.match((await run(m)).out, /If "Immutable releases" is on .* that may be why/);
  });
});

describe('the client of the API', TIMEOUT, () => {
  it('makes no request but to the releases repository', () => {
    for (const [method, path] of [
      ['GET', '/repos/gamesbrainiac/golpo'], ['GET', '/repos/gamesbrainiac/golpo/releases'], ['GET', '/repos/gamesbrainiac/golpo-releases-2/releases'], ['POST', '/user'], ['GET', '/user/repos'], ['POST', '/user/repos'],
      ['GET', `${R}/../golpo/releases`], ['GET', `${R}/%2e%2e/golpo`], ['GET', `${R}//x`], ['GET', `${R}#/x`], ['GET', '/'], ['DELETE', '/repos/gamesbrainiac'],
    ]) assert.throws(() => checkedPath(method, path), (e) => e instanceof ApiError && /is not a request to the releases repository/.test(e.message), `${method} ${path}`);
    for (const [method, path] of [['GET', '/user'], ['GET', R], ['PATCH', `${R}/releases/1`], ['GET', `${R}/contents/altstore/source.json?ref=a`]]) assert.equal(checkedPath(method, path), path);
  });
  it('knows GitHub and a fake on this machine, and no other address', () => {
    assert.deepEqual(addresses(), { api: 'https://api.github.com', uploads: 'https://uploads.github.com', web: 'https://github.com' });
    for (const bad of ['https://example.invalid', 'http://example.invalid', 'http://127.0.0.1.example.invalid', 'ftp://127.0.0.1']) assert.equal(addresses(bad), null, bad);
  });
  it('tries a read three times and a change once', async () => {
    const token = makeToken();
    const g = await startFakeGitHub({ token });
    cleanups.push(() => g.close());
    const api = createReleasesApi({ token, at: addresses(g.url), wait: async () => {} });
    g.fault(/^GET \/user$/, 502, 2);
    assert.equal((await api.user()).login, OWNER);
    g.fault(/^GET \/user$/, 'drop', 3);
    await assert.rejects(api.user(), (e) => e instanceof ApiError && e.status === null && !e.unknown);
    g.fault(/^POST /, 502, 1);
    await assert.rejects(api.createDraft({ tag_name: 'v1.0.0' }), (e) => e.unknown === true && !e.message.includes(token) && /\[token\]/.test(e.message));
    assert.equal(g.state.releases.length, 0);
  });
});

describe('the options', () => {
  it('come from the arguments or from make, and a mistake never repeats a value', () => {
    const env = { GOLPO_TAG: 'v1.4.0', GOLPO_PUBLISH_KEYSTORE: '/a', GOLPO_PUBLISH_SIGNING_KEY: '/b', GOLPO_PUBLISH_ALIAS: '', GOLPO_NOTES: '' };
    const { at, ...rest } = parseOptions([], env);
    assert.deepEqual(rest, { tag: 'v1.4.0', keystore: '/a', signingKey: '/b' });
    assert.equal(at.api, 'https://api.github.com');
    const bad = (argv, e, pattern) => assert.throws(() => parseOptions(argv, e), (x) => x.code === 2 && pattern.test(x.message) && !/secret-value/.test(x.message));
    bad([], {}, /TAG is missing/);
    bad([], { ...env, GOLPO_PUBLISH_KEYSTORE: '' }, /KEYSTORE is missing/);
    bad(['--token', 'secret-value'], env, /does not belong here/);
    bad(['--tag'], env, /--tag needs a value/);
    bad(['--api', 'https://secret-value.invalid'], env, /fake API on this machine only/);
  });
  it('make hands them over without a shell or make reading them', () => {
    const dir = mkdtempSync(join(tmpdir(), 'golpo-publish-make-'));
    cleanups.push(() => rmSync(dir, { recursive: true, force: true }));
    mkdirSync(join(dir, 'tools/release'), { recursive: true });
    copyFileSync(join(REAL_ROOT, 'tools/versions.env'), join(dir, 'tools/versions.env'));
    writeFileSync(join(dir, 'tools/release/release-publish.sh'), '#!/bin/sh\nenv\n', { mode: 0o755 });
    const nasty = '/k/$(shell touch made)`touch made`;"x';
    const r = spawnSync('make', ['-f', join(REAL_ROOT, 'Makefile'), 'release-publish', 'TAG=v1.4.0', `KEYSTORE=${nasty.replaceAll('$', '$$')}`, 'SIGNING_KEY=/k/b'], { cwd: dir, encoding: 'utf8' });
    assert.equal(r.status, 0, r.stderr);
    assert.match(r.stdout, /^GOLPO_TAG=v1\.4\.0$/m);
    assert.match(r.stdout, /^GOLPO_PUBLISH_SIGNING_KEY=\/k\/b$/m);
    assert.match(r.stdout, /^GOLPO_PUBLISH_KEYSTORE=\/k\/.*touch made.*;"x$/m);
    assert.doesNotMatch(r.stdout, /^(?:KEYSTORE|SIGNING_KEY)=/m);
    assert.ok(!existsSync(join(dir, 'made')));
  });
});

describe('the whole command on a terminal', { ...TIMEOUT, skip: !existsSync('/usr/bin/expect') && 'needs /usr/bin/expect (part of macOS)' }, () => {
  const f = fixture();
  /** Starts release-publish.sh with its real signing commands and types `answers`, each at its question. */
  const typed = (g, answers, { gh = OWNER, env = {} } = {}) => new Promise((resolve) => {
    f.gh(gh);
    const command = ['bash', join(f.root, 'tools/release/release-publish.sh'), '--tag', f.tag, '--keystore', f.key.file, '--signing-key', f.signingKey.file, '--api', g.url, '--default-branch', 'main'];
    const program = `set answers $env(ANSWERS)
unset env(ANSWERS)
set timeout 120
spawn -noecho ${command.join(' ')}
foreach {question a} $answers { expect $question; after 200; send -- "$a\\r" }
expect eof
exit [lindex [wait] 3]
`;
    const child = spawn('/usr/bin/expect', ['-c', program], { cwd: f.base, env: { ...f.env, ...env, ANSWERS: answers.map((a) => `{${a}}`).join(' ') } });
    let out = '';
    child.stdout.on('data', (d) => (out += d));
    child.stderr.on('data', (d) => (out += d));
    child.on('close', (code) => resolve({ code, out }));
  });
  const PLAN = 'you read: ';
  const TAG = 'else stops: ';
  const TOKEN = 'Token for';
  const needles = () => [['token', Buffer.from(f.token)], ['password', Buffer.from(f.key.password)], ...keyNeedles(f.key), ...f.signingKey.needles];

  it('asks, signs and publishes, and shows and leaves no secret anywhere', async () => {
    const g = await github(f);
    const r = await typed(g, [PLAN, f.code(), TAG, f.tag, TOKEN, f.token, 'Keystore password', f.key.password, 'Passphrase of', f.signingKey.passphrase]);
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /PASS: v1\.4\.0 is public/);
    assert.deepEqual(g.state.releases.map((x) => [x.tag_name, x.draft]), [['v1.3.2', false], ['v1.4.0', false]]);
    for (const [what, needle] of needles()) assert.ok(!Buffer.from(r.out).includes(needle), `${what} on the terminal`);
    assert.deepEqual(leaksIn(f.base, needles()), [], 'in no file, and in no argument or environment of keytool and apksigner');
    f.reset();
  });
  it('takes neither the login of gh nor a classic token, and ctrl-C at a question ends it', async () => {
    const g = await github(f);
    const wrong = `gho_${'x'.repeat(36)}`;
    const r = await typed(g, [PLAN, f.code(), TAG, f.tag, TOKEN, wrong, TOKEN, `ghp_${'x'.repeat(36)}`, TOKEN, wrong]);
    assert.equal(r.code, 1, r.out);
    assert.match(r.out, /not a fine-grained GitHub token/);
    assert.ok(!r.out.includes(wrong));
    const stopped = await typed(g, [PLAN, '\u0003']);
    assert.equal(stopped.code, 130, stopped.out);
    assert.deepEqual(g.requests, []);
    assert.deepEqual(f.leftovers(), []);
  });
  it('does not use a token from the environment, and refuses another account and a pipe', async () => {
    const g = await github(f);
    const other = await typed(g, [], { gh: 'somebody-else', env: { GH_TOKEN: f.token, GITHUB_TOKEN: f.token } });
    assert.equal(other.code, 1, other.out);
    assert.match(other.out, /the GitHub account of this Mac is somebody-else/);
    f.gh(OWNER);
    const piped = spawnSync('bash', [join(f.root, 'tools/release/release-publish.sh'), '--tag', f.tag, '--keystore', f.key.file, '--signing-key', f.signingKey.file, '--api', g.url], { cwd: f.base, encoding: 'utf8', input: `${f.code()}\n${f.tag}\n${f.token}\n`, env: f.env });
    assert.equal(piped.status, 2, piped.stdout + piped.stderr);
    assert.match(piped.stderr, /needs the owner at a terminal/);
    assert.deepEqual(g.requests, []);
  });
});
