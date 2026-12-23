import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { describe, expect, it } from 'vitest';
import { LIMITS_FILE } from '../src/policy/limits.js';
import { casesOf, listVectorFiles, loadVectors, parseVectors, VectorsError } from '../src/testing/vectors.js';

const files = listVectorFiles();
const limitsDoc = JSON.parse(readFileSync(LIMITS_FILE, 'utf8')) as { limits: Record<string, Record<string, number>> };

// Header names that differ from policy.dart's (the Dart test spells the same map out).
const ALIASES: Record<string, Record<string, string>> = {
  'manifest.json': { manifestMaxBytes: 'maxManifestBytes', manifestMaxDepth: 'maxManifestDepth' },
  'allowlist.json': { maxPatterns: 'maxNetworkPatterns' },
};

// Files whose header names are those of one group of limits.json (`idMaxLength` is in `manifest` and in `contracts`).
const GROUPS: Record<string, string> = { 'contracts.json': 'contracts' };

/** The first group of limits.json that has the name (manifest before contracts), or the file's own group. */
function policyValue(file: string, name: string): number | undefined {
  const key = ALIASES[file]?.[name] ?? name;
  const own = GROUPS[file];
  const groups = own === undefined ? Object.values(limitsDoc.limits) : [limitsDoc.limits[own] ?? {}];
  for (const group of groups) {
    const value = group[key];
    if (typeof value === 'number') return value;
  }
  return undefined;
}

describe('shared vectors loader', () => {
  it('finds the vector files by listing the directory', () => {
    expect(files).toEqual(expect.arrayContaining(['allowlist.json', 'manifest.json', 'package.json']));
  });

  it.each(files)('%s loads with a valid header and unique case names', (file) => {
    const vectors = loadVectors(file);
    expect(vectors.format).toBe(1);
    expect(Object.keys(vectors.sections).length).toBeGreaterThan(0);
    expect(loadVectors(file.replace(/\.json$/, '')).file).toBe(file);
  });

  it('exposes the cases of each section with the counts of the files', () => {
    const manifest = loadVectors('manifest.json');
    expect(casesOf(manifest, 'cases').length).toBe((manifest.header['cases'] as unknown[]).length);
    expect(casesOf(manifest, 'apiCompatibility').length).toBeGreaterThan(0);
    const allowlist = loadVectors('allowlist.json');
    expect(Object.keys(allowlist.sections)).toEqual(['patternCases', 'listCases', 'matchCases']);
    expect(Object.keys(loadVectors('package.json').sections)).toEqual(['cases']);
    expect(() => casesOf(manifest, 'nope')).toThrow(/no section "nope" \(has: cases, apiCompatibility, secretSettingCases\)/);
  });

  it.each(files)("%s: the limits header equals the SDK's limits.json", (file) => {
    const { limits } = loadVectors(file);
    for (const [name, value] of Object.entries(limits)) {
      expect(policyValue(file, name), `${file} limits.${name} has no counterpart in policy/limits.json`).toBe(value);
    }
  });

  describe('rejects bad input', () => {
    const good = {
      format: 1,
      note: 'n',
      limits: { a: 1 },
      cases: [{ name: 'one', description: 'd' }],
    };
    const bad = (change: Record<string, unknown>): string => JSON.stringify({ ...good, ...change });

    it('an unknown format', () => {
      expect(() => parseVectors('x.json', bad({ format: 2 }))).toThrow(/x\.json: unsupported format 2/);
      expect(() => parseVectors('x.json', bad({ format: '1' }))).toThrow(VectorsError);
      const noFormat: Record<string, unknown> = { ...good };
      delete noFormat['format'];
      expect(() => parseVectors('x.json', JSON.stringify(noFormat))).toThrow(/unsupported format undefined/);
    });

    it('malformed documents and headers', () => {
      expect(parseVectors('x.json', JSON.stringify(good)).sections['cases']).toHaveLength(1);
      expect(() => parseVectors('x.json', '{')).toThrow(/not valid JSON/);
      expect(() => parseVectors('x.json', '[]')).toThrow(/not an object/);
      expect(() => parseVectors('x.json', bad({ note: 3 }))).toThrow(/"note"/);
      expect(() => parseVectors('x.json', bad({ limits: { a: 1.5 } }))).toThrow(/limits\.a is not an integer/);
      expect(() => parseVectors('x.json', bad({ cases: [] }))).toThrow(/cases is empty/);
      expect(() => parseVectors('x.json', JSON.stringify({ format: 1, note: 'n' }))).toThrow(/has no cases/);
    });

    it('malformed cases', () => {
      expect(() => parseVectors('x.json', bad({ cases: [1] }))).toThrow(/cases\[0\] is not an object/);
      expect(() => parseVectors('x.json', bad({ cases: [{ description: 'd' }] }))).toThrow(/no "name"/);
      expect(() => parseVectors('x.json', bad({ cases: [{ name: 'a' }] }))).toThrow(/no "description"/);
      const twice = { name: 'a', description: 'd' };
      expect(() => parseVectors('x.json', bad({ cases: [twice, twice] }))).toThrow(/duplicate case name "a"/);
    });

    it('a missing file or a path instead of a name', () => {
      expect(() => loadVectors('does-not-exist.json')).toThrow(/cannot read/);
      expect(() => loadVectors('../vectors/manifest.json')).toThrow(/not a plain file name/);
    });

    it('a malformed file on disk', () => {
      const dir = mkdtempSync(join(tmpdir(), 'vectors-'));
      writeFileSync(join(dir, 'broken.json'), bad({ format: 99 }));
      const url = pathToFileURL(`${dir}/`);
      expect(() => loadVectors('broken', url)).toThrow(/broken\.json: unsupported format 99/);
      expect(listVectorFiles(url)).toEqual(['broken.json']);
    });
  });
});
