import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdtempSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, it } from 'node:test';
import { addVersion, assetUrl, AltstoreError, withdrawVersion } from '../altstore.mjs';
import { validateSource } from '../schema/validate.mjs';

const script = join(dirname(fileURLToPath(import.meta.url)), '..', 'altstore.mjs');
const base = () => ({
  name: 'Example Source',
  identifier: 'example.source',
  apps: [{
    name: 'Example',
    bundleIdentifier: 'me.nafiulis.golpo.open',
    developerName: 'Example Developer',
    localizedDescription: 'Example description',
    iconURL: 'https://example.com/icon.png',
    tintColor: '#112233',
    screenshotURLs: ['https://example.com/one.png'],
    appPermissions: { entitlements: ['Example entitlement'], privacy: { NSExampleUsageDescription: 'Example reason' } },
  }],
});
const input = (version, extra = {}) => ({ version, size: 1000, date: '2026-02-03T04:05:06Z', notes: `Notes ${version}`, ...extra });
const versionsOf = (s) => s.apps[0].versions.map((v) => v.version);
const refuses = (fn, message) => assert.throws(fn, (e) => e instanceof AltstoreError && message.test(e.message), `expected ${message}`);

describe('addVersion', () => {
  it('writes a first version with every field and passes the pinned validator', () => {
    const s = addVersion(base(), input('1.4.0', { size: 4321 }));
    assert.deepEqual(s.apps[0].versions, [{
      version: '1.4.0',
      buildVersion: '1040099',
      date: '2026-02-03T04:05:06Z',
      size: 4321,
      downloadURL: assetUrl('1.4.0'),
      minOSVersion: '16.1',
      localizedDescription: 'Notes 1.4.0',
    }]);
    assert.deepEqual(validateSource(s), []);
  });
  it('adds a newer version first and keeps history', () => {
    const s = addVersion(addVersion(base(), input('1.3.0')), input('1.4.0'));
    assert.deepEqual(versionsOf(s), ['1.4.0', '1.3.0']);
    assert.equal(s.apps[0].versions[1].localizedDescription, 'Notes 1.3.0');
    assert.deepEqual(validateSource(s), []);
  });
  it('keeps newest first when an older version is added later', () => {
    let s = addVersion(base(), input('1.4.0'));
    s = addVersion(s, input('1.2.0'));
    s = addVersion(s, input('1.3.0'));
    assert.deepEqual(versionsOf(s), ['1.4.0', '1.3.0', '1.2.0']);
  });
  it('refuses a version that is already listed and changes nothing', () => {
    const s = addVersion(base(), input('1.4.0'));
    const before = JSON.stringify(s);
    refuses(() => addVersion(s, input('1.4.0', { notes: 'other' })), /1\.4\.0 is already listed/);
    assert.equal(JSON.stringify(s), before);
  });
  it('does not change its argument', () => {
    const b = base();
    addVersion(b, input('1.4.0'));
    assert.equal(b.apps[0].versions, undefined);
  });
  it('refuses a wrong, non-HTTPS or off-repository URL', () => {
    refuses(() => addVersion(base(), input('1.4.0', { url: assetUrl('1.4.0').replace('https', 'http') })), /not the release asset/);
    refuses(() => addVersion(base(), input('1.4.0', { url: 'https://example.com/golpo-open-1.4.0.ipa' })), /not the release asset/);
    refuses(() => addVersion(base(), input('1.4.0', { url: assetUrl('1.3.0') })), /not the release asset of version 1\.4\.0/);
    assert.deepEqual(versionsOf(addVersion(base(), input('1.4.0', { url: assetUrl('1.4.0') }))), ['1.4.0']);
  });
  it('refuses a bad version, a release candidate and a bad size or date', () => {
    refuses(() => addVersion(base(), input('1.4')), /not v<major>/);
    refuses(() => addVersion(base(), input('1.5.0-rc.1')), /release candidate/);
    refuses(() => addVersion(base(), input(undefined)), /version is missing/);
    refuses(() => addVersion(base(), input('1.4.0', { size: 0 })), /size/);
    refuses(() => addVersion(base(), input('1.4.0', { size: 'big' })), /size/);
    refuses(() => addVersion(base(), input('1.4.0', { date: 'yesterday' })), /date/);
    refuses(() => addVersion(base(), input('1.4.0', { date: '2026-13-40T00:00:00Z' })), /not a real date/);
    refuses(() => addVersion(base(), input('1.4.0', { date: undefined })), /date is missing/);
  });
  it('names a field the source lacks', () => {
    const b = base();
    delete b.apps[0].developerName;
    refuses(() => addVersion(b, input('1.4.0')), /\$\.apps\[0\]\.developerName: is required/);
    const c = base();
    delete c.apps[0].appPermissions;
    refuses(() => addVersion(c, input('1.4.0')), /appPermissions/);
    refuses(() => addVersion({ name: 'x' }, input('1.4.0')), /no app/);
  });
  it('replaces the permission descriptions when given', () => {
    const permissions = { entitlements: ['A'], privacy: { NSMicrophoneUsageDescription: 'Why' } };
    assert.deepEqual(addVersion(base(), input('1.4.0', { permissions })).apps[0].appPermissions, permissions);
    refuses(() => addVersion(base(), input('1.4.0', { permissions: { entitlements: [] } })), /privacy/);
  });
  it('keeps markup literal and refuses control characters in notes', () => {
    const s = addVersion(base(), input('1.4.0', { notes: 'Fixes <b>bold</b> & "quotes"\r\nLine two\ttab\n' }));
    assert.equal(s.apps[0].versions[0].localizedDescription, 'Fixes <b>bold</b> & "quotes"\nLine two\ttab');
    for (const bad of ['a\u0000b', 'a\u001bb', 'a\rb', 'a\u0085b', 'a\u2028b', 'a\u007fb']) {
      refuses(() => addVersion(base(), input('1.4.0', { notes: bad })), /control character/);
    }
    refuses(() => addVersion(base(), input('1.4.0', { notes: '  \n ' })), /empty/);
    refuses(() => addVersion(base(), input('1.4.0', { notes: undefined })), /missing/);
  });
  it('is deterministic', () => {
    const a = JSON.stringify(addVersion(base(), input('1.4.0')));
    assert.equal(JSON.stringify(addVersion(base(), input('1.4.0'))), a);
  });
});

describe('withdrawVersion', () => {
  const two = () => addVersion(addVersion(base(), input('1.3.0')), input('1.4.0'));
  it('removes the withdrawn version and keeps the rest', () => {
    assert.deepEqual(versionsOf(withdrawVersion(two(), '1.4.0')), ['1.3.0']);
    assert.deepEqual(versionsOf(withdrawVersion(two(), '1.3.0')), ['1.4.0']);
  });
  it('refuses an unlisted version, a bad version and the only version', () => {
    refuses(() => withdrawVersion(two(), '1.2.0'), /not listed/);
    refuses(() => withdrawVersion(two(), 'x'), /not v<major>/);
    refuses(() => withdrawVersion(withdrawVersion(two(), '1.4.0'), '1.3.0'), /only listed version/);
  });
});

describe('command line', () => {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-altstore-'));
  let n = 0;
  const file = (name, content) => {
    const f = join(dir, `${n++}-${name}`);
    writeFileSync(f, content);
    return f;
  };
  const baseFile = () => file('base.json', JSON.stringify(base()));
  const ipa = (bytes) => file('app.ipa', Buffer.alloc(bytes, 7));
  const cli = (...args) => {
    const r = spawnSync(process.execPath, [script, ...args], { encoding: 'utf8' });
    return { code: r.status, out: r.stdout, err: r.stderr };
  };
  const fresh = () => join(dir, `${n++}-source.json`);
  const addArgs = (out, v, bytes = 777, more = []) =>
    ['add', '--version', v, '--ipa', ipa(bytes), '--date', '2026-02-03T04:05:06Z', '--notes', `Notes ${v}`, '--out', out, ...more];

  it('reads the size from the real file bytes and writes a valid source', () => {
    const out = fresh();
    const r = cli(...addArgs(out, '1.4.0', 12345, ['--base', baseFile()]));
    assert.equal(r.code, 0, r.err);
    assert.match(r.out, /^altstore: added 1\.4\.0 in /);
    const s = JSON.parse(readFileSync(out, 'utf8'));
    assert.equal(s.apps[0].versions[0].size, 12345);
    assert.deepEqual(validateSource(s), []);
    assert.equal(spawnSync(process.execPath, [join(dirname(script), 'schema', 'validate.mjs'), out]).status, 0);
  });
  it('adds a second version to the existing source in place, newest first', () => {
    const out = fresh();
    assert.equal(cli(...addArgs(out, '1.3.0', 100, ['--base', baseFile()])).code, 0);
    assert.equal(cli('add', '--version', '1.4.0', '--ipa', ipa(200), '--date', '2026-03-03T00:00:00Z', '--notes-file', file('n.txt', 'From file\n'), '--source', out).code, 0);
    const s = JSON.parse(readFileSync(out, 'utf8'));
    assert.deepEqual(versionsOf(s), ['1.4.0', '1.3.0']);
    assert.equal(s.apps[0].versions[0].localizedDescription, 'From file');
    assert.equal(s.apps[0].versions[0].size, 200);
  });
  it('gives identical bytes when run twice with the same input', () => {
    const [a, b] = [fresh(), fresh()];
    const i = ipa(321);
    const bf = baseFile();
    for (const out of [a, b]) assert.equal(cli('add', '--version', '1.4.0', '--ipa', i, '--date', '2026-02-03T04:05:06Z', '--notes', 'N', '--base', bf, '--out', out).code, 0);
    assert.deepEqual(readFileSync(a), readFileSync(b));
  });
  it('withdraws a version', () => {
    const out = fresh();
    cli(...addArgs(out, '1.3.0', 100, ['--base', baseFile()]));
    cli(...addArgs(out, '1.4.0', 100, ['--source', out]));
    const r = cli('withdraw', '--version', '1.4.0', '--source', out);
    assert.equal(r.code, 0, r.err);
    assert.deepEqual(versionsOf(JSON.parse(readFileSync(out, 'utf8'))), ['1.3.0']);
  });
  it('fails with one message and writes nothing for a bad input', () => {
    const bf = baseFile();
    const cases = [
      [['add', '--version', '1.4.0', '--ipa', join(dir, 'missing.ipa'), '--date', '2026-02-03T04:05:06Z', '--notes', 'N', '--base', bf], /cannot read the IPA/],
      [['add', '--version', '1.4.0', '--ipa', ipa(5), '--notes', 'N', '--base', bf], /missing input --date/],
      [['add', '--ipa', ipa(5), '--date', '2026-02-03T04:05:06Z', '--notes', 'N', '--base', bf], /missing input --version/],
      [['add', '--version', '1.4.0', '--date', '2026-02-03T04:05:06Z', '--notes', 'N', '--base', bf], /missing input --ipa/],
      [['add', '--version', '1.4.0', '--ipa', ipa(5), '--date', '2026-02-03T04:05:06Z', '--base', bf], /exactly one of --notes/],
      [['add', '--version', '1.4.0', '--ipa', ipa(5), '--date', '2026-02-03T04:05:06Z', '--notes', 'a\u001bb', '--base', bf], /control character/],
      [['add', '--version', '1.4.0', '--ipa', ipa(5), '--date', '2026-02-03T04:05:06Z', '--notes', 'N', '--base', bf, '--url', 'http://github.com/x.ipa'], /not the release asset/],
      [['add', '--version', '1.4.0', '--ipa', ipa(0), '--date', '2026-02-03T04:05:06Z', '--notes', 'N', '--base', bf], /is empty/],
      [['add', '--version', '1.4.0', '--ipa', ipa(5), '--date', '2026-02-03T04:05:06Z', '--notes', 'N'], /missing input --source or --base/],
      [['add', '--version', '1.4.0', '--ipa', ipa(5), '--date', '2026-02-03T04:05:06Z', '--notes', 'N', '--base', file('bad.json', '{')], /is not JSON/],
      [['add', '--version', '1.4.0', '--ipa', ipa(5), '--date', '2026-02-03T04:05:06Z', '--notes', 'N', '--base', file('nop.json', '{"name":"x","identifier":"a.b","apps":[{}]}')], /would not validate/],
    ];
    for (const [args, message] of cases) {
      const out = fresh();
      const r = cli(...args, '--out', out);
      assert.equal(r.code, 1, `${args.join(' ')}: ${r.err}`);
      assert.match(r.err, message);
      assert.equal(r.err.trimEnd().split('\n').length, 1, `one line: ${r.err}`);
      assert.ok(r.err.startsWith('altstore: '));
      assert.equal(existsSync(out), false, 'nothing written');
    }
    assert.ok(!readdirSync(dir).some((f) => f.endsWith('.tmp')));
  });
  it('leaves the existing source untouched when the same version is added again', () => {
    const out = fresh();
    cli(...addArgs(out, '1.4.0', 100, ['--base', baseFile()]));
    const before = readFileSync(out);
    const r = cli(...addArgs(out, '1.4.0', 100, ['--source', out]));
    assert.equal(r.code, 1);
    assert.match(r.err, /already listed/);
    assert.deepEqual(readFileSync(out), before);
  });
  it('exits 2 for bad usage', () => {
    assert.equal(cli().code, 2);
    assert.equal(cli('publish').code, 2);
    assert.equal(cli('add', '--bogus', 'x').code, 2);
    assert.equal(cli('add', '--version').code, 2);
  });
});
