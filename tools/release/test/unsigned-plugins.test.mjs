// The owner signs Golpo's plugins only before a release (add-reference-plugins task 2.13), and there are two bundles, one for
// development and one for release builds (task 2.14): what the check of both and release-prepare say about a plugin that
// changed since the signature. With a
// throwaway key in a throwaway copy of the repository (first-party-fixture.mjs).
import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync, readdirSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, afterEach, before, beforeEach, describe, it } from 'node:test';
import { DEVELOPMENT_DIR, RELEASE_DIR, TEST_KEY_LABEL, loadSdk, testKeys } from '../first-party-packages.mjs';
import { VERIFY_CHECKS } from '../prepare.mjs';
import { REAL_ROOT } from './android-open-fixture.mjs';
import { GUTENBERG, PLUGINS, createFirstPartyFixture, must, newKey, putIntoApp, runMake, runSignPlugins } from './first-party-fixture.mjs';
import { git } from './sign-apk-fixture.mjs';

const TIMEOUT = { timeout: 120_000 };
const CHANGED = 'org.golpo.openlibrary';
const OTHERS = PLUGINS.filter((id) => id !== CHANGED);
const UP_TO_DATE = /app\/assets\/plugins is up to date/;
const FILES = ['index.json', ...PLUGINS.map((id) => `${id}.golpo`)].sort();
const base = realpathSync(mkdtempSync(join(tmpdir(), 'golpo-unsigned-plugins-test-')));
after(() => rmSync(base, { recursive: true, force: true }));

let f;
let key;
let sdk;
let start; // the commit with every plugin signed
const at = (path) => join(f.root, path);
const released = (name) => at(`${RELEASE_DIR}/${name}`);
const development = (name) => at(`${DEVELOPMENT_DIR}/${name}`);
const indexOf = (of) => JSON.parse(readFileSync(of('index.json'), 'utf8')).plugins;
const signerOf = (of, id) => sdk.verifyArchiveBytes(readFileSync(of(`${id}.golpo`))).trust.keyId;
const testKeyId = () => testKeys(f.root).find((k) => k.label === TEST_KEY_LABEL).keyId;
const check = (...more) => runMake(f, 'bundle-plugins', 'PLUGINS=--check', ...more);
const edit = (path, change) => {
  const text = readFileSync(at(path), 'utf8');
  assert.notEqual(change(text), text);
  writeFileSync(at(path), change(text));
};
const changePlugin = (word) => edit(`plugins/${CHANGED}/manifest.json`, (t) => t.replace('"name": "', `"name": "${word} `));
const passes = (r, pattern) => {
  assert.equal(r.code, 0, r.out);
  assert.match(r.out, pattern);
  return r;
};
const refused = (r, pattern) => {
  assert.notEqual(r.code, 0, r.out);
  assert.match(r.out, pattern);
  assert.doesNotMatch(r.out, /\n\s+at |NOTICE/);
  return r;
};
/** The step of `make release-prepare` that looks at the plugins; null: it passed. */
const prepareSays = () => VERIFY_CHECKS.find((c) => c.id === 'plugins-signed').run({ root: f.root, io: { write: () => {} } });
const notices = (r) => r.out.split('\n').filter((l) => l.includes('NOTICE'));

before(async () => {
  sdk = await loadSdk(REAL_ROOT);
  f = createFirstPartyFixture(base);
  key = newKey(f, 'throwaway.key');
  putIntoApp(f, key);
  must(runSignPlugins(f, key));
  must(runMake(f, 'bundle-plugins', 'RELEASE=1'));
  git(f, 'add', '-A');
  git(f, 'commit', '-q', '-m', 'signed');
  start = git(f, 'rev-parse', 'HEAD');
}, TIMEOUT);

const backToStart = () => {
  git(f, 'checkout', '-q', start, '--', '.');
  git(f, 'clean', '-q', '-f', '--', 'app');
};

describe('with every plugin signed', TIMEOUT, () => {
  it('the check has nothing to say, and a release may go on', async () => {
    assert.deepEqual(notices(passes(check(), UP_TO_DATE)), []);
    passes(check('RELEASE=1'), /app\/release_plugins is up to date and signed with the app's key/);
    assert.equal(await prepareSays(), null);
  });

  it('the release bundle holds the signed plugins only, the development bundle holds them and Project Gutenberg', () => {
    assert.deepEqual(readdirSync(released('')).sort(), FILES);
    assert.deepEqual(indexOf(released).map((e) => [e.id, e.placeholder]), PLUGINS.map((id) => [id, false]));
    assert.deepEqual(readdirSync(development('')).sort(), [`${GUTENBERG}.golpo`, ...FILES].sort());
    assert.deepEqual(indexOf(development).map((e) => [e.id, e.placeholder]), [...PLUGINS.map((id) => [id, false]), [GUTENBERG, true]]);
    for (const id of PLUGINS) assert.deepEqual(readFileSync(development(`${id}.golpo`)), readFileSync(released(`${id}.golpo`)));
    assert.equal(signerOf(development, GUTENBERG), testKeyId());
  });

  it('a second bundle changes nothing', () => {
    passes(runMake(f, 'bundle-plugins'), /wrote .*app\/assets\/plugins/);
    passes(runMake(f, 'bundle-plugins', 'RELEASE=1'), /took the signed plugins/);
    assert.equal(git(f, 'status', '--porcelain'), '');
  });

  it('a development bundle that is not what the sources give is an error', () => {
    for (const break_ of [
      () => rmSync(development(`${GUTENBERG}.golpo`)),
      () => writeFileSync(development(`${CHANGED}.golpo`), readFileSync(development(`${OTHERS[0]}.golpo`))),
      () => writeFileSync(development('index.json'), readFileSync(released('index.json'))),
    ]) {
      break_();
      refused(check(), /is stale or missing; run 'make bundle-plugins'/);
      backToStart();
    }
  });
});

describe('a plugin that changed after it was signed', TIMEOUT, () => {
  beforeEach(() => changePlugin('New'));
  afterEach(backToStart);

  const releaseRefuses = async () => {
    for (const r of [check('RELEASE=1'), runMake(f, 'bundle-plugins', 'RELEASE=1')]) {
      refused(r, new RegExp(`first-party-packages: ${CHANGED}: `));
      for (const id of OTHERS) assert.ok(!r.out.includes(`packages: ${id}`), r.out);
    }
    const why = await prepareSays();
    assert.match(why, new RegExp(`^the plugins of the release bundle \\(app/release_plugins\\) are not ready for a release: ${CHANGED}: .*make sign-first-party`));
    for (const id of OTHERS) assert.ok(!why.includes(id), why);
  };

  it('goes into development builds with make bundle-plugins, marked, waits for a signature, and stops a release', async () => {
    const r = check();
    assert.notEqual(r.code, 0);
    assert.match(r.out, /org\.golpo\.openlibrary\.golpo is stale or missing; run 'make bundle-plugins'/);
    passes(runMake(f, 'bundle-plugins'), /wrote/);
    assert.equal(signerOf(development, CHANGED), testKeyId());
    for (const id of OTHERS) assert.equal(signerOf(development, id), key.keyId);
    const entry = indexOf(development).find((e) => e.id === CHANGED);
    assert.deepEqual([entry.placeholder, entry.name.startsWith('New ')], [true, true]);
    assert.equal(git(f, 'status', '--porcelain', RELEASE_DIR), '', 'the release bundle stays as last signed');
    const found = notices(passes(check(), UP_TO_DATE));
    assert.equal(found.length, 1);
    assert.match(found[0], new RegExp(`NOTICE: the owner has to sign before the next release: ${CHANGED}$`));
    assert.deepEqual(notices(passes(runMake(f, 'bundle-plugins', `PLUGINS=--check ${OTHERS[0]}`), UP_TO_DATE)), []);
    await releaseRefuses();
  });

  it('may be released when the owner has signed again', async () => {
    must(runMake(f, 'bundle-plugins'));
    must(runSignPlugins(f, key));
    passes(runMake(f, 'bundle-plugins', 'RELEASE=1'), /took the signed plugins/);
    for (const of of [released, development]) assert.deepEqual(PLUGINS.map((id) => signerOf(of, id)), PLUGINS.map(() => key.keyId));
    assert.deepEqual(notices(passes(check(), UP_TO_DATE)), []);
    assert.equal(await prepareSays(), null);
  });
});

describe('a mistake in the release bundle beside a changed plugin', TIMEOUT, () => {
  beforeEach(() => {
    changePlugin('New');
    must(runMake(f, 'bundle-plugins'));
  });
  afterEach(backToStart);

  const file = () => released(`${CHANGED}.golpo`);
  const signWith = (seed) => {
    const dir = mkdtempSync(join(f.tmp, 'fresh-'));
    const r = spawnSync(at('tools/bundle-plugins.sh'), ['--for-signing', CHANGED], { env: { ...f.env, GOLPO_BUNDLE_OUT_DIR: dir }, encoding: 'utf8' });
    assert.equal(r.status, 0, r.stderr);
    const target = join(dir, `${CHANGED}.golpo`);
    sdk.signArchive({ target, key: sdk.signingKeyFromBytes(Buffer.from(seed)) });
    writeFileSync(file(), readFileSync(target));
    rmSync(dir, { recursive: true });
  };
  const editIndex = (change) => {
    const json = JSON.parse(readFileSync(released('index.json'), 'utf8'));
    change(json.plugins, json.plugins.find((e) => e.id === CHANGED));
    writeFileSync(released('index.json'), `${JSON.stringify(json, null, 2)}\n`);
  };

  it('a damaged package', () => {
    const bytes = readFileSync(file());
    bytes[Math.floor(bytes.length / 2)] ^= 1;
    writeFileSync(file(), bytes);
    refused(check(), /org\.golpo\.openlibrary: the package does not verify/);
  });

  it('a package signed with a key that the app does not know', () => {
    signWith('5a'.repeat(32));
    refused(check(), /org\.golpo\.openlibrary: signed with ed25519:\S+, which is not the key in the app/);
    for (const { seedHex } of testKeys(f.root)) {
      signWith(seedHex);
      refused(check(), /org\.golpo\.openlibrary: signed with ed25519:\S+, which is not the key in the app/);
    }
  });

  it('the package of another plugin', () => {
    writeFileSync(file(), readFileSync(released(`${OTHERS[0]}.golpo`)));
    refused(check(), /org\.golpo\.openlibrary: the package is that of org\.golpo\.librivox/);
  });

  it('an index that says something else than the package', () => {
    for (const change of [
      (_, e) => { e.version = '99.0.0'; },
      (_, e) => { e.name = 'Another name'; },
      (_, e) => { e.placeholder = !e.placeholder; },
      (all) => { all.splice(1, 1); },
    ]) {
      const text = readFileSync(released('index.json'));
      editIndex(change);
      refused(check(), /org\.golpo\.openlibrary: its line in the signed list \(index\.json\) is not the one of its package/);
      writeFileSync(released('index.json'), text);
    }
    editIndex((all, e) => all.push(e));
    refused(check(), /a plugin is in the signed list \(index\.json\) twice/);
  });

  it('a package that is missing or too many', () => {
    const bytes = readFileSync(file());
    rmSync(file());
    refused(check(), /org\.golpo\.openlibrary is not signed yet/);
    writeFileSync(file(), bytes);
    writeFileSync(released('org.golpo.mockstore.golpo'), bytes);
    refused(check(), /org\.golpo\.mockstore\.golpo does not belong/);
  });

  it('Project Gutenberg, as a file or as a line of the list', () => {
    const never = /org\.golpo\.gutenberg is never part of a finished version of Golpo/;
    writeFileSync(released(`${GUTENBERG}.golpo`), readFileSync(development(`${GUTENBERG}.golpo`)));
    for (const more of [[], ['RELEASE=1']]) refused(check(...more), never);
    rmSync(released(`${GUTENBERG}.golpo`));
    editIndex((all) => all.push({ ...all[0], id: GUTENBERG }));
    for (const more of [[], ['RELEASE=1']]) refused(check(...more), never);
  });
});

it('the key of development bundles is the one that development builds of the app accept', () => {
  const dart = readFileSync(join(REAL_ROOT, 'packages/golpo_plugin_host/lib/src/trust/first_party_keys.dart'), 'utf8');
  assert.equal(/const developmentKeyId =\s*'([^']+)'/.exec(dart)[1], testKeys(REAL_ROOT).find((k) => k.label === TEST_KEY_LABEL).keyId);
});
