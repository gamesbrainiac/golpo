// The frozen catalogue index against its provenance (design D13, task 4.7). Offline: reads committed files only.
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import { CATALOGUE, CATALOGUE_DATE } from '../src/catalogue/index.generated';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const BUDGET = 2_000_000;
const sha256 = (data: string | Buffer) => createHash('sha256').update(data).digest('hex');
const provenance = JSON.parse(readFileSync(join(DIR, 'catalogue/provenance.json'), 'utf8'));
const manifest = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8'));
const moduleFile = readFileSync(join(DIR, 'src/catalogue/index.generated.ts'));

describe('the frozen index matches its provenance', () => {
  it('has the catalogue string hash and size on record', () => {
    expect(sha256(CATALOGUE)).toBe(provenance.index.sha256);
    expect(Buffer.byteLength(CATALOGUE)).toBe(provenance.index.bytes);
  });

  it('has the module file hash and size on record, within the budget', () => {
    expect(sha256(moduleFile)).toBe(provenance.index.moduleSha256);
    expect(moduleFile.length).toBe(provenance.index.moduleBytes);
    expect(moduleFile.length).toBeLessThanOrEqual(BUDGET);
  });

  it('is dated as the provenance says', () => {
    expect(CATALOGUE_DATE).toBe(provenance.catalogueDate);
    expect(provenance.downloadedAt.slice(0, 10)).toBe(provenance.catalogueDate);
  });

  it('records one download of the catalogue file', () => {
    expect(provenance.source.url).toBe('https://www.gutenberg.org/cache/epub/feeds/pg_catalog.csv');
    expect(provenance.source.httpStatus).toBe(200);
    expect(provenance.source.sha256).toMatch(/^[0-9a-f]{64}$/);
    const lines = CATALOGUE.split('\n');
    expect(lines[0]).toBe('golpo-gutenberg-index 1');
    expect(lines.length - 1).toBe(provenance.rows.kept);
  });
});

describe('the frozen catalogue notice', () => {
  it('names the demonstration, the frozen copy, that it is never updated, and the date', () => {
    const d: string = manifest.description;
    expect(d).toContain('Demonstration plugin');
    expect(d).toContain('frozen copy of the Project Gutenberg catalogue');
    expect(d).toContain('never updated');
    expect(d).toContain(provenance.catalogueDate);
    expect(d).not.toContain('<CATALOGUE_DATE>');
  });
});
