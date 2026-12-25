import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { copyFileSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, it } from 'node:test';
import { PIN_PATH, SCHEMA_PATH, checkPin, hashFile } from '../schema/pin.mjs';

const script = join(dirname(fileURLToPath(import.meta.url)), '..', 'schema', 'pin.mjs');
const copy = () => {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-pin-'));
  const schema = join(dir, 'schema.json');
  const pin = join(dir, 'pin.json');
  copyFileSync(SCHEMA_PATH, schema);
  copyFileSync(PIN_PATH, pin);
  return { schema, pin };
};

describe('schema pin', () => {
  it('passes for the committed schema and marker', () => {
    const r = checkPin();
    assert.deepEqual(r.problems, []);
    assert.equal(r.ok, true);
  });
  it('the CLI exits 0 for the committed files', () => {
    const r = spawnSync(process.execPath, [script], { encoding: 'utf8' });
    assert.equal(r.status, 0, r.stderr);
    assert.match(r.stdout, /schema pin ok/);
  });
  it('fails when the schema changes without the marker', () => {
    const { schema, pin } = copy();
    writeFileSync(schema, `${readFileSync(schema, 'utf8')}\n`);
    const r = checkPin(schema, pin);
    assert.equal(r.ok, false);
    assert.match(r.problems.join('\n'), /without an owner-approved marker/);
  });
  it('fails when one character of the schema changes', () => {
    const { schema, pin } = copy();
    writeFileSync(schema, readFileSync(schema, 'utf8').replace('16.1', '16.2'));
    assert.equal(checkPin(schema, pin).ok, false);
  });
  it('passes again once the marker records the new hash', () => {
    const { schema, pin } = copy();
    writeFileSync(schema, readFileSync(schema, 'utf8').replace('16.1', '16.2'));
    const marker = JSON.parse(readFileSync(pin, 'utf8'));
    marker.schemaSha256 = hashFile(schema);
    marker.approvedBy = 'example-owner';
    writeFileSync(pin, JSON.stringify(marker));
    const r = checkPin(schema, pin);
    assert.deepEqual(r.problems, []);
    assert.equal(r.pending, false);
  });
  it('fails when the marker is missing, unreadable or has no approver', () => {
    const { schema, pin } = copy();
    assert.equal(checkPin(schema, join(dirname(pin), 'absent.json')).ok, false);
    writeFileSync(pin, '{');
    assert.equal(checkPin(schema, pin).ok, false);
    writeFileSync(pin, JSON.stringify({ schemaSha256: hashFile(schema), approvedBy: '' }));
    assert.match(checkPin(schema, pin).problems.join(), /no approvedBy/);
  });
});
