// The semantic manifest rules, ported from
// packages/golpo_core/lib/src/plugins/manifest_validators.dart and
// sign_in_domains.dart (SignInPermissionValidator): identity, capabilities,
// secure-storage consistency, the settings schema, network and sign-in
// domains.
//
// Every validator reports all the errors it finds, never throws, and names
// the manifest field path of each. Limits come from policy/limits.json;
// lengths count Unicode code points except where the app counts UTF-16 units
// (a setting key's length).
import { getLimits } from '../policy/limits.js';
import { anyHostSupported, DomainPattern, DomainPatternError, maxNetworkPatterns, PATTERN_PROBLEMS, type PatternProblem, tryParsePattern, validateAllowlist } from './allowlist.js';
import { clip, codePointLength, makeError, type PackageError } from './errors.js';
import type { ManifestValidator, PluginManifest, SettingField } from './parse.js';

const limits = () => getLimits().manifest;

/** Code points Dart's `String.trim` removes: Unicode White_Space plus U+FEFF (JavaScript's `trim` lacks U+0085). */
function isDartWhitespace(c: number): boolean {
  return (
    (c >= 0x09 && c <= 0x0d) ||
    c === 0x20 ||
    c === 0x85 ||
    c === 0xa0 ||
    c === 0x1680 ||
    (c >= 0x2000 && c <= 0x200a) ||
    c === 0x2028 ||
    c === 0x2029 ||
    c === 0x202f ||
    c === 0x205f ||
    c === 0x3000 ||
    c === 0xfeff
  );
}

/** Whether the text is empty after Dart-style trimming. */
function isBlank(text: string): boolean {
  for (let i = 0; i < text.length; i++) if (!isDartWhitespace(text.charCodeAt(i))) return false;
  return true;
}

/** Control characters: below U+0020 (newlines optionally allowed) and U+007F to U+009F. */
function hasControl(text: string, allowNewline = false): boolean {
  for (const ch of text) {
    const r = ch.codePointAt(0) as number;
    if ((r < 0x20 && !(allowNewline && (r === 0x0a || r === 0x0d))) || (r >= 0x7f && r <= 0x9f)) return true;
  }
  return false;
}

const ID_PATTERN = /^[a-z][a-z0-9]*(-[a-z0-9]+)*(\.[a-z0-9]+(-[a-z0-9]+)*)+$/;
const SETTING_KEY_PATTERN = /^[A-Za-z][A-Za-z0-9_]*$/;

export interface IdentityFields {
  id?: string | undefined;
  name?: string | undefined;
  description?: string | undefined;
  authorName?: string | undefined;
}

/** Identity rule violations for whichever fields are given (undefined skips the field). */
export function identityErrors({ id, name, description, authorName }: IdentityFields): PackageError[] {
  const m = limits();
  const errors: PackageError[] = [];
  const invalid = (field: string, detail: string, value?: string): void => {
    errors.push(
      makeError('manifest.invalid-field', {
        field,
        value: value === undefined ? undefined : clip(value),
        detail,
      }),
    );
  };

  if (id !== undefined) {
    const n = codePointLength(id);
    if (n < m.idMinLength || n > m.idMaxLength) {
      invalid('id', `must be ${m.idMinLength} to ${m.idMaxLength} characters`, id);
    } else if (!ID_PATTERN.test(id)) {
      invalid(
        'id',
        'must be reverse-DNS: lowercase letters, digits and hyphens in dot-separated segments, such as org.example.plugin',
        id,
      );
    } else if (id.endsWith('.setting')) {
      // Secret settings live in the keychain under `golpo.plugin.<id>.setting.<key>`, so an id ending in `.setting`
      // could share names with another plugin's.
      invalid(
        'id',
        'the last part of the id must not be "setting": its keychain names could overlap another plugin\'s secret settings',
        id,
      );
    }
  }
  if (name !== undefined && (isBlank(name) || codePointLength(name) > m.nameMaxLength || hasControl(name))) {
    invalid('name', `must be 1 to ${m.nameMaxLength} characters without control characters`, name);
  }
  if (description !== undefined && (codePointLength(description) > m.descriptionMaxLength || hasControl(description, true))) {
    invalid('description', `must be at most ${m.descriptionMaxLength} characters without control characters`);
  }
  if (
    authorName !== undefined &&
    (isBlank(authorName) || codePointLength(authorName) > m.authorNameMaxLength || hasControl(authorName))
  ) {
    invalid('author.name', `must be 1 to ${m.authorNameMaxLength} characters without control characters`, authorName);
  }
  return errors;
}

/** `id`, `name`, `description` and `author.name` rules. `version` and `apiVersion` are checked while parsing. */
export const identityValidator: ManifestValidator = {
  validate: (manifest) =>
    identityErrors({
      id: manifest.id,
      name: manifest.name,
      description: manifest.description,
      authorName: manifest.author.name,
    }),
};

/** Capabilities are non-empty and unique. */
export const capabilityValidator: ManifestValidator = {
  validate(manifest) {
    const errors: PackageError[] = [];
    if (manifest.capabilities.length === 0) {
      errors.push(
        makeError('manifest.missing-field', { field: 'capabilities', detail: 'at least one capability is required' }),
      );
    }
    const seen = new Set<string>();
    manifest.capabilities.forEach((cap, i) => {
      if (seen.has(cap)) {
        errors.push(
          makeError('manifest.invalid-field', {
            field: `capabilities[${i}]`,
            value: cap,
            detail: 'capability is declared more than once',
          }),
        );
      }
      seen.add(cap);
    });
    return errors;
  },
};

/** `account` requires `permissions.secureStorage: true` (the reverse is allowed). */
export const storagePermissionValidator: ManifestValidator = {
  validate(manifest) {
    if (manifest.capabilities.includes('account') && !manifest.permissions.secureStorage) {
      return [
        makeError('manifest.inconsistent-permissions', {
          field: 'permissions.secureStorage',
          detail: 'the account capability requires secureStorage: true',
        }),
      ];
    }
    return [];
  },
};

/** The `settings` schema: well-formed unique keys, labels, defaults that fit the type, options for `enum`. */
export const settingsSchemaValidator: ManifestValidator = {
  validate(manifest) {
    const m = limits();
    const errors: PackageError[] = [];
    const settings = manifest.settings;
    if (settings.length > m.maxSettings) {
      errors.push(
        makeError('manifest.invalid-setting', {
          field: 'settings',
          detail: `at most ${m.maxSettings} settings are allowed`,
        }),
      );
    }
    const keys = new Set<string>();
    settings.forEach((s, i) => {
      const path = `settings[${i}]`;
      const bad = (field: string, detail: string): void => {
        errors.push(makeError('manifest.invalid-setting', { field: `${path}.${field}`, value: clip(s.key), detail }));
      };
      if (s.key.length > m.settingKeyMaxLength || !SETTING_KEY_PATTERN.test(s.key)) {
        bad(
          'key',
          `must start with a letter and use only letters, digits and underscores, at most ${m.settingKeyMaxLength} characters`,
        );
      } else if (keys.has(s.key)) {
        bad('key', 'setting key is declared more than once');
      } else {
        keys.add(s.key);
      }
      if (isBlank(s.label) || codePointLength(s.label) > m.settingLabelMaxLength || hasControl(s.label)) {
        bad('label', `must be 1 to ${m.settingLabelMaxLength} characters`);
      }
      checkDefault(s, bad);
      if (s.type === 'secret' && !secretAllowed(manifest.apiVersion)) {
        bad('type', 'a secret setting needs apiVersion 1.1 or later');
      }
    });
    return errors;
  },
};

/** `secret` settings arrived with API 1.1: the declared version must be 1.1 or later (same major). */
function secretAllowed(v: PluginManifest['apiVersion']): boolean {
  return v.major > 1n || (v.major === 1n && v.minor >= 1n);
}

function checkDefault(s: SettingField, bad: (field: string, detail: string) => void): void {
  const m = limits();
  const d = s.default;
  switch (s.type) {
    case 'string':
      if (typeof d !== 'string') bad('default', 'a string setting needs a string default');
      else if (codePointLength(d) > m.stringDefaultMaxLength) {
        bad('default', `default is longer than ${m.stringDefaultMaxLength} characters`);
      }
      break;
    case 'boolean':
      if (typeof d !== 'boolean') bad('default', 'a boolean setting needs true or false as default');
      break;
    case 'integer':
      // Only an integer literal decodes to a `number`; one with a fraction or exponent is a JsonFloat
      // (a double in the app), so never an integer.
      if (typeof d !== 'number' || Math.abs(d) > m.maxSafeInteger) {
        bad('default', 'an integer setting needs a whole number default');
      }
      break;
    case 'enum':
      checkEnum(s, bad);
      break;
    case 'secret':
      if (d !== '') bad('default', 'a secret has no default: it must be the empty string');
      break;
  }
}

function checkEnum(s: SettingField, bad: (field: string, detail: string) => void): void {
  const m = limits();
  const options = s.options;
  if (options.length === 0) bad('options', 'an enum setting needs at least one option');
  else if (options.length > m.maxOptions) bad('options', `at most ${m.maxOptions} options`);
  const values = new Set<string>();
  options.forEach((o, j) => {
    if (o.value === '' || codePointLength(o.value) > m.optionValueMaxLength) {
      bad(`options[${j}].value`, `must be 1 to ${m.optionValueMaxLength} characters`);
    } else if (values.has(o.value)) {
      bad(`options[${j}].value`, 'option value is declared more than once');
    } else {
      values.add(o.value);
    }
    if (isBlank(o.label) || codePointLength(o.label) > m.settingLabelMaxLength || hasControl(o.label)) {
      bad(`options[${j}].label`, `must be 1 to ${m.settingLabelMaxLength} characters`);
    }
  });
  const d = s.default;
  if (typeof d !== 'string' || !options.some((o) => o.value === d)) {
    bad('default', 'default must be one of the option values');
  }
}

/** `permissions.network` entries follow the allowlist grammar; every bad entry is reported in one pass. */
export const networkPermissionValidator: ManifestValidator = {
  validate: (manifest) => validateAllowlist(manifest.permissions.network, 'permissions.network', maxNetworkPatterns(), manifest.apiVersion),
};

const SIGN_IN_FIELD = 'permissions.signIn';
const WILDCARD_PROBLEM = 'is a wildcard; a sign-in domain must be one exact host name';

/** Why a sign-in entry is not acceptable, or undefined when it is (its canonical host is then added to `seen`). */
function signInProblem(
  text: string,
  network: readonly DomainPattern[],
  seen: Set<string>,
): { problem: string; detail: string } | undefined {
  if (text.includes('*')) return { problem: 'wildcard', detail: WILDCARD_PROBLEM };
  let pattern: DomainPattern;
  try {
    pattern = DomainPattern.parse(text);
  } catch (e) {
    if (!(e instanceof DomainPatternError)) throw e;
    return { problem: e.problem, detail: PATTERN_PROBLEMS[e.problem] };
  }
  if (pattern.isWildcard) return { problem: 'wildcard', detail: WILDCARD_PROBLEM };
  const host = pattern.host;
  if (!network.some((p) => p.matches(host))) {
    return { problem: 'not-in-network', detail: 'is not matched by any network permission' };
  }
  if (seen.has(host)) {
    const duplicate: PatternProblem = 'duplicate';
    return { problem: duplicate, detail: PATTERN_PROBLEMS[duplicate] };
  }
  seen.add(host);
  return undefined;
}

/**
 * `permissions.signIn` is required and non-empty with `account`, forbidden
 * without it, and lists distinct exact hosts the network permissions allow.
 */
export const signInPermissionValidator: ManifestValidator = {
  validate(manifest) {
    const signIn = manifest.permissions.signIn;
    if (!manifest.capabilities.includes('account')) {
      if (signIn === undefined) return [];
      return [
        makeError('manifest.inconsistent-permissions', {
          field: SIGN_IN_FIELD,
          detail: 'only a plugin with the account capability may declare sign-in domains',
        }),
      ];
    }
    if (signIn === undefined || signIn.length === 0) {
      return [
        makeError('manifest.inconsistent-permissions', {
          field: SIGN_IN_FIELD,
          detail: 'the account capability requires a non-empty list of sign-in domains',
        }),
      ];
    }
    const max = limits().maxSignInDomains;
    const errors: PackageError[] = [];
    if (signIn.length > max) {
      errors.push(
        makeError('manifest.invalid-permission', {
          field: SIGN_IN_FIELD,
          problem: 'too-many',
          detail: `at most ${max} sign-in domains are allowed`,
        }),
      );
    }
    // Bad network entries are reported by the network validator and match nothing here.
    const network = manifest.permissions.network.flatMap((text) => {
      const p = tryParsePattern(text, anyHostSupported(manifest.apiVersion));
      return p === undefined ? [] : [p];
    });
    const seen = new Set<string>();
    signIn.forEach((text, i) => {
      const found = signInProblem(text, network, seen);
      if (found !== undefined) {
        errors.push(
          makeError('manifest.invalid-permission', {
            field: `${SIGN_IN_FIELD}[${i}]`,
            value: clip(text),
            problem: found.problem,
            detail: `"${clip(text)}" ${found.detail}`,
          }),
        );
      }
    });
    return errors;
  },
};

/** The validators every manifest goes through, in the app's reporting order. */
export const DEFAULT_VALIDATORS: readonly ManifestValidator[] = [
  identityValidator,
  capabilityValidator,
  storagePermissionValidator,
  settingsSchemaValidator,
  networkPermissionValidator,
  signInPermissionValidator,
];

export type { PluginManifest };
