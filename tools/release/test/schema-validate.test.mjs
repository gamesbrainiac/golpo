import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, it } from 'node:test';
import { validateSchema, validateSource } from '../schema/validate.mjs';

const script = join(dirname(fileURLToPath(import.meta.url)), '..', 'schema', 'validate.mjs');
const BASE = 'https://github.com/gamesbrainiac/golpo-releases/releases/download';
const entry = (version, build) => ({
  version,
  buildVersion: String(build),
  date: '2026-01-01T00:00:00Z',
  size: 1234567,
  downloadURL: `${BASE}/v${version}/golpo-open-${version}.ipa`,
  minOSVersion: '16.1',
  localizedDescription: 'Example notes',
});
const valid = () => ({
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
    versions: [entry('1.4.0', 1040099), entry('1.3.0', 1030099)],
    appPermissions: { entitlements: ['Example entitlement'], privacy: { NSExampleUsageDescription: 'Example reason' } },
  }],
});
const errorsOf = (mutate) => {
  const s = valid();
  mutate(s);
  return validateSource(s);
};
const expectError = (mutate, path, text) => {
  const errors = errorsOf(mutate);
  const hit = errors.find((e) => e.path === path);
  assert.ok(hit, `no error at ${path}: ${JSON.stringify(errors)}`);
  if (text) assert.match(hit.message, text);
};
const V = '$.apps[0].versions[0]';

describe('the schema file and validator', () => {
  it('accepts a valid source', () => assert.deepEqual(validateSource(valid()), []));
  it('rejects a plain HTTP download URL', () =>
    expectError((s) => { s.apps[0].versions[0].downloadURL = `http://${BASE.slice(8)}/v1.4.0/golpo-open-1.4.0.ipa`; }, `${V}.downloadURL`, /does not match/));
  it('rejects the wrong host', () =>
    expectError((s) => { s.apps[0].versions[0].downloadURL = 'https://example.com/v1.4.0/golpo-open-1.4.0.ipa'; }, `${V}.downloadURL`));
  it('rejects a URL that does not match its version', () =>
    expectError((s) => { s.apps[0].versions[0].downloadURL = `${BASE}/v1.3.5/golpo-open-1.3.5.ipa`; }, `${V}.downloadURL`, /for version 1\.4\.0/));
  it('rejects the store bundle identifier', () =>
    expectError((s) => { s.apps[0].bundleIdentifier = 'me.nafiulis.golpo'; }, '$.apps[0].bundleIdentifier', /must equal/));
  it('rejects a malformed version', () =>
    expectError((s) => { s.apps[0].versions[0].version = '1.4'; }, `${V}.version`, /does not match/));
  it('rejects a version with a leading zero through the shared version rules', () =>
    expectError((s) => { s.apps[0].versions[0].version = '01.4.0'; }, `${V}.version`));
  it('rejects a version the shared rules refuse (minor above 99)', () => {
    const s = valid();
    s.apps[0].versions[0].version = '1.100.0';
    s.apps[0].versions[0].downloadURL = `${BASE}/v1.100.0/golpo-open-1.100.0.ipa`;
    assert.ok(validateSource(s).some((e) => e.path === `${V}.version` && /above 99/.test(e.message)));
  });
  it('rejects a release candidate entry', () =>
    expectError((s) => { s.apps[0].versions[0].version = '1.5.0-rc.1'; }, `${V}.version`));
  it('rejects versions that are not newest first', () => {
    const s = valid();
    s.apps[0].versions.reverse();
    assert.ok(validateSource(s).some((e) => e.path === '$.apps[0].versions[1].version' && /newest first/.test(e.message)));
  });
  it('rejects a duplicate version', () => {
    const s = valid();
    s.apps[0].versions[1] = entry('1.4.0', 1040099);
    assert.ok(validateSource(s).some((e) => /newest first, each once/.test(e.message)));
  });
  it('names each missing required field', () => {
    for (const [obj, field, path] of [
      [(s) => s, 'name', '$.name'],
      [(s) => s, 'apps', '$.apps'],
      [(s) => s.apps[0], 'developerName', '$.apps[0].developerName'],
      [(s) => s.apps[0], 'appPermissions', '$.apps[0].appPermissions'],
      [(s) => s.apps[0].versions[0], 'size', `${V}.size`],
      [(s) => s.apps[0].versions[0], 'downloadURL', `${V}.downloadURL`],
      [(s) => s.apps[0].versions[0], 'minOSVersion', `${V}.minOSVersion`],
      [(s) => s.apps[0].versions[0], 'localizedDescription', `${V}.localizedDescription`],
    ]) {
      expectError((s) => { delete obj(s)[field]; }, path, /required/);
    }
  });
  it('rejects a wrong type', () => {
    expectError((s) => { s.apps[0].versions[0].size = '1234567'; }, `${V}.size`, /type integer, got string/);
    expectError((s) => { s.apps = {}; }, '$.apps', /type array/);
  });
  it('rejects an extra top-level key and an extra key in an entry', () => {
    expectError((s) => { s.extra = 1; }, '$.extra', /not an allowed property/);
    expectError((s) => { s.apps[0].versions[0].extra = 1; }, `${V}.extra`, /not an allowed property/);
  });
  it('rejects a zero, negative, fractional or oversized size', () => {
    expectError((s) => { s.apps[0].versions[0].size = 0; }, `${V}.size`, /at least 1/);
    expectError((s) => { s.apps[0].versions[0].size = -5; }, `${V}.size`, /at least 1/);
    expectError((s) => { s.apps[0].versions[0].size = 1.5; }, `${V}.size`, /type integer/);
    expectError((s) => { s.apps[0].versions[0].size = 4294967297; }, `${V}.size`, /at most/);
  });
  it('rejects a minimum iOS other than 16.1', () =>
    expectError((s) => { s.apps[0].versions[0].minOSVersion = '15.0'; }, `${V}.minOSVersion`, /must equal "16\.1"/));
  it('requires exactly one app', () => {
    expectError((s) => { s.apps = []; }, '$.apps', /at least 1/);
    expectError((s) => { s.apps.push(structuredClone(s.apps[0])); }, '$.apps', /at most 1/);
  });
  it('rejects an HTTP icon and a bad tint colour and an empty permission text', () => {
    expectError((s) => { s.apps[0].iconURL = 'http://example.com/i.png'; }, '$.apps[0].iconURL');
    expectError((s) => { s.apps[0].screenshotURLs[0] = 'ftp://example.com/i.png'; }, '$.apps[0].screenshotURLs[0]');
    expectError((s) => { s.apps[0].tintColor = 'red'; }, '$.apps[0].tintColor');
    expectError((s) => { s.apps[0].appPermissions.privacy.NSExampleUsageDescription = ''; }, '$.apps[0].appPermissions.privacy.NSExampleUsageDescription', /at least 1/);
  });
  it('rejects a bad date', () =>
    expectError((s) => { s.apps[0].versions[0].date = 'yesterday'; }, `${V}.date`));
});

describe('the keyword validator', () => {
  const run = (schema, value) => validateSchema(value, schema).map((e) => `${e.path}: ${e.message}`);
  it('covers each keyword the schema uses', () => {
    assert.deepEqual(run({ type: 'string' }, 'x'), []);
    assert.equal(run({ type: 'boolean' }, 1).length, 1);
    assert.equal(run({ enum: ['a'] }, 'b').length, 1);
    assert.equal(run({ const: 1 }, 2).length, 1);
    assert.equal(run({ minLength: 2 }, 'a').length, 1);
    assert.equal(run({ pattern: '^a$' }, 'b').length, 1);
    assert.equal(run({ minimum: 2 }, 1).length, 1);
    assert.equal(run({ maximum: 2 }, 3).length, 1);
    assert.equal(run({ minItems: 2 }, [1]).length, 1);
    assert.equal(run({ maxItems: 1 }, [1, 2]).length, 1);
    assert.deepEqual(run({ items: { type: 'integer' } }, [1, 'a']), ['$[1]: must be of type integer, got string']);
    assert.deepEqual(run({ required: ['a'] }, {}), ['$.a: is required but missing']);
    assert.deepEqual(run({ properties: { a: {} }, additionalProperties: false }, { b: 1 }), ['$.b: is not an allowed property']);
    assert.deepEqual(run({ additionalProperties: { type: 'string' } }, { b: 1 }), ['$.b: must be of type string, got integer']);
    assert.deepEqual(run({ $defs: { s: { type: 'string' } }, $ref: '#/$defs/s' }, 1), ['$: must be of type string, got integer']);
  });
  it('refuses a schema keyword it does not enforce', () => {
    assert.throws(() => validateSchema(1, { oneOf: [] }), /"oneOf" is not supported/);
    assert.throws(() => validateSchema(1, { $ref: '#/$defs/missing' }), /unresolved/);
  });
});

describe('command line', () => {
  const cli = (obj) => {
    const f = join(mkdtempSync(join(tmpdir(), 'golpo-source-')), 'source.json');
    writeFileSync(f, typeof obj === 'string' ? obj : JSON.stringify(obj));
    const r = spawnSync(process.execPath, [script, f], { encoding: 'utf8' });
    return { code: r.status, out: r.stdout, err: r.stderr };
  };
  it('exits 0 for a valid source', () => assert.deepEqual(cli(valid()), { code: 0, out: 'source valid\n', err: '' }));
  it('exits 1 naming the path for an invalid source', () => {
    const s = valid();
    s.apps[0].versions[0].size = 'big';
    const r = cli(s);
    assert.equal(r.code, 1);
    assert.match(r.err, /^\$\.apps\[0\]\.versions\[0\]\.size: /);
  });
  it('exits 1 for text that is not JSON and 2 for bad usage', () => {
    assert.equal(cli('{').code, 1);
    assert.equal(spawnSync(process.execPath, [script], { encoding: 'utf8' }).status, 2);
  });
});
