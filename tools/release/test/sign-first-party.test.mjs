// `make sign-first-party` and what belongs to it (add-reference-plugins task 2.11; `npm test -- sign-first-party`), with
// throwaway keys in a throwaway copy of the repository (first-party-fixture.mjs).
import assert from 'node:assert/strict';
import { chmodSync, copyFileSync, cpSync, existsSync, mkdtempSync, readFileSync, readdirSync, realpathSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { after, before, beforeEach, describe, it } from 'node:test';
import { APP_KEYS_FILE, NEVER_RELEASED_FILE, TEST_KEYS_FILE, neverReleased, testKeys } from '../first-party-packages.mjs';
import { writeNewKey } from '../release-key.mjs';
import { REAL_ROOT } from './android-open-fixture.mjs';
import { GUTENBERG, PLUGINS, REVOKED_FILE, SIGNED, createFirstPartyFixture, newKey, putIntoApp, runMake, runSignPlugins, runTool, secretNeedles } from './first-party-fixture.mjs';
import { git, leaksIn } from './sign-apk-fixture.mjs';

const TIMEOUT = { timeout: 120_000 };
const base = realpathSync(mkdtempSync(join(tmpdir(), 'golpo-first-party-test-')));
after(() => rmSync(base, { recursive: true, force: true }));

let f;
let key;
let other;
const said = []; // everything any command printed
const keep = (r) => {
  said.push(r.out);
  return r;
};
const at = (path) => join(f.root, path);
const signed = (id) => at(`${SIGNED}/${id}.golpo`);
const status = () => git(f, 'status', '--porcelain');
const refused = (r, pattern, code = 1) => {
  keep(r);
  assert.match(r.out, pattern);
  assert.equal(r.code, code, r.out);
  // one sentence of ours, no stack
  assert.doesNotMatch(r.out, /\n\s+at |unexpected failure/);
};
const sdkVerify = (file) => spawnSync(process.execPath, [join(REAL_ROOT, 'packages/plugin_sdk/bin/golpo-plugin.js'), 'verify', file], { encoding: 'utf8' });
/** Changes a file for one test and puts it back. */
const changed = (path, edit, run) => {
  const [text, mode] = [readFileSync(path), statSync(path).mode];
  try {
    writeFileSync(path, edit(text.toString('utf8')));
    return run();
  } finally {
    writeFileSync(path, text);
    chmodSync(path, mode);
  }
};
const dry = (keyFile) => ['sign-first-party', `KEY=${keyFile}`, 'DRY_RUN=1'];

before(() => {
  f = createFirstPartyFixture(base);
}, TIMEOUT);

describe('while the app holds the TEST ONLY key', TIMEOUT, () => {
  it('a practice run with the TEST ONLY key signs the plugins of a finished app into a temporary folder and changes nothing', () => {
    const r = keep(runMake(f, ...dry(TEST_KEYS_FILE)));
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /PRACTICE RUN, nothing in the project was changed/);
    const dir = /the files are in (.*)\n/.exec(r.out)[1];
    assert.ok(dir.startsWith(f.tmp), dir);
    assert.deepEqual(readdirSync(dir).sort(), [...PLUGINS.map((id) => `${id}.golpo`), 'index.json'].sort());
    for (const id of PLUGINS) {
      const v = sdkVerify(join(dir, `${id}.golpo`));
      assert.equal(v.status, 0, v.stdout);
      assert.ok(v.stdout.includes(testKeys(f.root)[0].keyId));
    }
    // a finished app never offers what the public key signed
    assert.ok(JSON.parse(readFileSync(join(dir, 'index.json'), 'utf8')).plugins.every((p) => p.placeholder === true));
    assert.equal(status(), '');
    assert.ok(!existsSync(at('build')));
    assert.doesNotMatch(r.out, /mockstore|gutenberg/);
    assert.ok(!r.out.includes(testKeys(f.root)[0].seedHex));
    rmSync(join(dir, '..'), { recursive: true });
  });

  it('refuses the TEST ONLY key without DRY_RUN=1', () => refused(runMake(f, 'sign-first-party', `KEY=${TEST_KEYS_FILE}`), /this is the TEST ONLY key.*DRY_RUN=1/, 2));

  it('makes a key: encrypted, for the owner alone, and never over another file', () => {
    key = newKey(f, 'golpo-first-party.key');
    other = newKey(f, 'other.key');
    said.push(key.out, other.out);
    assert.equal(statSync(key.file).mode & 0o777, 0o600);
    assert.match(readFileSync(key.file, 'utf8'), /^Golpo first-party plugin key: Golpo\n-----BEGIN ENCRYPTED PRIVATE KEY-----\n/);
    refused(runTool(f, ['new-key', '--key', key.file], ['a-long-enough-passphrase', 'a-long-enough-passphrase']), /exists already/);
    refused(runTool(f, ['new-key', '--key', at('new.key')], ['a-long-enough-passphrase', 'a-long-enough-passphrase']), /git working tree|open to others/);
    refused(runTool(f, ['new-key', '--key', join(f.keys, 'short.key')], ['short', 'short']), /shorter than 16 characters/);
    assert.deepEqual(readdirSync(f.keys).sort(), ['golpo-first-party.key', 'other.key']);
  });

  it('refuses a real key as long as the app holds the TEST ONLY one, before it builds or asks anything', () => {
    const calls = f.calls().length;
    refused(runSignPlugins(f, key), /the app still holds the TEST ONLY key/);
    refused(runTool(f, ['revocations', '--key', key.file], [key.passphrase]), /the app still holds the TEST ONLY key/);
    assert.equal(f.calls().length, calls);
    assert.equal(status(), '');
  });

  it('the public half goes into the app, and the revocation list is signed with the key', () => {
    const list = JSON.parse(readFileSync(at(REVOKED_FILE), 'utf8')).list;
    putIntoApp(f, key);
    assert.deepEqual(JSON.parse(readFileSync(at(APP_KEYS_FILE), 'utf8')), { format: 'golpo-first-party-keys', version: 1, keys: [key.keyId] });
    const revoked = JSON.parse(readFileSync(at(REVOKED_FILE), 'utf8'));
    assert.deepEqual([revoked.list, revoked.keyId], [list, key.keyId]);
    git(f, 'commit', '-q', '-am', 'the public half');
  });
});

describe('with the public half of the key in the app', TIMEOUT, () => {
  beforeEach(() => assert.equal(status(), '', 'the test before this one left a change'));

  const nothingMade = (r, pattern, code) => {
    refused(r, pattern, code);
    assert.ok(!existsSync(at(SIGNED)));
    assert.deepEqual(readdirSync(f.tmp), []);
  };

  it('refuses a missing KEY, a file that is not there and a file that is no key', () => {
    nothingMade(runMake(f, 'sign-first-party'), /no key file was named/, 2);
    nothingMade(runMake(f, 'sign-first-party', `KEY=${join(f.keys, 'nothing.key')}`), /is not a file/, 2);
    const text = join(f.keys, 'text.key');
    writeFileSync(text, 'just text\n', { mode: 0o600 });
    nothingMade(runMake(f, 'sign-first-party', `KEY=${text}`), /does not hold exactly one PEM key/, 2);
    rmSync(text);
  });

  it('refuses a key file that others can read, and one that is not encrypted', () => {
    chmodSync(key.file, 0o644);
    nothingMade(runMake(f, 'sign-first-party', `KEY=${key.file}`), /can be read by others \(mode 644\): chmod 600 it/, 2);
    chmodSync(key.file, 0o600);
    const open = join(f.keys, 'open.key');
    writeFileSync(open, `-----BEGIN ${'PRIVATE KEY'}-----\nAAAA\n-----END ${'PRIVATE KEY'}-----\n`, { mode: 0o600 });
    nothingMade(runMake(f, 'sign-first-party', `KEY=${open}`), /NOT ENCRYPTED/, 2);
    rmSync(open);
  });

  it('refuses a key file inside the repository, a practice run included', () => {
    const inside = at('build.key');
    copyFileSync(key.file, inside);
    chmodSync(inside, 0o600);
    for (const args of [[], ['DRY_RUN=1']]) nothingMade(runMake(f, 'sign-first-party', `KEY=${inside}`, ...args), /lies inside a git working tree/, 2);
    rmSync(inside);
  });

  it('refuses a key that is not the one in the app, a wrong passphrase, and the TEST ONLY key in every form', () => {
    nothingMade(runSignPlugins(f, other), new RegExp(`this is not the key in the app: its public half is ${other.keyId}, the app holds ${key.keyId}`));
    nothingMade(runSignPlugins(f, key, { passphrase: 'wrong-wrong-wrong-wrong' }), /the passphrase is wrong/);
    nothingMade(runMake(f, 'sign-first-party', `KEY=${TEST_KEYS_FILE}`), /this is the TEST ONLY key/, 2);
    nothingMade(runMake(f, ...dry(TEST_KEYS_FILE)), /this is not the key in the app/, 2);
    const marked = join(f.keys, 'marked.key');
    writeNewKey({ file: marked, name: 'TEST ONLY', passphrase: 'a-long-enough-passphrase', created: () => {} });
    nothingMade(runMake(f, 'sign-first-party', `KEY=${marked}`), /marked TEST ONLY/, 2);
    rmSync(marked);
  });

  it('refuses a DRY_RUN other than 1 and a passphrase as an argument', () => {
    nothingMade(runMake(f, 'sign-first-party', `KEY=${key.file}`, 'DRY_RUN=yes'), /DRY_RUN must be 1 or left out/, 2);
    nothingMade(runTool(f, ['app-key', '--key', key.file, '--passphrase=hello'], []), /a passphrase is never an argument/, 2);
  });

  it('text in KEY and DRY_RUN never reaches a shell or make', () => {
    const trap = join(base, 'trap');
    for (const text of [`$(shell touch ${trap})`, `\`touch ${trap}\``, `"; touch ${trap}; "`, `$$(touch ${trap})`]) {
      nothingMade(runMake(f, 'sign-first-party', `KEY=${text}`), /is not a file/, 2);
      nothingMade(runMake(f, 'sign-first-party', `KEY=${key.file}`, `DRY_RUN=${text}`), /DRY_RUN must be 1/, 2);
      assert.ok(!existsSync(trap), text);
    }
  });

  it('a release bundle without signed plugins is refused, and so is a bundle signed with the TEST ONLY key', () => {
    refused(runMake(f, 'bundle-plugins', 'RELEASE=1'), /there are no signed plugins in .*make sign-first-party/, 2);
    const check = keep(runMake(f, 'bundle-plugins', 'RELEASE=1', 'PLUGINS=--check'));
    assert.match(check.out, /org\.golpo\.librivox: signed with ed25519:\S+, which is not the key in the app/);
  });

  it('a practice run with the real key changes nothing in the project', () => {
    const r = keep(runSignPlugins(f, key, { dryRun: true }));
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /PRACTICE RUN/);
    assert.ok(!existsSync(at(SIGNED)));
    rmSync(join(/the files are in (.*)\n/.exec(r.out)[1], '..'), { recursive: true });
  });

  it('refuses to sign when the list of plugins that are never released cannot be read', () => {
    for (const text of ['', 'const neverReleasedPluginIds = <String>{};\n', 'const neverReleasedPluginIds = <String>{other};\n']) {
      changed(at(NEVER_RELEASED_FILE), () => text, () => nothingMade(runSignPlugins(f, key), /does not hold the list of plugins that are never released/));
    }
  });

  it('signs with the key in the app, and the SDK accepts every package', () => {
    const r = keep(runSignPlugins(f, key));
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, new RegExp(`PASS: signed with ${key.keyId}, the key in the app`));
    assert.doesNotMatch(r.out, /mockstore|gutenberg/);
    assert.deepEqual(readdirSync(at(SIGNED)).sort(), ['index.json', ...PLUGINS.map((id) => `${id}.golpo`)]);
    assert.deepEqual(readdirSync(at('build')), ['first-party'], 'nothing half-made stays beside it');
    for (const id of PLUGINS) {
      const v = sdkVerify(signed(id));
      assert.equal(v.status, 0, v.stdout);
      assert.ok(v.stdout.includes(`signed by key id: ${key.keyId}`));
      assert.equal(statSync(signed(id)).mode & 0o777, 0o644);
    }
    // a finished app offers all of them
    assert.deepEqual(JSON.parse(readFileSync(at(`${SIGNED}/index.json`), 'utf8')).plugins.map((p) => [p.id, p.placeholder]), PLUGINS.map((id) => [id, false]));
    assert.deepEqual(readdirSync(f.tmp), []);
  });

  it('the release bundle refuses signed plugins that were changed, or whose sources changed', () => {
    const release = () => runMake(f, 'bundle-plugins', 'RELEASE=1');
    changed(at('plugins/org.golpo.openlibrary/manifest.json'), (t) => t.replace('"name": "', '"name": "New '), () => refused(release(), /org\.golpo\.openlibrary: the signed package is not what the sources give now/, 2));
    changed(at(`${SIGNED}/index.json`), (t) => t.replace(/"placeholder": (true|false)/, (_, v) => `"placeholder": ${v !== 'true'}`), () => refused(release(), /org\.golpo\.librivox: its line in the signed list/, 2));
    const package_ = readFileSync(signed(PLUGINS[0]));
    const broken = Buffer.from(package_);
    broken[Math.floor(broken.length / 2)] ^= 1;
    writeFileSync(signed(PLUGINS[0]), broken);
    refused(release(), /org\.golpo\.librivox: the package does not verify/, 2);
    writeFileSync(signed(PLUGINS[0]), package_);
    writeFileSync(signed('org.golpo.mockstore'), package_);
    refused(release(), /org\.golpo\.mockstore\.golpo does not belong/, 2);
    rmSync(signed('org.golpo.mockstore'));
    writeFileSync(signed(GUTENBERG), package_);
    refused(release(), /org\.golpo\.gutenberg is never part of a finished version of Golpo/, 2);
    rmSync(signed(GUTENBERG));
    refused(runMake(f, 'bundle-plugins', 'RELEASE=1', 'PLUGINS=org.golpo.librivox'), /takes every plugin/, 2);
  });

  // The fixture has a real contact for Project Gutenberg, and a sign-off of today that names it.
  it('a signed contact does not bring Project Gutenberg into a finished app', () => {
    assert.deepEqual(neverReleased(f.root), [GUTENBERG]);
    const bundle = at('app/assets/plugins');
    const committed = readdirSync(bundle).sort();
    const r = keep(runMake(f, 'bundle-plugins', 'RELEASE=1'));
    assert.equal(r.code, 0, r.out);
    // the development bundle that was there held it
    if (committed.includes(`${GUTENBERG}.golpo`)) assert.match(git(f, 'status', '--porcelain'), / D app\/assets\/plugins\/org\.golpo\.gutenberg\.golpo/);
    assert.deepEqual(readdirSync(bundle).sort(), ['index.json', ...PLUGINS.map((id) => `${id}.golpo`)]);
    assert.doesNotMatch(readFileSync(join(bundle, 'index.json'), 'utf8'), /gutenberg/i);

    // the check of the committed bundle refuses it as a file and as an entry, for one plugin too
    const check = (more = '') => runMake(f, 'bundle-plugins', `PLUGINS=--check${more}`);
    assert.equal(keep(check()).code, 0);
    const never = /org\.golpo\.gutenberg is never part of a finished version of Golpo/;
    const planted = join(bundle, `${GUTENBERG}.golpo`);
    copyFileSync(join(bundle, `${PLUGINS[0]}.golpo`), planted);
    for (const more of ['', ` ${PLUGINS[0]}`]) refused(check(more), never, 2);
    rmSync(planted);
    changed(join(bundle, 'index.json'), (t) => t.replace('"plugins": [', `"plugins": [{ "id": "${GUTENBERG}" },`), () => refused(check(), never, 2));
    refused(check(` ${GUTENBERG}`), /a development-only plugin is refused in a release bundle/, 2);
    git(f, 'checkout', '-q', '--', 'app');
  });

  it('the release bundle takes the signed plugins, byte for byte, and the drift check then holds them against the sources', () => {
    const r = keep(runMake(f, 'bundle-plugins', 'RELEASE=1'));
    assert.equal(r.code, 0, r.out);
    for (const name of readdirSync(at(SIGNED))) assert.deepEqual(readFileSync(at(`app/assets/plugins/${name}`)), readFileSync(at(`${SIGNED}/${name}`)), name);
    git(f, 'commit', '-q', '-am', 'the signed plugins');
    const check = () => keep(runMake(f, 'bundle-plugins', 'PLUGINS=--check'));
    assert.match(check().out, /up to date and signed with the app's key/);
    const part = keep(runMake(f, 'bundle-plugins', 'PLUGINS=--check org.golpo.librivox'));
    assert.equal(part.code, 0, part.out);
    changed(at('plugins/org.golpo.librivox/manifest.json'), (t) => t.replace('"name": "', '"name": "New '), () => {
      refused(runMake(f, 'bundle-plugins', 'RELEASE=1', 'PLUGINS=--check'), /the signed package is not what the sources give now/, 2);
      assert.match(check().out, /NOTICE: the owner has to sign before the next release: org\.golpo\.librivox;/);
    });
  });

  it('a failed run leaves the signed plugins of the run before it', () => {
    const before = readFileSync(signed(PLUGINS[0]));
    refused(runSignPlugins(f, other), /this is not the key in the app/);
    assert.deepEqual(readFileSync(signed(PLUGINS[0])), before);
  });

  it('asks for the passphrase on the terminal through make, and shows nothing of it', { ...TIMEOUT, skip: !existsSync('/usr/bin/expect') && 'needs /usr/bin/expect (part of macOS)' }, () => {
    const r = spawnSync('/usr/bin/expect', ['-c', `
      set timeout 60
      spawn make sign-first-party KEY=$env(KEY_FILE)
      expect "nothing is shown while you type): " { send -- "$env(TYPED)\\r" }
      expect eof
      exit [lindex [wait] 3]`], { cwd: f.root, encoding: 'utf8', env: { ...f.env, KEY_FILE: key.file, TYPED: key.passphrase } });
    keep({ out: r.stdout + r.stderr });
    assert.equal(r.status, 0, r.stdout);
    assert.match(r.stdout, /Passphrase of the first-party plugin key/);
    assert.match(r.stdout, /PASS: signed with/);
  });
});

describe('the key', TIMEOUT, () => {
  it('nothing of it or of its passphrase is in any output, file, argument or environment', () => {
    const needles = [...secretNeedles(key), ...secretNeedles(other)];
    writeFileSync(join(base, 'said.txt'), said.join('\n'));
    assert.ok(said.join('').includes(key.keyId), 'the scan looks at real output');
    assert.ok(f.calls().length > 10, 'the calls of the bundler are written down');
    assert.deepEqual(leaksIn(base, needles), []);
    // the scan finds a leak when there is one
    cpSync(key.file, join(base, 'planted'));
    assert.equal(leaksIn(base, needles).length, 1);
    rmSync(join(base, 'planted'));
  });

  it('the bundler gets a small environment of its own when it builds for signing', () => {
    const calls = f.calls().filter((c) => c.args.includes('--for-signing'));
    assert.ok(calls.length > 0);
    for (const { args, env } of calls) {
      assert.deepEqual(args, ['--for-signing']);
      assert.deepEqual(Object.keys(env).filter((n) => !['PATH', 'HOME', 'TMPDIR', 'GOLPO_BUNDLE_OUT_DIR', 'PWD', 'SHLVL', '_', 'OLDPWD', '__CF_USER_TEXT_ENCODING'].includes(n)), []);
    }
  });

  it('the TEST ONLY keys here are the ones that a release build of the app refuses', () => {
    const dart = readFileSync(join(REAL_ROOT, 'packages/golpo_plugin_host/lib/src/trust/first_party_keys.dart'), 'utf8');
    const set = /const testOnlyKeyIds = <String>\{([^}]*)\}/.exec(dart)[1];
    assert.deepEqual([...set.matchAll(/'(ed25519:[^']+)'/g)].map((m) => m[1]).sort(), testKeys(REAL_ROOT).map((k) => k.keyId).sort());
  });
});
