// The manifest JSON schema (schema/manifest.schema.json) cannot drift from the validator: every case of the shared
// manifest vectors runs through both. A case the validator accepts must pass the schema. A case the validator rejects
// must fail the schema, except the cases whose rule a schema cannot express, which are listed by name below.
import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { decodeStrictJson, JsonFloat } from '../src/manifest/strict-json.js';
import { validateManifestBytes } from '../src/manifest/validate.js';
import { getLimits } from '../src/policy/limits.js';
import { casesOf, loadVectors } from '../src/testing/vectors.js';
import { toPlain, validates, type Schema } from './support/json-schema.js';

type Json = Record<string, unknown>;

const schemaUrl = new URL('../schema/manifest.schema.json', import.meta.url);
const schema = JSON.parse(readFileSync(schemaUrl, 'utf8')) as Schema;
const cases = casesOf(loadVectors('manifest.json'), 'cases');

/** The bytes a content object describes (vectors README, "Content objects"). */
function contentBytes(c: Json): Uint8Array {
  let base: Uint8Array;
  if ('text' in c) base = new TextEncoder().encode(c['text'] as string);
  else if ('base64' in c) base = Uint8Array.from(Buffer.from(c['base64'] as string, 'base64'));
  else base = new TextEncoder().encode(JSON.stringify(c['json']));
  const padTo = c['padTo'] as number | undefined;
  if (padTo === undefined) return base;
  const out = new Uint8Array(padTo).fill((c['padByte'] as number | undefined) ?? 0x20);
  out.set(base);
  return out;
}

const bytesOf = (c: { [key: string]: unknown }): Uint8Array =>
  c['inputEncoding'] === 'json' ? new TextEncoder().encode(JSON.stringify(c['input'])) : contentBytes(c['input'] as Json);

/** The rules the validator enforces and a schema cannot express, with the vectors that exercise them. */
const VALIDATOR_ONLY: readonly { rule: string; fields: RegExp; vectors: readonly string[] }[] = [
  {
    rule: 'The grammar of a network entry: public suffixes, IP literals, schemes, ports, escapes and duplicates after normalisation.',
    fields: /^permissions\.network\[/,
    vectors: [
    'network-invalid-wildcard-public-suffix',
    'network-invalid-wildcard-bare-star',
    'network-invalid-wildcard-multi-level-suffix',
    'network-invalid-ipv4-literal',
    'network-invalid-ipv6-literal',
    'network-invalid-localhost',
    'network-invalid-scheme',
    'network-invalid-port',
    'network-invalid-path',
    'network-invalid-single-label',
    'network-invalid-public-suffix',
    'network-invalid-empty',
    'network-invalid-whitespace',
    'network-invalid-wildcard-in-the-middle',
    'network-invalid-percent-escape',
    'network-duplicate-after-normalisation',
    'network-every-bad-entry-is-reported',
    ],
  },
  {
    rule: 'The network entry `*` needs apiVersion 1.3 or later: a rule across two members.',
    fields: /^permissions\.network\[/,
    vectors: ['any-host-api-1-0', 'any-host-api-1-1', 'any-host-api-1-2'],
  },
  {
    rule: 'The rules of a sign-in entry: one exact host, matched by a network entry, no duplicates, plus the entry grammar.',
    fields: /^permissions\.(network|signIn)\[/,
    vectors: [
    'sign-in-outside-network',
    'sign-in-apex-of-network-wildcard',
    'sign-in-two-levels-below-network-wildcard',
    'sign-in-wildcard-entry',
    'any-host-as-sign-in-domain',
    'any-host-does-not-cover-a-local-sign-in-host',
    'sign-in-duplicate-after-normalisation',
    'sign-in-invalid-ipv4-literal',
    'sign-in-invalid-ipv6-literal',
    'sign-in-invalid-localhost',
    'sign-in-invalid-scheme',
    'sign-in-invalid-port',
    'sign-in-invalid-path',
    'sign-in-invalid-userinfo',
    'sign-in-invalid-empty',
    'sign-in-invalid-single-label',
    'sign-in-invalid-public-suffix',
    'sign-in-invalid-whitespace',
    'sign-in-every-bad-entry-is-reported',
    'sign-in-invalid-network-entry-matches-nothing',
    ],
  },
  {
    rule: 'A secret setting needs apiVersion 1.1 or later: a rule across two members.',
    fields: /^settings\[\d+\]\.type$/,
    vectors: ['secret-setting-api-1-0', 'secret-setting-second-entry-api-1-0'],
  },
  {
    rule: 'Uniqueness and cross-references among settings: duplicate setting keys, duplicate option values, a default that is not an option value.',
    fields: /^settings\[/,
    vectors: [
    'settings-key-duplicate',
    'settings-enum-option-value-duplicate',
    'settings-enum-default-not-an-option',
    ],
  },
];

describe('manifest schema against the shared manifest vectors', () => {
  const validatorOnly = new Map<string, (typeof VALIDATOR_ONLY)[number]>();
  for (const group of VALIDATOR_ONLY) for (const name of group.vectors) validatorOnly.set(name, group);

  it('the validator-only lists name real, distinct vectors', () => {
    const names = new Set(cases.map((c) => c.name));
    const all = VALIDATOR_ONLY.flatMap((g) => g.vectors);
    expect(all.filter((n) => !names.has(n))).toEqual([]);
    expect(new Set(all).size).toBe(all.length);
  });

  let strictReaderRejects = 0;
  for (const c of cases) {
    it(`${c.name}`, () => {
      const bytes = bytesOf(c);
      const verdict = validateManifestBytes(bytes);
      let decoded;
      try {
        decoded = decodeStrictJson(bytes);
      } catch {
        // The strict reader (size, encoding, syntax, duplicate keys, depth, number range) runs before any
        // schema applies: the schema describes a manifest that was read. The validator must reject it.
        strictReaderRejects++;
        expect(verdict.ok, 'a manifest the strict reader refuses is rejected').toBe(false);
        expect(validatorOnly.has(c.name)).toBe(false);
        return;
      }
      const fits = validates(schema, schema, toPlain(decoded, (v) => (v instanceof JsonFloat ? v.value : undefined)));
      const group = validatorOnly.get(c.name);
      if (verdict.ok) {
        expect(fits, 'the validator accepts it, so the schema must').toBe(true);
        expect(group).toBeUndefined();
      } else if (group !== undefined) {
        expect(fits, `only the validator can reject this (${group.rule}), so the schema accepts it`).toBe(true);
        for (const e of verdict.errors) expect(e.field ?? '').toMatch(group.fields);
      } else {
        expect(fits, 'the validator rejects it for a reason the schema expresses, so the schema must reject it').toBe(false);
      }
    });
  }

  it('some vectors were refused by the strict reader before the schema applied', () => {
    expect(strictReaderRejects).toBeGreaterThan(40);
  });
});

describe('manifest schema limits', () => {
  const m = getLimits().manifest;
  const at = (path: string): Schema => {
    let node: unknown = schema;
    for (const part of path.split('/')) node = (node as Record<string, unknown>)[part];
    return node as Schema;
  };
  const settingThen = (type: string): Schema => {
    const rule = (at('$defs/setting')['allOf'] as { if: { properties: { type: { const: string } } }; then: Schema }[]).find(
      (r) => r.if.properties.type.const === type,
    );
    return (rule as { then: Schema }).then;
  };
  const props = (node: Schema): Record<string, Schema> => node['properties'] as Record<string, Schema>;
  const optionsThen = props(settingThen('enum'))['options'] as Schema;
  const defaultOf = (type: string): Schema => props(settingThen(type))['default'] as Schema;

  const expected: readonly [string, unknown, unknown][] = [
    ['id.minLength', props(schema)['id']?.['minLength'], m.idMinLength],
    ['id.maxLength', props(schema)['id']?.['maxLength'], m.idMaxLength],
    ['name.maxLength', props(schema)['name']?.['maxLength'], m.nameMaxLength],
    ['description.maxLength', props(schema)['description']?.['maxLength'], m.descriptionMaxLength],
    ['author.name.maxLength', props(props(schema)['author'] as Schema)['name']?.['maxLength'], m.authorNameMaxLength],
    ['permissions.network.maxItems', props(props(schema)['permissions'] as Schema)['network']?.['maxItems'], m.maxNetworkPatterns],
    ['permissions.signIn.maxItems', props(props(schema)['permissions'] as Schema)['signIn']?.['maxItems'], m.maxSignInDomains],
    ['settings.maxItems', props(schema)['settings']?.['maxItems'], m.maxSettings],
    ['setting.key.maxLength', props(at('$defs/setting'))['key']?.['maxLength'], m.settingKeyMaxLength],
    ['setting.label.maxLength', props(at('$defs/setting'))['label']?.['maxLength'], m.settingLabelMaxLength],
    ['string default maxLength', defaultOf('string')['maxLength'], m.stringDefaultMaxLength],
    ['integer default minimum', defaultOf('integer')['minimum'], -m.maxSafeInteger],
    ['integer default maximum', defaultOf('integer')['maximum'], m.maxSafeInteger],
    ['options.maxItems', optionsThen['maxItems'], m.maxOptions],
    ['option.value.minLength', props(at('$defs/option'))['value']?.['minLength'], 1],
    ['option.value.maxLength', props(at('$defs/option'))['value']?.['maxLength'], m.optionValueMaxLength],
    ['option.label.maxLength', props(at('$defs/option'))['label']?.['maxLength'], m.settingLabelMaxLength],
  ];

  it.each(expected)('%s comes from policy/limits.json', (_name, actual, limit) => {
    expect(actual).toBe(limit);
  });

  it('every numeric bound in the schema is one of the checked ones', () => {
    const bounds: unknown[] = [];
    const walk = (node: unknown): void => {
      if (Array.isArray(node)) node.forEach(walk);
      else if (typeof node === 'object' && node !== null) {
        for (const [k, v] of Object.entries(node)) {
          if (['minLength', 'maxLength', 'minItems', 'maxItems', 'minimum', 'maximum'].includes(k)) bounds.push(v);
          else walk(v);
        }
      }
    };
    walk(schema);
    // The only bounds that are not limits are the "not empty" minimums of 1.
    const fromLimits = bounds.filter((b) => b !== 1);
    const checked = expected.map((e) => e[2]);
    for (const b of fromLimits) expect(checked, `bound ${String(b)} has no limits.json check`).toContain(b);
  });
});

describe('manifest schema package', () => {
  it('ships in the npm package', () => {
    const pkg = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')) as { files: string[] };
    expect(pkg.files).toContain('schema/');
  });
});
