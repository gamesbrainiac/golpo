// The owner signs Golpo's plugins only before a release (add-reference-plugins task 2.13): what the check of the bundled
// plugins, a development bundle, a release bundle and release-prepare say about a plugin that changed since. With a
// throwaway key in a throwaway copy of the repository (first-party-fixture.mjs).
import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, afterEach, before, beforeEach, describe, it } from 'node:test';
import { TEST_KEY_LABEL, loadSdk, testKeys } from '../first-party-packages.mjs';
import { VERIFY_CHECKS } from '../prepare.mjs';
import { REAL_ROOT } from './android-open-fixture.mjs';
import { PLUGINS, createFirstPartyFixture, must, newKey, putIntoApp, runMake, runSignPlugins } from './first-party-fixture.mjs';
import { git } from './sign-apk-fixture.mjs';

const TIMEOUT = { timeout: 120_000 };
const CHANGED = 'org.golpo.openlibrary';
const OTHERS = PLUGINS.filter((id) => id !== CHANGED);
const UP_TO_DATE = /up to date and signed with the app's key/;
const base = realpathSync(mkdtempSync(join(tmpdir(), 'golpo-unsigned-plugins-test-')));
after(() => rmSync(base, { recursive: true, force: true }));

let f;
let key;
let sdk;
let start; // the commit with every plugin signed
const at = (path) => join(f.root, path);
const bundled = (name) => at(`app/assets/plugins/${name}`);
const indexOf = () => JSON.parse(readFileSync(bundled('index.json'), 'utf8')).plugins;
const signerOf = (id) => sdk.verifyArchiveBytes(readFileSync(bundled(`${id}.golpo`))).trust.keyId;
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
  git(f, 'clean', '-q', '-f', '--', 'app/assets/plugins');
};

describe('with every plugin signed', TIMEOUT, () => {
  it('the check has nothing to say, and a release may go on', async () => {
    assert.deepEqual(notices(passes(check(), UP_TO_DATE)), []);
    passes(check('RELEASE=1'), UP_TO_DATE);
    assert.equal(await prepareSays(), null);
  });

  it('a development bundle keeps the signed packages', () => {
    assert.deepEqual(notices(passes(runMake(f, 'bundle-plugins'), /for development builds/)), []);
    assert.equal(git(f, 'status', '--porcelain'), '');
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
    assert.match(why, new RegExp(`^the plugins in the app are not ready for a release: ${CHANGED}: .*make sign-first-party`));
    for (const id of OTHERS) assert.ok(!why.includes(id), why);
  };

  it('passes the check as last signed, with one line that names it, and stops a release', async () => {
    const found = notices(passes(check(), /./));
    assert.equal(found.length, 1);
    assert.match(found[0], new RegExp(`has to sign before the next release: ${CHANGED}; development builds run ${CHANGED} as last signed until make bundle-plugins$`));
    passes(runMake(f, 'bundle-plugins', `PLUGINS=--check ${OTHERS[0]}`), UP_TO_DATE);
    await releaseRefuses();
  });

  it('goes into development builds with make bundle-plugins, marked, and still stops a release', async () => {
    const before = OTHERS.map((id) => readFileSync(bundled(`${id}.golpo`)));
    const entries = JSON.stringify(indexOf().filter((e) => e.id !== CHANGED));
    const line = /NOTICE: the owner has to sign before the next release: org\.golpo\.openlibrary$/m;
    passes(runMake(f, 'bundle-plugins'), line);
    assert.equal(signerOf(CHANGED), testKeys(f.root).find((k) => k.label === TEST_KEY_LABEL).keyId);
    assert.deepEqual(OTHERS.map((id) => readFileSync(bundled(`${id}.golpo`))), before);
    const entry = indexOf().find((e) => e.id === CHANGED);
    assert.deepEqual([entry.placeholder, entry.name.startsWith('New ')], [true, true]);
    assert.equal(JSON.stringify(indexOf().filter((e) => e.id !== CHANGED)), entries);
    assert.equal(notices(passes(check(), line)).length, 1);
    await releaseRefuses();
    // a second bundle changes nothing
    git(f, 'add', '-A');
    passes(runMake(f, 'bundle-plugins'), line);
    assert.equal(git(f, 'diff', '--name-only'), '');
  });

  it('is an error when its development package is not what the sources give', () => {
    passes(runMake(f, 'bundle-plugins'), /NOTICE/);
    changePlugin('Newer');
    refused(check(), /org\.golpo\.openlibrary: neither signed with the key in the app nor what the sources give now: run make bundle-plugins/);
  });

  it('may be released when the owner has signed again', async () => {
    passes(runMake(f, 'bundle-plugins'), /NOTICE/);
    must(runSignPlugins(f, key));
    passes(runMake(f, 'bundle-plugins', 'RELEASE=1'), /took the signed plugins/);
    assert.deepEqual(PLUGINS.map(signerOf), PLUGINS.map(() => key.keyId));
    assert.deepEqual(notices(passes(check(), UP_TO_DATE)), []);
    assert.equal(await prepareSays(), null);
  });
});

// In both states a changed plugin can be in, every real mistake is still one.
for (const [state, make] of [['as last signed', () => {}], ['in a development bundle', () => must(runMake(f, 'bundle-plugins'))]]) {
  describe(`a mistake beside a changed plugin ${state}`, TIMEOUT, () => {
    beforeEach(() => {
      changePlugin('New');
      make();
    });
    afterEach(backToStart);

    const file = () => bundled(`${CHANGED}.golpo`);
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
      const json = JSON.parse(readFileSync(bundled('index.json'), 'utf8'));
      change(json.plugins, json.plugins.find((e) => e.id === CHANGED));
      writeFileSync(bundled('index.json'), `${JSON.stringify(json, null, 2)}\n`);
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
      signWith(testKeys(f.root).find((k) => k.label !== TEST_KEY_LABEL).seedHex);
      refused(check(), /org\.golpo\.openlibrary: signed with ed25519:\S+, which is not the key in the app/);
    });

    it('the package of another plugin', () => {
      writeFileSync(file(), readFileSync(bundled(`${OTHERS[0]}.golpo`)));
      refused(check(), /org\.golpo\.openlibrary: the package is that of org\.golpo\.librivox/);
    });

    it('an index that says something else than the package', () => {
      for (const change of [
        (_, e) => { e.version = '99.0.0'; },
        (_, e) => { e.name = 'Another name'; },
        (_, e) => { e.placeholder = !e.placeholder; },
        (all) => { all.splice(1, 1); },
      ]) {
        const text = readFileSync(bundled('index.json'));
        editIndex(change);
        refused(check(), /org\.golpo\.openlibrary: its line in the signed list \(index\.json\) is not the one/);
        writeFileSync(bundled('index.json'), text);
      }
      editIndex((all, e) => all.push(e));
      refused(check(), /a plugin is in the signed list \(index\.json\) twice/);
    });

    it('a package that is missing or too many', () => {
      const bytes = readFileSync(file());
      rmSync(file());
      refused(check(), /org\.golpo\.openlibrary is not signed yet/);
      writeFileSync(file(), bytes);
      writeFileSync(bundled('org.golpo.mockstore.golpo'), bytes);
      refused(check(), /org\.golpo\.mockstore\.golpo does not belong/);
    });
  });
}

it('the key of development bundles is the one that development builds of the app accept', () => {
  const dart = readFileSync(join(REAL_ROOT, 'packages/golpo_plugin_host/lib/src/trust/first_party_keys.dart'), 'utf8');
  assert.equal(/const developmentKeyId =\s*'([^']+)'/.exec(dart)[1], testKeys(REAL_ROOT).find((k) => k.label === TEST_KEY_LABEL).keyId);
});
