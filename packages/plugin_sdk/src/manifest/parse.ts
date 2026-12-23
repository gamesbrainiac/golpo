// Strict-by-type parsing of a decoded `manifest.json`, ported from
// packages/golpo_core/lib/src/plugins/manifest_parser.dart and the model of
// plugin_manifest.dart.
//
// Parsing checks structure only: required fields, JSON types and values that
// cannot be represented in the model (a version that is not a semantic
// version, an unknown capability or setting type). Every structural error is
// collected in one pass, in the app's order. Unknown top-level fields are
// ignored (kept in `unknownFields`), as in the app. A JSON `null` counts as
// absent, as in the app.
import { makeError, type PackageError, type PackageErrorCode } from './errors.js';
import { JsonFloat, type JsonObject, type JsonValue } from './strict-json.js';
import { normalizeHostName } from './host-name.js';
import {
  type ApiVersion,
  parseApiVersion,
  parseSemanticVersion,
  type SemanticVersion,
} from './versions.js';

export const CAPABILITIES = ['search', 'source', 'account', 'metadata', 'progress-sync', 'texts'] as const;
export type Capability = (typeof CAPABILITIES)[number];

export const SETTING_TYPES = ['string', 'boolean', 'enum', 'integer', 'secret'] as const;
export type SettingType = (typeof SETTING_TYPES)[number];

export interface ManifestAuthor {
  readonly name: string;
  readonly url?: string;
}

export interface ManifestPermissions {
  /** `permissions.network` as written. */
  readonly network: readonly string[];
  /** `permissions.signIn` as written; undefined when absent (or `null`). */
  readonly signIn?: readonly string[];
  /** The normalised sign-in hosts (entries that do not normalise are left out). */
  readonly signInDomains: readonly string[];
  readonly secureStorage: boolean;
}

export interface SettingOption {
  readonly value: string;
  readonly label: string;
}

export interface SettingField {
  readonly key: string;
  readonly label: string;
  readonly type: SettingType;
  /** The `default` as decoded: a number for an integer literal, a JsonFloat for a literal with fraction or exponent. */
  readonly default: JsonValue;
  readonly options: readonly SettingOption[];
}

export interface FileRef {
  readonly file: string;
  readonly sha256: string;
}

export interface PluginManifest {
  readonly id: string;
  readonly name: string;
  readonly version: SemanticVersion;
  readonly author: ManifestAuthor;
  readonly description: string;
  readonly apiVersion: ApiVersion;
  readonly capabilities: readonly Capability[];
  readonly permissions: ManifestPermissions;
  readonly settings: readonly SettingField[];
  readonly bundle: FileRef;
  readonly icon?: FileRef;
  readonly keyId?: string;
  /** Top-level members this version does not know; ignored, never an error. */
  readonly unknownFields: ReadonlyMap<string, JsonValue>;
}

/** Outcome of parsing: a manifest or the list of errors, never both. */
export type ManifestParseResult =
  | { readonly ok: true; readonly manifest: PluginManifest; readonly errors: readonly [] }
  | { readonly ok: false; readonly errors: readonly PackageError[] };

/** A semantic rule over a parsed manifest. Returns every error it finds and never throws. */
export interface ManifestValidator {
  validate(manifest: PluginManifest): PackageError[];
}

const KNOWN_TOP_LEVEL: ReadonlySet<string> = new Set([
  'id',
  'name',
  'version',
  'author',
  'description',
  'apiVersion',
  'capabilities',
  'permissions',
  'settings',
  'bundle',
  'icon',
  'keyId',
]);

export function typeName(v: JsonValue | undefined): string {
  if (v === null || v === undefined) return 'null';
  if (typeof v === 'boolean') return 'a boolean';
  if (typeof v === 'number' || v instanceof JsonFloat) return 'a number';
  if (typeof v === 'string') return 'a string';
  if (Array.isArray(v)) return 'an array';
  return 'an object';
}

const join = (parent: string, key: string): string => (parent === '' ? key : `${parent}.${key}`);

function isCapability(name: string): name is Capability {
  return (CAPABILITIES as readonly string[]).includes(name);
}

function isSettingType(name: string): name is SettingType {
  return (SETTING_TYPES as readonly string[]).includes(name);
}

class Reader {
  readonly errors: PackageError[] = [];

  private missing(path: string, detail = 'required field is missing'): void {
    this.errors.push(makeError('manifest.missing-field', { field: path, detail }));
  }

  private invalid(path: string, detail: string, code: PackageErrorCode = 'manifest.invalid-field', value?: string): void {
    this.errors.push(makeError(code, { field: path, value, detail }));
  }

  /** The value of `key` as the given kind, or undefined after recording an error. */
  private get<T extends JsonValue>(
    map: JsonObject,
    parent: string,
    key: string,
    kind: string,
    is: (v: JsonValue) => v is T,
    required = true,
  ): T | undefined {
    const path = join(parent, key);
    const v = map.get(key);
    if (v === undefined || v === null) {
      if (required) this.missing(path);
      return undefined;
    }
    if (!is(v)) {
      this.invalid(path, `expected ${kind}, found ${typeName(v)}`);
      return undefined;
    }
    return v;
  }

  private string(map: JsonObject, parent: string, key: string, required = true): string | undefined {
    return this.get(map, parent, key, 'a string', (v): v is string => typeof v === 'string', required);
  }

  private object(map: JsonObject, parent: string, key: string, required = true): JsonObject | undefined {
    const path = join(parent, key);
    const v = map.get(key);
    if (v === undefined || v === null) {
      if (required) this.missing(path);
      return undefined;
    }
    if (!(v instanceof Map)) {
      this.invalid(path, `expected an object, found ${typeName(v)}`);
      return undefined;
    }
    return v;
  }

  private stringList(map: JsonObject, parent: string, key: string, required = true): string[] | undefined {
    const list = this.get(map, parent, key, 'an array', (v): v is JsonValue[] => Array.isArray(v), required);
    if (list === undefined) return undefined;
    const path = join(parent, key);
    const out: string[] = [];
    let ok = true;
    list.forEach((item, i) => {
      if (typeof item === 'string') out.push(item);
      else {
        ok = false;
        this.invalid(`${path}[${i}]`, `expected a string, found ${typeName(item)}`);
      }
    });
    return ok ? out : undefined;
  }

  manifest(json: JsonObject): PluginManifest | undefined {
    const id = this.string(json, '', 'id');
    const name = this.string(json, '', 'name');
    const versionText = this.string(json, '', 'version');
    const description = this.string(json, '', 'description');
    const apiText = this.string(json, '', 'apiVersion');
    const keyId = this.string(json, '', 'keyId', false);

    let version: SemanticVersion | undefined;
    if (versionText !== undefined) {
      version = parseSemanticVersion(versionText);
      if (version === undefined) this.invalid('version', 'not a semantic version', 'manifest.invalid-field', versionText);
    }
    let apiVersion: ApiVersion | undefined;
    if (apiText !== undefined) {
      apiVersion = parseApiVersion(apiText);
      if (apiVersion === undefined) this.invalid('apiVersion', 'expected major.minor', 'manifest.invalid-field', apiText);
    }

    const author = this.author(json);
    const capabilities = this.capabilities(json);
    const permissions = this.permissions(json);
    const settings = this.settings(json);
    const bundle = this.fileRef(json, 'bundle', true);
    const icon = this.fileRef(json, 'icon', false);

    if (
      this.errors.length > 0 ||
      id === undefined ||
      name === undefined ||
      version === undefined ||
      description === undefined ||
      apiVersion === undefined ||
      author === undefined ||
      capabilities === undefined ||
      permissions === undefined ||
      settings === undefined ||
      bundle === undefined
    ) {
      return undefined;
    }
    const unknownFields = new Map<string, JsonValue>();
    for (const [k, v] of json) if (!KNOWN_TOP_LEVEL.has(k)) unknownFields.set(k, v);
    return {
      id,
      name,
      version,
      author,
      description,
      apiVersion,
      capabilities,
      permissions,
      settings,
      bundle,
      ...(icon === undefined ? {} : { icon }),
      ...(keyId === undefined ? {} : { keyId }),
      unknownFields,
    };
  }

  private author(json: JsonObject): ManifestAuthor | undefined {
    const map = this.object(json, '', 'author');
    if (map === undefined) return undefined;
    const name = this.string(map, 'author', 'name');
    const url = this.string(map, 'author', 'url', false);
    if (name === undefined) return undefined;
    return url === undefined ? { name } : { name, url };
  }

  private capabilities(json: JsonObject): Capability[] | undefined {
    const raw = this.get(json, '', 'capabilities', 'an array', (v): v is JsonValue[] => Array.isArray(v));
    if (raw === undefined) return undefined;
    if (raw.length === 0) {
      this.missing('capabilities', 'at least one capability is required');
      return undefined;
    }
    const out: Capability[] = [];
    raw.forEach((item, i) => {
      const path = `capabilities[${i}]`;
      if (typeof item !== 'string') {
        this.invalid(path, `expected a string, found ${typeName(item)}`);
      } else if (!isCapability(item)) {
        this.invalid(path, 'unknown capability', 'manifest.unknown-capability', item);
      } else {
        out.push(item);
      }
    });
    return out;
  }

  private permissions(json: JsonObject): ManifestPermissions | undefined {
    const map = this.object(json, '', 'permissions');
    if (map === undefined) return undefined;
    const network = this.stringList(map, 'permissions', 'network');
    const signIn = this.stringList(map, 'permissions', 'signIn', false);
    const secure = this.get(map, 'permissions', 'secureStorage', 'a boolean', (v): v is boolean => typeof v === 'boolean');
    if (network === undefined || secure === undefined) return undefined;
    const rawSignIn = map.get('signIn');
    if (rawSignIn !== undefined && rawSignIn !== null && signIn === undefined) return undefined;
    const signInDomains = (signIn ?? []).flatMap((entry) => {
      const host = normalizeHostName(entry);
      return host === undefined ? [] : [host];
    });
    return {
      network,
      ...(signIn === undefined ? {} : { signIn }),
      signInDomains,
      secureStorage: secure,
    };
  }

  private settings(json: JsonObject): SettingField[] | undefined {
    const raw = this.get(json, '', 'settings', 'an array', (v): v is JsonValue[] => Array.isArray(v), false);
    if (raw === undefined) {
      const present = json.get('settings');
      return present === undefined || present === null ? [] : undefined;
    }
    const out: SettingField[] = [];
    let ok = true;
    raw.forEach((item, i) => {
      const path = `settings[${i}]`;
      if (!(item instanceof Map)) {
        this.invalid(path, `expected an object, found ${typeName(item)}`);
        ok = false;
        return;
      }
      const field = this.setting(item, path);
      if (field === undefined) ok = false;
      else out.push(field);
    });
    return ok ? out : undefined;
  }

  private setting(map: JsonObject, path: string): SettingField | undefined {
    const key = this.string(map, path, 'key');
    const label = this.string(map, path, 'label');
    const typeText = this.string(map, path, 'type');
    const rawDefault = map.get('default');
    const hasDefault = rawDefault !== undefined && rawDefault !== null;
    if (!hasDefault) this.missing(`${path}.default`);

    let type: SettingType | undefined;
    if (typeText !== undefined) {
      type = isSettingType(typeText) ? typeText : undefined;
      if (type === undefined) {
        this.invalid(
          `${path}.type`,
          typeText === 'password'
            ? 'a password is not a setting; credentials must use sign-in'
            : 'unknown setting type',
          'manifest.invalid-setting',
          typeText,
        );
      }
    }

    const options: SettingOption[] = [];
    let optionsOk = true;
    if (type === 'enum') {
      const raw = this.get(map, path, 'options', 'an array', (v): v is JsonValue[] => Array.isArray(v));
      if (raw === undefined) {
        optionsOk = false;
      } else {
        raw.forEach((item, i) => {
          const optPath = `${path}.options[${i}]`;
          if (!(item instanceof Map)) {
            this.invalid(optPath, `expected an object, found ${typeName(item)}`);
            optionsOk = false;
            return;
          }
          const value = this.string(item, optPath, 'value');
          const optLabel = this.string(item, optPath, 'label');
          if (value === undefined || optLabel === undefined) optionsOk = false;
          else options.push({ value, label: optLabel });
        });
      }
    }

    if (key === undefined || label === undefined || type === undefined || !hasDefault || !optionsOk) return undefined;
    return { key, label, type, default: rawDefault, options };
  }

  private fileRef(json: JsonObject, key: string, required: boolean): FileRef | undefined {
    const map = this.object(json, '', key, required);
    if (map === undefined) return undefined;
    const file = this.string(map, key, 'file');
    const sha256 = this.string(map, key, 'sha256');
    return file === undefined || sha256 === undefined ? undefined : { file, sha256 };
  }
}

/**
 * Parses an already decoded manifest object, then runs the validators (only
 * when parsing succeeded). The result is the manifest or the errors.
 */
export function parseManifestJson(
  json: JsonObject,
  validators: readonly ManifestValidator[] = [],
): ManifestParseResult {
  const reader = new Reader();
  const manifest = reader.manifest(json);
  if (manifest === undefined || reader.errors.length > 0) return { ok: false, errors: reader.errors };
  const semantic = validators.flatMap((v) => v.validate(manifest));
  if (semantic.length > 0) return { ok: false, errors: semantic };
  return { ok: true, manifest, errors: [] };
}
