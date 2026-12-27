// Runs every case of the shared manifest and allowlist vectors
// (tools/plugin-fixtures/vectors/manifest.json and allowlist.json) through the
// SDK's manifest rules, with the same comparison as the Dart host's
// packages/golpo_core/test/plugins/vectors_test.dart:
//
// - a manifest case passes when the SET of (code, field) pairs equals the
//   expected `errors` (order is not part of the contract), and the first error
//   reported equals the expected `code` and `field`, as the Dart test asserts;
//   an accepted manifest reports no error and, when `normalized` is given,
//   records those canonical permission lists;
// - an unknown member in a case or a content object fails the test, so a typo
//   cannot silently skip a check;
// - a counter per section proves that every case of the file was consumed.
//
// A disagreement is a spec change, never an edit of the vector or of this test
// (see the vectors README).
import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { anyHostSupported, DomainAllowlist, DomainPattern, DomainPatternError, validateAllowlist } from '../src/manifest/allowlist.js';
import { ERROR_CODES, type PackageError } from '../src/manifest/errors.js';
import { decodeStrictJson, StrictJsonError } from '../src/manifest/strict-json.js';
import { validateManifestBytes } from '../src/manifest/validate.js';
import { type ApiVersion, checkApiCompatibility, HOST_API, parseApiVersion } from '../src/manifest/versions.js';
import { getLimits } from '../src/policy/limits.js';
import { casesOf, loadVectors, type VectorCase } from '../src/testing/vectors.js';

type Json = Record<string, unknown>;

const manifestVectors = loadVectors('manifest.json');
const allowlistVectors = loadVectors('allowlist.json');
const manifestCases = casesOf(manifestVectors, 'cases');
const apiCases = casesOf(manifestVectors, 'apiCompatibility');
const patternCases = casesOf(allowlistVectors, 'patternCases');
const listCases = casesOf(allowlistVectors, 'listCases');
const matchCases = casesOf(allowlistVectors, 'matchCases');

const consumed = { manifest: 0, api: 0, pattern: 0, list: 0, match: 0 };

function requireKeys(map: Json, required: string[], optional: string[], where: string): void {
  const allowed = new Set([...required, ...optional]);
  expect(
    Object.keys(map).filter((k) => !allowed.has(k)),
    `${where} has unknown members`,
  ).toEqual([]);
  expect(
    required.filter((k) => !(k in map)),
    `${where} lacks members`,
  ).toEqual([]);
}

/** The bytes a content object describes (vectors README, "Content objects"). */
function contentBytes(c: Json): Uint8Array {
  requireKeys(c, [], ['text', 'base64', 'json', 'padTo', 'padByte'], 'content object');
  const sources = ['text', 'base64', 'json'].filter((k) => k in c);
  expect(sources, 'exactly one of text, base64, json').toHaveLength(1);
  let base: Uint8Array;
  switch (sources[0]) {
    case 'text':
      base = new TextEncoder().encode(c['text'] as string);
      break;
    case 'base64':
      base = Uint8Array.from(Buffer.from(c['base64'] as string, 'base64'));
      break;
    default:
      base = new TextEncoder().encode(JSON.stringify(c['json']));
  }
  const padTo = c['padTo'] as number | undefined;
  if (padTo === undefined) return base;
  expect(padTo, 'padTo too small').toBeGreaterThanOrEqual(base.length);
  const out = new Uint8Array(padTo).fill((c['padByte'] as number | undefined) ?? 0x20);
  out.set(base);
  return out;
}

const pairs = (errors: readonly { code: string; field?: string | undefined }[]): string[] =>
  [...new Set(errors.map((e) => `${e.code} @ ${e.field ?? '(none)'}`))].sort();

const describeErrors = (errors: readonly PackageError[]): string =>
  errors.map((e) => `${e.code}${e.field === undefined ? '' : ` ${e.field}`}: ${e.detail}`).join('; ');

describe('vector headers match the SDK', () => {
  it('manifest.json assumes the host API version and limits', () => {
    const m = getLimits().manifest;
    expect(manifestVectors.format).toBe(1);
    expect(manifestVectors.header['hostApiVersion']).toBe(`${HOST_API.major}.${HOST_API.minor}`);
    expect(manifestVectors.limits).toEqual({
      manifestMaxBytes: m.maxManifestBytes,
      manifestMaxDepth: m.maxManifestDepth,
      idMinLength: m.idMinLength,
      idMaxLength: m.idMaxLength,
      nameMaxLength: m.nameMaxLength,
      descriptionMaxLength: m.descriptionMaxLength,
      authorNameMaxLength: m.authorNameMaxLength,
      settingLabelMaxLength: m.settingLabelMaxLength,
      settingKeyMaxLength: m.settingKeyMaxLength,
      maxSettings: m.maxSettings,
      maxOptions: m.maxOptions,
      optionValueMaxLength: m.optionValueMaxLength,
      stringDefaultMaxLength: m.stringDefaultMaxLength,
      maxNetworkPatterns: m.maxNetworkPatterns,
      maxSignInDomains: m.maxSignInDomains,
      maxSafeInteger: m.maxSafeInteger,
    });
  });

  it('allowlist.json assumes the network pattern limit', () => {
    expect(allowlistVectors.format).toBe(1);
    expect(allowlistVectors.limits).toEqual({ maxPatterns: getLimits().manifest.maxNetworkPatterns });
  });
});

describe('manifest vectors', () => {
  it('every case is well formed', () => {
    for (const c of manifestCases) {
      requireKeys(c, ['name', 'description', 'inputEncoding', 'input', 'expected'], [], `case ${c.name}`);
      expect(['json', 'bytes']).toContain(c['inputEncoding']);
      const expected = c['expected'] as Json;
      if (expected['ok'] === true) {
        requireKeys(expected, ['ok'], ['normalized'], c.name);
      } else {
        requireKeys(expected, ['ok', 'code', 'errors'], ['field'], c.name);
        const errors = expected['errors'] as Json[];
        expect(errors.length).toBeGreaterThan(0);
        expect(errors[0]?.['code']).toBe(expected['code']);
        expect(errors[0]?.['field']).toBe(expected['field']);
        for (const e of errors) expect(e['code'] as string in ERROR_CODES).toBe(true);
      }
    }
  });

  for (const c of manifestCases) {
    it(`${c.name}: ${c.description}`, () => {
      consumed.manifest++;
      const bytes =
        c['inputEncoding'] === 'json'
          ? new TextEncoder().encode(JSON.stringify(c['input']))
          : contentBytes(c['input'] as Json);
      const result = validateManifestBytes(bytes);
      const expected = c['expected'] as Json;
      if (expected['ok'] === true) {
        expect(result.errors, describeErrors(result.errors)).toEqual([]);
        expect(result.ok).toBe(true);
        const normalized = expected['normalized'] as Json | undefined;
        if (normalized !== undefined && result.ok) {
          if ('network' in normalized) {
            expect(DomainAllowlist.parse(result.manifest.permissions.network, anyHostSupported(result.manifest.apiVersion)).patterns).toEqual(normalized['network']);
          }
          if ('signIn' in normalized) expect(result.manifest.permissions.signInDomains).toEqual(normalized['signIn']);
        }
      } else {
        const wanted = (expected['errors'] as Json[]).map((e) => ({
          code: e['code'] as string,
          field: e['field'] as string | undefined,
        }));
        expect(result.ok).toBe(false);
        expect(pairs(result.errors), describeErrors(result.errors)).toEqual(pairs(wanted));
        expect(result.errors[0]?.code).toBe(expected['code']);
        expect(result.errors[0]?.field).toBe(expected['field']);
      }
    });
  }

  it('every manifest.* error code appears in a manifest vector', () => {
    const seen = new Set<string>();
    for (const c of manifestCases) {
      const expected = c['expected'] as Json;
      if (expected['ok'] === false) for (const e of expected['errors'] as Json[]) seen.add(e['code'] as string);
    }
    const missing = Object.keys(ERROR_CODES).filter((code) => code.startsWith('manifest.') && !seen.has(code));
    expect(missing, `no manifest vector raises ${missing.join(', ')}`).toEqual([]);
  });
});

describe('API compatibility vectors', () => {
  for (const c of apiCases) {
    it(`${c.name}: ${c.description}`, () => {
      consumed.api++;
      requireKeys(c, ['name', 'description', 'host', 'declared', 'expected'], [], c.name);
      const host = parseApiVersion(c['host'] as string);
      const declared = parseApiVersion(c['declared'] as string);
      expect(host).toBeDefined();
      expect(declared).toBeDefined();
      if (host === undefined || declared === undefined) return;
      const result = checkApiCompatibility(declared, host);
      const expected = c['expected'] as Json;
      if (expected['ok'] === true) {
        expect(result.ok).toBe(true);
      } else {
        expect(result.ok).toBe(false);
        if (!result.ok) expect(result.error.code).toBe(expected['code']);
      }
    });
  }

  it('both package.api-* codes are covered', () => {
    const codes = new Set(
      apiCases.filter((c) => (c['expected'] as Json)['ok'] === false).map((c) => (c['expected'] as Json)['code']),
    );
    expect(codes).toEqual(new Set(['package.api-too-new', 'package.api-unsupported']));
  });
});

describe('allowlist pattern vectors', () => {
  for (const c of patternCases) {
    it(`${c.name}: ${c.description}`, () => {
      consumed.pattern++;
      requireKeys(c, ['name', 'description', 'pattern', 'expected'], [], c.name);
      const pattern = c['pattern'] as string;
      const expected = c['expected'] as Json;
      const errors = validateAllowlist([pattern]);
      if (expected['ok'] === true) {
        requireKeys(expected, ['ok', 'canonical', 'wildcard'], [], c.name);
        const parsed = DomainPattern.parse(pattern);
        expect(parsed.toString()).toBe(expected['canonical']);
        expect(parsed.isWildcard).toBe(expected['wildcard']);
        expect(errors).toEqual([]);
        // The canonical form is a fixed point.
        expect(DomainPattern.parse(parsed.toString()).toString()).toBe(expected['canonical']);
      } else {
        requireKeys(expected, ['ok', 'code', 'problem'], [], c.name);
        expect(expected['code']).toBe('manifest.invalid-permission');
        let thrown: unknown;
        try {
          DomainPattern.parse(pattern);
        } catch (e) {
          thrown = e;
        }
        expect(thrown).toBeInstanceOf(DomainPatternError);
        expect((thrown as DomainPatternError).problem).toBe(expected['problem']);
        expect(pairs(errors)).toEqual(['manifest.invalid-permission @ permissions.network[0]']);
      }
    });
  }
});

/** The API version a list or match case is judged for (1.0 when it names none). */
const apiOf = (c: VectorCase): ApiVersion => parseApiVersion((c['apiVersion'] as string | undefined) ?? '1.0') as ApiVersion;

describe('allowlist list vectors', () => {
  for (const c of listCases) {
    it(`${c.name}: ${c.description}`, () => {
      consumed.list++;
      requireKeys(c, ['name', 'description', 'patterns', 'expected'], ['apiVersion'], c.name);
      const patterns = c['patterns'] as string[];
      const expected = c['expected'] as Json;
      const api = apiOf(c);
      const errors = validateAllowlist(patterns, undefined, undefined, api);
      if (expected['ok'] === true) {
        expect(errors, describeErrors(errors)).toEqual([]);
        expect(DomainAllowlist.parse(patterns, anyHostSupported(api)).patterns).toEqual(expected['canonical']);
      } else {
        const wanted = expected['errors'] as Json[];
        expect(pairs(errors)).toEqual(pairs(wanted.map((e) => ({ code: e['code'] as string, field: e['field'] as string }))));
        wanted.forEach((e, i) => expect(errors[i]?.problem, `problem of error ${i}`).toBe(e['problem']));
      }
    });
  }
});

describe('allowlist match vectors', () => {
  for (const c of matchCases) {
    const kind = 'host' in c ? 'host' : 'url';
    it(`${c.name}: ${c.description}`, () => {
      consumed.match++;
      requireKeys(c, ['name', 'description', 'patterns', kind, 'expected'], ['apiVersion'], c.name);
      const list = DomainAllowlist.parse(c['patterns'] as string[], anyHostSupported(apiOf(c)));
      const expected = (c['expected'] as Json)['allowed'];
      const actual = kind === 'host' ? list.allowsHost(c[kind] as string) : list.allowsUrl(c[kind] as string);
      expect(actual).toBe(expected);
    });
  }
});

describe('no vector case is silently dropped', () => {
  const sections: [keyof typeof consumed, readonly VectorCase[]][] = [
    ['manifest', manifestCases],
    ['api', apiCases],
    ['pattern', patternCases],
    ['list', listCases],
    ['match', matchCases],
  ];
  it('runs every case of every section it reads', () => {
    for (const [name, cases] of sections) {
      expect(cases.length, `${name} section is empty`).toBeGreaterThan(0);
      expect(consumed[name], `${name} cases run`).toBe(cases.length);
    }
  });

  it('reads every section of the two files', () => {
    expect(Object.keys(manifestVectors.sections).sort()).toEqual(['apiCompatibility', 'cases']);
    expect(Object.keys(allowlistVectors.sections).sort()).toEqual(['listCases', 'matchCases', 'patternCases']);
  });
});

// Extra vectors for CI and the BDD scenario "Shared vectors stay in sync": when
// GOLPO_PLUGIN_VECTORS names a directory, every `*.json` in it holds an array of
// `{ name, input, expectedErrors }` (a manifest as a JSON value and the error
// CODES a conforming validator reports, as a set). An SDK that disagrees with
// such a vector fails here, and the failing test carries the vector's name.
const extraDir = process.env['GOLPO_PLUGIN_VECTORS'];
if (extraDir !== undefined && extraDir !== '') describe('extra vectors (GOLPO_PLUGIN_VECTORS)', () => {
  const dir = extraDir ?? '';
  const files = dir === '' ? [] : readdirSync(dir).filter((f) => f.endsWith('.json')).sort();
  const extra = files.flatMap((file) => {
    const entries = JSON.parse(readFileSync(join(dir, file), 'utf8')) as Json[];
    return entries.map((entry) => ({ file, entry }));
  });

  it('finds at least one extra vector', () => {
    expect(extra.length).toBeGreaterThan(0);
  });

  for (const { file, entry } of extra) {
    it(`vector ${entry['name'] as string} (${file})`, () => {
      requireKeys(entry, ['name', 'input', 'expectedErrors'], [], `extra vector ${entry['name'] as string}`);
      const result = validateManifestBytes(new TextEncoder().encode(JSON.stringify(entry['input'])));
      const codes = [...new Set(result.errors.map((e) => e.code))].sort();
      expect(codes, `vector ${entry['name'] as string}: ${describeErrors(result.errors)}`).toEqual(
        [...new Set(entry['expectedErrors'] as string[])].sort(),
      );
    });
  }
});

// The strict reader of this module (src/manifest/strict-json.ts) against the app's strict-read
// verdict for every manifest case, as recorded in canonical.json by the Dart host: the same
// accept or reject and, on rejection, the same code and field. (The signing code has its own
// reader in src/sign/strict-json.ts; sign.test.ts runs the same file against that one.)
describe('strict reader agrees with canonical.json for every manifest case', () => {
  const canonical = loadVectors('canonical.json');
  const verdicts = casesOf(canonical, 'manifestCases');

  it('covers every manifest.json case', () => {
    expect(verdicts.map((c) => c.name)).toEqual(manifestCases.map((c) => c.name));
  });

  const inputs = new Map(manifestCases.map((c) => [c.name, c]));
  for (const v of verdicts) {
    it(`strict read of ${v.name}`, () => {
      const c = inputs.get(v.name) as VectorCase;
      const bytes =
        c['inputEncoding'] === 'json'
          ? new TextEncoder().encode(JSON.stringify(c['input']))
          : contentBytes(c['input'] as Json);
      const expected = v['expected'] as { ok: boolean; code?: string; field?: string };
      let actual: { ok: boolean; code?: string; field?: string };
      try {
        decodeStrictJson(bytes);
        actual = { ok: true };
      } catch (e) {
        if (!(e instanceof StrictJsonError)) throw e;
        actual = { ok: false, code: e.error.code, ...(e.error.field === undefined ? {} : { field: e.error.field }) };
      }
      if (expected.ok) expect(actual.ok).toBe(true);
      else expect(actual).toEqual(expected);
    });
  }
});
