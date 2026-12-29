// Task 4.11: `make release-withdraw` (`npm test -- withdraw`) against the fake GitHub of publish-fixture.mjs on 127.0.0.1, with a
// made-up token. The order is the point: at no request may the AltStore source list a version whose release is not public.
import assert from 'node:assert/strict';
import { chmodSync, copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { delimiter, join } from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { after, describe, it } from 'node:test';
import { addVersion, withdrawVersion } from '../altstore.mjs';
import { validateSource } from '../schema/validate.mjs';
import { createStop } from '../owner-run.mjs';
import { newestStable } from '../release-structure.mjs';
import { addresses } from '../releases-api.mjs';
import { parseOptions, runWithdraw } from '../release-withdraw.mjs';
import { REAL_ROOT } from './android-open-fixture.mjs';
import { OWNER, makeToken, oldRelease, startFakeGitHub, withRelease } from './publish-fixture.mjs';

const TIMEOUT = { timeout: 60_000 };
const cleanups = [];
after(async () => {
  for (const c of cleanups) await c();
});
const token = makeToken();
const TAG = 'v1.4.0';
const SOURCE = 'altstore/source.json';
const R = '/repos/gamesbrainiac/golpo-releases';
const at = (method, path) => new RegExp(`^${method} ${R}${path}$`);
const [DRAFT, REF, HEAD, RELEASE] = [at('PATCH', '/releases/\\d+'), at('PATCH', '/git/refs/heads/main'), at('GET', '/git/ref/heads/main'), at('GET', '/releases/\\d+')];

/** The releases repository after 1.3.2 and 1.4.0 (or only the versions named), each published as release-publish leaves it. */
function published(versions = ['1.3.2', '1.4.0']) {
  const state = withRelease(versions[0]);
  for (const [i, version] of versions.slice(1).entries()) {
    state.releases.push(oldRelease(version, { id: 14 + i, createdAt: `2026-12-${10 + i}T10:00:00Z` }));
    state.files[`checksums/${version}/SHA256SUMS`] = 'sums\n';
    if (!version.includes('-rc.')) state.files[SOURCE] = `${JSON.stringify(addVersion(JSON.parse(state.files[SOURCE]), { version, size: 3, date: '2026-12-10T10:00:00Z', notes: 'new' }), null, 2)}\n`;
  }
  return state;
}
const github = async (state = published()) => {
  const g = await startFakeGitHub({ token, ...state });
  cleanups.push(() => g.close());
  return g;
};
/** The versions in the source; none when it is missing or broken. */
const listed = (g) => {
  try {
    return JSON.parse(g.state.files[SOURCE]).apps.flatMap((a) => a.versions.map((v) => v.version));
  } catch {
    return [];
  }
};
const drafts = (g) => g.state.releases.map((r) => [r.tag_name, r.draft]);
const changes = (g) => g.requests.filter((q) => !/^(?:GET|HEAD) /.test(q.line)).map((q) => q.line);
const latest = async (g) => {
  const r = await fetch(`${g.url}${R}/releases/latest`, { headers: { authorization: `Bearer ${token}` } });
  return r.status === 200 ? (await r.json()).tag_name : r.status;
};

/** One run. At every request it is noted when the source lists a version that nobody can download: `dead`. */
async function run(g, { answers = {}, isTerminal = true, tag = TAG, ...options } = {}) {
  let out = '';
  const asked = [];
  const dead = [];
  const push = g.requests.push.bind(g.requests);
  g.requests.push = (q) => {
    for (const v of listed(g)) if (!g.state.releases.some((r) => !r.draft && r.tag_name === `v${v}`)) dead.push(`${v} at ${q.line}`);
    return push(q);
  };
  const io = {
    isTerminal,
    write: (t) => (out += t),
    ask: async () => (asked.push('tag'), answers.tag ?? tag),
    askToken: async () => (asked.push('token'), answers.token ?? token),
  };
  const error = await runWithdraw({ tag, io, account: async () => OWNER, at: addresses(g.url), wait: async () => {}, ...options }).then(() => null, (e) => e);
  delete g.requests.push;
  const all = out + (error?.message ?? '');
  assert.ok(!all.includes(token), 'the token is not shown');
  return { error, out, asked, dead, all };
}
const good = async (g, options) => {
  const r = await run(g, options);
  assert.equal(r.error, null, r.all);
  assert.match(r.out, /PASS: v\S+ is withdrawn/);
  return r;
};

describe('a withdrawal', TIMEOUT, () => {
  it('the first one: out of the source, then a draft; the release before is the latest, the ledger and the files stay', async () => {
    const g = await github();
    const assets = g.state.releases[1].assets.length;
    const r = await good(g);
    assert.deepEqual(r.asked, ['tag', 'token']);
    assert.deepEqual(drafts(g), [['v1.3.2', false], [TAG, true]]);
    assert.equal(g.state.releases[1].assets.length, assets);
    assert.deepEqual(listed(g), ['1.3.2']);
    assert.deepEqual(validateSource(JSON.parse(g.state.files[SOURCE])), []);
    assert.equal(await latest(g), 'v1.3.2');
    assert.equal(g.state.files['checksums/1.4.0/SHA256SUMS'], 'sums\n');
    assert.deepEqual(changes(g), [`POST ${R}/git/trees`, `POST ${R}/git/commits`, `PATCH ${R}/git/refs/heads/main`, `PATCH ${R}/releases/14`], 'the source first, and nothing else is touched');
    assert.deepEqual(g.state.commits.slice(1).map((c) => [c.message, Object.keys(c.files)]), [['withdraw: v1.4.0', [SOURCE]]]);
    assert.deepEqual(r.dead, []);
    assert.match(r.out, /A phone with an old copy still shows 1\.4\.0, and ITS DOWNLOAD ANSWERS 404 until/);
  });
  it('the only release: no latest, an empty list in the source, and the next release fills it again', async () => {
    const g = await github(published(['1.4.0']));
    const r = await good(g);
    assert.equal(await latest(g), 404, 'what the app reads as "no release" (updater_compat_test.dart, only-a-prerelease)');
    assert.deepEqual(listed(g), []);
    assert.match(r.out, /The latest release is none/);
    assert.match(r.out, /source\.json lists no version until the next stable release/);
    const source = JSON.parse(g.state.files[SOURCE]);
    assert.deepEqual(validateSource(source).map((e) => e.path), ['$.apps[0].versions'], 'the empty list is all that differs from a published source');
    const next = addVersion(source, { version: '1.4.1', size: 3, date: '2026-12-20T10:00:00Z', notes: 'x' });
    assert.deepEqual(validateSource(next), []);
    assert.throws(() => withdrawVersion(next, '1.4.1'), /only listed version/, 'only this command empties the list');
  });
  it('a repeat changes nothing and is a success', async () => {
    for (const versions of [undefined, ['1.4.0']]) {
      const g = await github(published(versions));
      await good(g);
      const [before, n] = [JSON.stringify([g.state.files, g.state.commits, g.state.releases]), g.requests.length];
      const again = await good(g);
      assert.match(again.out, /is withdrawn already, and nothing had to be changed/);
      assert.ok(g.requests.slice(n).every((q) => /^(?:GET|HEAD) /.test(q.line)));
      assert.equal(JSON.stringify([g.state.files, g.state.commits, g.state.releases]), before);
    }
  });
  it('the update check after it reads the release before, and no file of the withdrawn one can be downloaded', async () => {
    const g = await github();
    const url = (tag) => `${g.url}/web/gamesbrainiac/golpo-releases/releases/download/${tag}/golpo-open-${tag.slice(1)}-arm64-v8a.apk`;
    assert.equal((await fetch(url(TAG))).status, 200);
    await good(g);
    assert.equal((await fetch(url(TAG))).status, 404);
    assert.equal((await fetch(url('v1.3.2'))).status, 200);
    assert.equal(await latest(g), 'v1.3.2');
  });
  it('an older version, and a pre-release: the latest stays, and a source that does not list it is not touched', async () => {
    const g = await github(published(['1.3.2', '1.4.0', '1.5.0-rc.1']));
    const rc = await good(g, { tag: 'v1.5.0-rc.1' });
    assert.doesNotMatch(rc.out, /old copy/);
    assert.equal(g.state.commits.length, 1);
    await good(g, { tag: 'v1.3.2' });
    assert.deepEqual(listed(g), ['1.4.0']);
    assert.equal(await latest(g), TAG);
  });
  it('a draft of the same tag that was there is left alone', async () => {
    const state = published();
    state.releases.push({ ...oldRelease('1.4.0', { id: 77, draft: true }), body: 'foreign' });
    const g = await github(state);
    await good(g);
    assert.deepEqual(changes(g).filter((l) => l.includes('/releases/')), [`PATCH ${R}/releases/14`]);
    assert.equal(g.state.releases[2].body, 'foreign');
  });
});

describe('the refusals', TIMEOUT, () => {
  it('all before the token is asked for: another account, no terminal, a tag that is none or was not typed', async () => {
    const g = await github();
    for (const [options, pattern, code = 1] of [
      [{ account: async () => 'somebody-else' }, /is somebody-else\. Only gamesbrainiac may run this/],
      [{ account: async () => null }, /account of this Mac is not known/],
      [{ isTerminal: false }, /needs the owner at a terminal/, 2],
      [{ tag: '1.4.0' }, /must start with/],
      [{ tag: 'v1.4.0\u001b[2J' }, /is not v<major>/],
      ...['', 'yes', 'v1.4.1', 'V1.4.0'].map((tag) => [{ answers: { tag } }, /the tag was not typed/]),
    ]) {
      const r = await run(g, options);
      assert.match(r.error?.message ?? 'no refusal', pattern);
      assert.equal(r.error.code, code);
      assert.ok(!r.asked.includes('token'));
      assert.ok(!r.all.includes('\u001b'));
    }
    assert.deepEqual(g.requests, []);
  });
  it('with the token, before a change: its owner, the repository, a version that never was, a source that cannot be read', async () => {
    for (const [change, pattern, options] of [
      [(s) => (s.login = 'somebody-else'), /the token belongs to somebody-else/],
      [() => {}, /GitHub answered 401/, { answers: { token: makeToken() } }],
      [(s) => (s.repo.archived = true), /is archived/],
      [() => {}, /v1\.4\.1 was never released/, { tag: 'v1.4.1' }],
      [(s) => (s.files[SOURCE] = '{'), /is not an AltStore source, so nobody can say what it lists/],
      [(s) => (s.files[SOURCE] = 'null'), /is not an AltStore source/],
    ]) {
      const g = await github();
      change(g.state);
      const r = await run(g, options);
      assert.match(r.error?.message ?? 'no refusal', pattern);
      assert.match(r.out, /Nothing was changed on GitHub/);
      assert.deepEqual(changes(g), []);
    }
  });
});

describe('a run that is interrupted or fails', TIMEOUT, () => {
  /** Fails, never lists a dead download, says `said`; then the same command finishes the job. */
  async function failsThenFinishes(set, pattern, said, { not } = {}) {
    const g = await github();
    const r = await run(g, set(g) ?? {});
    assert.match(r.error?.message ?? 'no failure', pattern, r.all);
    assert.match(r.out, said);
    if (not) assert.doesNotMatch(r.out, not);
    assert.deepEqual(r.dead, []);
    await finishes(g);
    return { g, r };
  }
  /** The same command again, in a copy of the repository without the faults that are left. */
  async function finishes(g) {
    const next = await github(structuredClone({ releases: g.state.releases, files: g.state.files }));
    const again = await good(next);
    assert.deepEqual([drafts(next), listed(next), again.dead], [[['v1.3.2', false], [TAG, true]], ['1.3.2'], []]);
  }

  it('cut off at every single request, carried out or not: never a dead download in the source, no false word, and a repeat finishes', async () => {
    const whole = await github();
    await good(whole);
    const total = whole.requests.length;
    assert.ok(total > 25);
    for (const last of ['drop', 'lost']) {
      for (let k = 0; k < total; k++) {
        const g = await github();
        let n = 0;
        g.fault({ test: () => n++ === k }, last);
        let m = 0;
        g.fault({ test: () => m++ >= k }, 'drop', 1e6); // it is asked only when the first one did not match
        const r = await run(g);
        assert.deepEqual(r.dead, [], `${last} at ${k}`);
        assert.ok(r.error, `${last} at ${k}`);
        assert.doesNotMatch(r.out, /PASS/);
        if (changes(g).length === 0) assert.match(r.out, /Nothing was changed on GitHub|NOT KNOWN/);
        else assert.match(r.out, /it is NOT KNOWN what is left/);
        await finishes(g);
      }
    }
  });
  it('a change that GitHub carries out during the repeat does no harm', async () => {
    for (const match of [REF, DRAFT]) {
      for (let late = 10; late < 70; late += 3) {
        const g = await github();
        g.fault(match, { late });
        g.fault(match, 503, match === REF ? 2 : 3);
        const first = await run(g);
        const again = first.error ? await run(g) : first;
        const last = again.error ? await run(g) : again;
        assert.equal(last.error, null, last.all);
        assert.deepEqual([first.dead, again.dead, last.dead, drafts(g)[1], listed(g)], [[], [], [], [TAG, true], ['1.3.2']], `late ${late}`);
      }
    }
  });

  it('the commit is refused: the release is not touched', async () => {
    for (const [match, what] of [[at('POST', '/git/trees'), 500], [at('POST', '/git/commits'), 403], [REF, 422]]) {
      const { g } = await failsThenFinishes((x) => x.fault(match, what, 100), /GitHub answered/, /Nothing is withdrawn: GitHub shows v1\.4\.0 as PUBLIC, and altstore\/source\.json lists 1\.4\.0\.\n.*Run the same command again/);
      assert.deepEqual(drafts(g), [['v1.3.2', false], [TAG, false]]);
      assert.ok(!changes(g).some((l) => l.includes('/releases/')));
    }
  });
  it('somebody else committed at the same moment: it is made again from the new state', async () => {
    const g = await github();
    g.fault(REF, (s) => { s.files['README.md'] = 'other'; s.commitByOther(); });
    const r = await good(g);
    assert.deepEqual([listed(g), g.state.files['README.md'], r.dead], [['1.3.2'], 'other', []]);
  });
  it('the commit gets no answer: made, made late, or not to be found out', async () => {
    for (const what of ['lost', 'drop', { late: 2 }, { late: 6 }]) {
      const g = await github();
      g.fault(REF, what);
      const r = await good(g);
      assert.deepEqual([listed(g), r.dead], [['1.3.2'], []]);
    }
    const unknown = /GitHub did not answer whether the commit "withdraw: v1\.4\.0" \([0-9a-f]{12}\) was made, and it may still be made/;
    const { g } = await failsThenFinishes((x) => (x.fault(REF, { late: 1000 }), x.fault(REF, 503, 100)), /GitHub answered 50[23]/, unknown);
    assert.ok(!changes(g).some((l) => l.includes('/releases/')), 'the release stays public');
    // and nothing can be read either: then nothing is said to be so
    const { r } = await failsThenFinishes((x) => (x.fault(REF, 'drop', 100), x.fault(HEAD, () => {}, 2), x.fault(HEAD, 503, 1000)), /ECONNRESET/, /LOOK AT .* it is NOT KNOWN what is left/, { not: /as PUBLIC|source\.json does not list 1\.4\.0\. |as a draft/ });
    assert.match(r.out, unknown);
  });
  it('the owner presses ctrl-C between the two steps', async () => {
    const stop = createStop();
    const { g } = await failsThenFinishes((x) => { x.fault(REF, () => stop.request('SIGINT')); return { stop }; }, /stopped \(SIGINT\)/, /source\.json does not list 1\.4\.0\. GitHub shows the release v1\.4\.0 as PUBLIC: it can be downloaded/);
    assert.deepEqual([listed(g), drafts(g)[1]], [['1.3.2'], [TAG, false]]);
  });
  it('the owner presses ctrl-C before the first change', async () => {
    const stop = createStop();
    const g = await github();
    g.fault(at('GET', '/releases'), () => stop.request('SIGINT'));
    const r = await run(g, { stop });
    assert.ok(r.error);
    assert.match(r.out, /Nothing was changed on GitHub/);
    assert.deepEqual(changes(g), []);
  });
  it('the release does not become a draft: refused, no answer, carried out late', async () => {
    await failsThenFinishes((g) => g.fault(DRAFT, 422, 100), /GitHub answered 422 to PATCH/, /as PUBLIC: it can be downloaded.*\n.*Run the same command again.*press "Save draft"/);
    await failsThenFinishes((g) => g.fault(DRAFT, 502, 100), /GitHub answered 502/, /did not answer a request to make v1\.4\.0 a draft, and may still carry it out/);
    for (const what of ['lost', 'drop', { late: 1 }, { late: 2 }]) {
      const g = await github();
      g.fault(DRAFT, what);
      const r = await good(g);
      assert.deepEqual([drafts(g)[1], r.dead], [[TAG, true], []]);
    }
    await failsThenFinishes((g) => (g.fault(DRAFT, 'drop', 100), g.fault(RELEASE, 503, 100), g.fault(at('GET', '/releases'), () => {}), g.fault(at('GET', '/releases'), 503, 100)), /ECONNRESET/, /NOT KNOWN what is left/, { not: /as PUBLIC|as a draft/ });
  });
  it('AltStore lists a version that nobody can download already: it says so and takes the entry out', async () => {
    for (const change of [(s) => (s.releases[1].draft = true), (s) => s.releases.pop()]) {
      const state = published();
      change(state);
      const g = await github(state);
      const r = await good(g);
      assert.match(r.out, /AltStore LISTS 1\.4\.0, AND ITS DOWNLOAD ANSWERS 404 at this moment/);
      assert.deepEqual(listed(g), ['1.3.2']);
      const h = await github(structuredClone({ ...state, files: published().files }));
      h.fault(at('POST', '/git/trees'), 500, 100);
      assert.match((await run(h)).out, /LOOK AT altstore\/source\.json NOW: AltStore LISTS 1\.4\.0, AND ITS DOWNLOAD ANSWERS 404, because the release is (?:a draft|gone)/);
    }
  });
  it('release-publish stopped before its last commit: no ledger entry, and it says what that means', async () => {
    const state = published();
    delete state.files['checksums/1.4.0/SHA256SUMS'];
    state.files[SOURCE] = withRelease().files[SOURCE];
    const g = await github(state);
    for (const word of ['', ' already']) assert.match((await good(g)).out, new RegExp(`is withdrawn${word}.*\\n(?:.*\\n)+.*checksums/1\\.4\\.0 is not there, so .make release-publish. did not finish`));
    assert.deepEqual(drafts(g)[1], [TAG, true]);
  });
});

describe('what cannot be put right by the command', TIMEOUT, () => {
  it('an immutable release: said plainly, never called withdrawn, also when only the refusal shows it', async () => {
    for (const early of [true, false]) {
      const g = await github();
      if (early) g.state.releases[1].immutable = true;
      else g.fault(DRAFT, (s) => (s.releases[1].immutable = true));
      const r = await run(g);
      assert.match(r.error?.message ?? 'no failure', /GitHub shows v1\.4\.0 as IMMUTABLE, so it cannot be made a draft, and it stays PUBLIC until you delete it/);
      assert.match(r.out, /source\.json does not list 1\.4\.0\. GitHub shows the release v1\.4\.0 as PUBLIC/);
      assert.doesNotMatch(r.all, /PASS|Save draft/);
      assert.equal(changes(g).filter((l) => l.includes('/releases/')).length, early ? 0 : 1);
      assert.deepEqual(r.dead, []);
      // the owner deletes it by hand, and the command checks the rest
      g.state.releases.pop();
      assert.match((await good(g)).out, /There is no release of it/);
    }
  });
  it('GitHub calls another release the latest: a failure that names what to click, and no other release is changed', async () => {
    const g = await github(published(['1.3.1', '1.3.2', '1.4.0']));
    g.fault(DRAFT, (s) => (s.latestIs = 'v1.3.1'));
    const r = await run(g);
    assert.match(r.error?.message ?? 'no failure', /the latest release is v1\.3\.1 and must be v1\.3\.2.*tick "Set as the latest release"/);
    assert.doesNotMatch(r.out, /PASS/);
    assert.deepEqual(changes(g).filter((l) => l.includes('/releases/')), [`PATCH ${R}/releases/15`]);
    g.state.latestIs = undefined;
    await good(g);
  });
  it('a file that can still be downloaded, and an entry that comes back, are no success', async () => {
    const g = await github();
    g.fault(/^HEAD \/web/, (s) => (s.releases[1].draft = false));
    assert.match((await run(g)).error?.message ?? 'no failure', /the withdrawal is not complete:\s+.*public/);
    const h = await github();
    const before = h.state.files[SOURCE];
    h.fault(DRAFT, (s) => (s.files[SOURCE] = before));
    const r = await run(h);
    assert.match(r.error?.message ?? 'no failure', /not complete:\s+AltStore LISTS 1\.4\.0, AND ITS DOWNLOAD ANSWERS 404/);
    assert.match(r.out, /LOOK AT altstore\/source\.json NOW/);
  });
});

describe('the newest stable release', () => {
  it('goes by the version, not by the date, and passes over drafts, pre-releases and other tags', () => {
    const list = [oldRelease('1.3.2', { id: 1 }), oldRelease('1.2.9', { id: 2, createdAt: '2027-01-01T00:00:00Z' }), oldRelease('1.4.0', { id: 3, draft: true }), oldRelease('1.5.0-rc.1', { id: 4 }), { ...oldRelease('9.0.0', { id: 5 }), tag_name: 'nightly' }];
    assert.equal(newestStable(list).tag_name, 'v1.3.2');
    assert.equal(newestStable(list.slice(2)), null);
  });
});

describe('the options and the whole command', TIMEOUT, () => {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-withdraw-'));
  cleanups.push(() => rmSync(dir, { recursive: true, force: true }));
  mkdirSync(join(dir, 'bin'));
  const gh = (name) => {
    writeFileSync(join(dir, 'bin/gh'), `#!/bin/sh\n[ "$*" = "config get -h github.com user" ] || exit 9\necho '${name}'\n`);
    chmodSync(join(dir, 'bin/gh'), 0o755);
  };
  const env = { ...process.env, PATH: `${join(dir, 'bin')}${delimiter}${process.env.PATH}`, GH_TOKEN: token, GITHUB_TOKEN: token };
  const script = join(REAL_ROOT, 'tools/release/release-withdraw.sh');

  it('come from the arguments or from make, and a mistake never repeats a value', () => {
    assert.deepEqual(parseOptions([], { GOLPO_TAG: TAG }), { tag: TAG, at: addresses() });
    for (const [argv, e, pattern] of [[[], {}, /TAG is missing/], [['--token', 'secret-value'], {}, /does not belong here/], [['--tag'], {}, /--tag needs a value/], [['--api', 'https://secret-value.invalid'], { GOLPO_TAG: TAG }, /fake API on this machine only/]]) {
      assert.throws(() => parseOptions(argv, e), (x) => x.code === 2 && pattern.test(x.message) && !x.message.includes('secret-value'));
    }
  });
  it('make hands the tag over without a shell or make reading it', () => {
    const root = join(dir, 'make');
    mkdirSync(join(root, 'tools/release'), { recursive: true });
    copyFileSync(join(REAL_ROOT, 'tools/versions.env'), join(root, 'tools/versions.env'));
    writeFileSync(join(root, 'tools/release/release-withdraw.sh'), '#!/bin/sh\nenv\n', { mode: 0o755 });
    const r = spawnSync('make', ['-f', join(REAL_ROOT, 'Makefile'), 'release-withdraw', 'TAG=v1$$(shell touch made)`touch made`;"x'], { cwd: root, encoding: 'utf8' });
    assert.equal(r.status, 0, r.stderr);
    assert.match(r.stdout, /^GOLPO_TAG=v1.*touch made.*;"x$/m);
    assert.ok(!existsSync(join(root, 'made')));
  });
  it('refuses a pipe, and takes no token from the environment', async () => {
    const g = await github();
    gh(OWNER);
    const r = spawnSync('bash', [script, '--tag', TAG, '--api', g.url], { cwd: dir, encoding: 'utf8', input: `${TAG}\n${token}\n`, env });
    assert.equal(r.status, 2, r.stdout + r.stderr);
    assert.match(r.stderr, /release-withdraw: this needs the owner at a terminal/);
    assert.deepEqual(g.requests, []);
  });
  it('asks on a real terminal, withdraws, and never shows the token', { skip: !existsSync('/usr/bin/expect') && 'needs /usr/bin/expect (part of macOS)' }, async () => {
    const g = await github();
    const typed = (answers) => new Promise((resolve) => {
      const program = `set answers $env(ANSWERS)\nunset env(ANSWERS)\nset timeout 40\nspawn -noecho bash ${script} --tag ${TAG} --api ${g.url}\nforeach {question a} $answers { expect $question; after 200; send -- "$a\\r" }\nexpect eof\nexit [lindex [wait] 3]\n`;
      const child = spawn('/usr/bin/expect', ['-c', program], { cwd: dir, env: { ...env, ANSWERS: answers.map((a) => `{${a}}`).join(' ') } });
      let out = '';
      for (const s of [child.stdout, child.stderr]) s.on('data', (d) => (out += d));
      child.on('close', (code) => resolve({ code, out }));
    });
    gh('somebody-else');
    const other = await typed([]);
    assert.equal(other.code, 1, other.out);
    assert.match(other.out, /the GitHub account of this Mac is somebody-else/);
    assert.deepEqual(g.requests, []);
    gh(OWNER);
    const r = await typed(['else stops: ', TAG, 'Token for', token]);
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /PASS: v1\.4\.0 is withdrawn/);
    assert.ok(!r.out.includes(token));
    assert.deepEqual([drafts(g)[1], listed(g)], [[TAG, true], ['1.3.2']]);
  });
  it('the wrapper switches off what could write the token somewhere', () => {
    const text = readFileSync(script, 'utf8');
    for (const word of ['ulimit -c 0', 'NODE_OPTIONS', 'NODE_TLS_REJECT_UNAUTHORIZED', 'GH_TOKEN']) assert.ok(text.includes(word), word);
  });
});
