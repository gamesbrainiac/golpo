// Runs the `secretSettingCases` section of the shared manifest vectors
// (tools/plugin-fixtures/vectors/manifest.json) through the SDK's manifest
// rules: the `secret` setting type of plugin API 1.1.
//
// The Dart host does not run this section yet (task 1.3 of add-librivox-debrid
// does, then folds the cases into `cases`; see the vectors README). The
// comparison is the one of validate.test.ts: the SET of (code, field) pairs
// equals the expected errors, and the first error equals `code` and `field`.
import { describe, expect, it } from 'vitest';
import { validateManifestBytes } from '../src/manifest/validate.js';
import { getLimits } from '../src/policy/limits.js';
import { casesOf, loadVectors } from '../src/testing/vectors.js';

type Json = Record<string, unknown>;

const cases = casesOf(loadVectors('manifest.json'), 'secretSettingCases');
const pairs = (errors: readonly { code: string; field?: string | undefined }[]): string[] =>
  [...new Set(errors.map((e) => `${e.code} @ ${e.field ?? '(none)'}`))].sort();

describe('secret setting vectors', () => {
  it('has accepted and refused cases', () => {
    const verdicts = cases.map((c) => (c['expected'] as Json)['ok']);
    expect(verdicts).toContain(true);
    expect(verdicts).toContain(false);
  });

  for (const c of cases) {
    it(`${c.name}: ${c.description}`, () => {
      const result = validateManifestBytes(new TextEncoder().encode(JSON.stringify(c['input'])));
      const expected = c['expected'] as Json;
      if (expected['ok'] === true) {
        expect(result.errors).toEqual([]);
        expect(result.ok).toBe(true);
      } else {
        const wanted = (expected['errors'] as Json[]).map((e) => ({
          code: e['code'] as string,
          field: e['field'] as string | undefined,
        }));
        expect(result.ok).toBe(false);
        expect(pairs(result.errors)).toEqual(pairs(wanted));
        expect(result.errors[0]?.code).toBe(expected['code']);
        expect(result.errors[0]?.field).toBe(expected['field']);
      }
    });
  }

  it('secretSettingMaxChars is 1024 in policy/limits.json', () => {
    expect(getLimits().manifest.secretSettingMaxChars).toBe(1024);
  });
});
