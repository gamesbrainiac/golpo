// The mock host's stores (task REF-113, add-reference-plugins spec plugin-sdk
// "Mock host enforces permissions like the app"): `host.storage`,
// `host.secureStorage` and `host.settings` with the app's rules, quotas, error
// codes and reasons, ported from packages/golpo_plugin_host/lib/src/services/
//
//   plugin_storage_service.dart   FakeStorage
//   secure_storage_service.dart   FakeSecureStorage
//   plugin_settings_service.dart  FakeSettings
//
// and proven against them by the shared vectors
// (tools/plugin-fixtures/vectors/host-services.json, which the app's
// test/services/host_services_vectors_test.dart runs through the real
// services). Each store belongs to one mock host (one plugin): two mock hosts
// never share state. Nothing is persisted between runs; a test seeds what it
// needs (`seed`, `setValues`) and inspects what the plugin left (`snapshot`,
// `usedBytes`). Error messages are the app's where the app's are fixed text;
// they are not part of the contract (code and reason are).
import { getLimits, type Limits } from '../policy/limits.js';
import type { Clock } from './clock.js';
import { HostCallRejection } from './engine.js';
import { hasLoneSurrogate, hostJsonText, isHostJson, utf8Length } from './host-json.js';

/** A store answer: the result the plugin's promise resolves with (JSON). */
type Handler = (args: readonly unknown[]) => unknown;

function rejection(code: string, reason: string, message: string, retryAfterSeconds?: number): HostCallRejection {
  return new HostCallRejection({ code, reason, message, ...(retryAfterSeconds === undefined ? {} : { retryAfterSeconds }) });
}

const invalid = (message: string): HostCallRejection => rejection('plugin-fault', 'invalid-argument', message);

function argsOf(member: string, args: readonly unknown[], count: number): readonly unknown[] {
  if (args.length !== count) throw invalid(`${member} takes ${count} argument${count === 1 ? '' : 's'}`);
  return args;
}

/** A fresh copy of a stored JSON value. */
const copy = (json: string): unknown => JSON.parse(json) as unknown;

/** UTF-16 code unit order, as Dart's String.compareTo. */
const byCodeUnits = (a: string, b: string): number => (a < b ? -1 : a > b ? 1 : 0);

// ---- host.storage ----------------------------------------------------------------------------

interface StorageEntry {
  /** JSON.stringify of the value, for fresh copies. */
  readonly json: string;
  /** What the entry counts toward the quota. */
  readonly size: number;
}

/**
 * `host.storage`: a private key-value store with the app's quota. An entry counts the UTF-8 bytes of its key, the
 * UTF-8 bytes of its value as the host's compact JSON (host-json.ts) and `storageEntryOverheadBytes`; at most
 * `pluginStorageQuotaBytes` in total and `maxStorageEntries` entries. A refused set changes nothing.
 */
export class FakeStorage {
  private readonly entries = new Map<string, StorageEntry>();
  private readonly limits: Limits;

  constructor(limits: Limits = getLimits()) {
    this.limits = limits;
  }

  /** The handlers of `storage.get`, `storage.set`, `storage.remove` and `storage.keys`. */
  readonly handlers: Readonly<Record<string, Handler>> = {
    'storage.get': (args) => this.get(argsOf('storage.get', args, 1)[0]),
    'storage.set': (args) => {
      const [key, value] = argsOf('storage.set', args, 2);
      this.set(key, value);
      return null;
    },
    'storage.remove': (args) => {
      this.remove(argsOf('storage.remove', args, 1)[0]);
      return null;
    },
    'storage.keys': (args) => {
      argsOf('storage.keys', args, 0);
      return this.keys();
    },
  };

  private checkKey(key: unknown): string {
    if (typeof key !== 'string') throw invalid('the key must be a string');
    if (key.length === 0) throw invalid('the key must not be empty');
    const max = this.limits.storage.maxStorageKeyChars;
    if (key.length > max) throw invalid(`the key is longer than ${max} characters`);
    if (key.includes('\u0000')) throw invalid('the key must not contain NUL');
    if (hasLoneSurrogate(key)) throw invalid('the key is not well-formed text');
    return key;
  }

  /** The stored value (a fresh copy), or null. */
  get(key: unknown): unknown {
    const entry = this.entries.get(this.checkKey(key));
    return entry === undefined ? null : copy(entry.json);
  }

  /** Stores `value` under `key`; throws HostCallRejection (`invalid-argument`, `storage-quota`) and then changes nothing. */
  set(key: unknown, value: unknown): void {
    const k = this.checkKey(key);
    const { storage, sandbox } = this.limits;
    if (!isHostJson(value, sandbox.maxPluginValueDepth)) throw invalid('the value is not a JSON value');
    const size = utf8Length(k) + utf8Length(hostJsonText(value)) + storage.storageEntryOverheadBytes;
    const quota = (): HostCallRejection => rejection('plugin-fault', 'storage-quota', 'the plugin storage quota is exceeded');
    if (size > storage.pluginStorageQuotaBytes) throw quota();
    const existing = this.entries.get(k);
    if (existing === undefined && this.entries.size >= storage.maxStorageEntries) throw quota();
    if (this.usedBytes() - (existing?.size ?? 0) + size > storage.pluginStorageQuotaBytes) throw quota();
    this.entries.set(k, { json: JSON.stringify(value), size });
  }

  /** Removes `key`; an absent key is ignored. */
  remove(key: unknown): void {
    this.entries.delete(this.checkKey(key));
  }

  /** Every key in UTF-16 code unit order. */
  keys(): string[] {
    return [...this.entries.keys()].sort(byCodeUnits).slice(0, this.limits.storage.maxStorageEntries);
  }

  /** Bytes counted toward the quota now. */
  usedBytes(): number {
    let total = 0;
    for (const e of this.entries.values()) total += e.size;
    return total;
  }

  /** Test setup: stores each value with the plugin's own rules (a value the app would refuse throws). */
  seed(values: Readonly<Record<string, unknown>>): void {
    for (const [k, v] of Object.entries(values)) this.set(k, v);
  }

  /** Every stored entry, as fresh copies, keys in code unit order. */
  snapshot(): Record<string, unknown> {
    return Object.fromEntries(this.keys().map((k) => [k, copy((this.entries.get(k) as StorageEntry).json)]));
  }

  /** Wipes everything (the app does this when the plugin is removed). */
  clear(): void {
    this.entries.clear();
  }
}

// ---- host.secureStorage ----------------------------------------------------------------------

/** What the device's secure store is doing (the app's SecureStoreFailure). */
export type SecureStoreState = 'available' | 'locked' | 'unavailable';

const SECURE_KEY = /^[A-Za-z0-9_-]+$/;

/**
 * `host.secureStorage`: string values under keys of 1 to `maxSecureStorageKeyChars` of `A-Z a-z 0-9 _ -`, each at
 * most `maxSecureStorageValueBytes` of UTF-8, at most `maxSecureStorageEntries` entries. Only a manifest with
 * `permissions.secureStorage: true` gets it (mock-host.ts). Every value written or read is reported to `onSecret`, as
 * the app registers it for log redaction.
 *
 * The device can be made `locked` (`rate-limited` reason `secure-storage-locked`, retry after
 * `secureStorageLockedRetryAfterSeconds`) or `unavailable` (`plugin-fault` reason `secure-storage-unavailable`), now
 * (`setState`) or until the mock clock reaches a time (`lockUntil`). Arguments are checked first, as in the app.
 *
 * One difference in timing the mock does not model: the app keeps its count of a plugin's keys in an index it loads
 * on the plugin's first secure-storage operation in a process; a `set` of a 33rd key while the store is locked is
 * refused as `storage-quota` once that index is loaded (as it is here, always) and as `secure-storage-locked` when the
 * locked store is the first thing the process touches.
 */
export class FakeSecureStorage {
  private readonly entries = new Map<string, string>();
  private readonly limits: Limits;
  private readonly clock: Clock;
  private readonly onSecret: (value: string) => void;
  private state: SecureStoreState = 'available';
  private lockedUntilMs: number | undefined;

  constructor(options: { limits?: Limits; clock: Clock; onSecret?: (value: string) => void }) {
    this.limits = options.limits ?? getLimits();
    this.clock = options.clock;
    this.onSecret = options.onSecret ?? (() => undefined);
  }

  readonly handlers: Readonly<Record<string, Handler>> = {
    'secureStorage.get': (args) => {
      if (args.length !== 1) throw this.wrongArguments();
      return this.get(args[0]);
    },
    'secureStorage.set': (args) => {
      if (args.length !== 2) throw this.wrongArguments();
      this.set(args[0], args[1]);
      return null;
    },
    'secureStorage.remove': (args) => {
      if (args.length !== 1) throw this.wrongArguments();
      this.remove(args[0]);
      return null;
    },
  };

  private wrongArguments(): HostCallRejection {
    return invalid('Wrong arguments for secure storage');
  }

  /** Makes the device's store available, locked or unavailable until changed again. */
  setState(state: SecureStoreState): void {
    this.state = state;
    this.lockedUntilMs = undefined;
  }

  /** Locks the store until the mock clock reaches `untilMs` (epoch milliseconds). */
  lockUntil(untilMs: number): void {
    this.state = 'available';
    this.lockedUntilMs = untilMs;
  }

  /** The store's state now (a `lockUntil` lock ends when the clock reaches its time). */
  currentState(): SecureStoreState {
    if (this.lockedUntilMs !== undefined && this.clock.now() < this.lockedUntilMs) return 'locked';
    return this.state;
  }

  private checkKey(key: unknown): string {
    const max = this.limits.secureStorage.maxSecureStorageKeyChars;
    if (typeof key !== 'string' || key.length === 0 || key.length > max || !SECURE_KEY.test(key)) {
      throw invalid(`Secure storage keys are 1 to ${max} letters, digits, "_" or "-"`);
    }
    return key;
  }

  private checkValue(value: unknown): string {
    if (typeof value !== 'string' || hasLoneSurrogate(value)) throw invalid('Secure storage values must be valid text');
    const max = this.limits.secureStorage.maxSecureStorageValueBytes;
    if (utf8Length(value) > max) {
      throw rejection('plugin-fault', 'storage-quota', `The value is larger than secure storage allows (${max / 1024} KB)`);
    }
    return value;
  }

  private checkStore(): void {
    switch (this.currentState()) {
      case 'locked':
        throw rejection(
          'rate-limited',
          'secure-storage-locked',
          'Secure storage is locked until the device is unlocked',
          this.limits.secureStorage.secureStorageLockedRetryAfterSeconds,
        );
      case 'unavailable':
        throw rejection('plugin-fault', 'secure-storage-unavailable', 'Secure storage is not available on this device');
      default:
    }
  }

  get(key: unknown): string | null {
    const k = this.checkKey(key);
    this.checkStore();
    const value = this.entries.get(k) ?? null;
    if (value !== null) this.onSecret(value);
    return value;
  }

  set(key: unknown, value: unknown): void {
    const k = this.checkKey(key);
    const v = this.checkValue(value);
    this.onSecret(v);
    const max = this.limits.secureStorage.maxSecureStorageEntries;
    if (!this.entries.has(k) && this.entries.size >= max) {
      throw rejection('plugin-fault', 'storage-quota', `Secure storage is full (${max} entries)`);
    }
    this.checkStore();
    this.entries.set(k, v);
  }

  remove(key: unknown): void {
    const k = this.checkKey(key);
    this.checkStore();
    this.entries.delete(k);
  }

  /** Test setup: stores each value with the plugin's own rules. */
  seed(values: Readonly<Record<string, string>>): void {
    for (const [k, v] of Object.entries(values)) this.set(k, v);
  }

  /** Every stored entry, keys in code unit order. */
  snapshot(): Record<string, string> {
    return Object.fromEntries([...this.entries.keys()].sort(byCodeUnits).map((k) => [k, this.entries.get(k) as string]));
  }

  clear(): void {
    this.entries.clear();
  }
}

// ---- host.settings ---------------------------------------------------------------------------

/** A declared setting, as in the manifest (`settings[]`). */
export interface SettingDeclaration {
  readonly key: string;
  readonly type: 'string' | 'boolean' | 'integer' | 'enum' | 'secret';
  readonly default: unknown;
  readonly options?: readonly { readonly value: string; readonly label?: string }[];
}

/**
 * `host.settings`: the user's value of each declared setting, or its declared default when there is none or it does
 * not fit the declared type. An undeclared key gives null (the spec says undefined; a host result is JSON), even when
 * the user store has a value for it. The user's values are set by the test (`setValue`, `setValues`), as the user
 * would in the app's settings screen.
 *
 * A JavaScript number cannot say whether it was written `3` or `3.0`; the app's user store holds Dart values, where an
 * integer setting takes only an `int`. Here an integer setting takes any whole number.
 */
export class FakeSettings {
  private readonly declared: readonly SettingDeclaration[];
  private readonly values = new Map<string, unknown>();
  private readonly onSecret: (value: string) => void;

  /**
   * `onSecret` is told every secret value before `settings.secret` hands it to the plugin (the app registers it
   * with log redaction first).
   */
  constructor(declared: readonly SettingDeclaration[], values: Readonly<Record<string, unknown>> = {}, onSecret?: (value: string) => void) {
    this.declared = declared;
    this.onSecret = onSecret ?? (() => undefined);
    this.setValues(values);
    // The app registers every secret setting of the plugin when its runtime loads.
    for (const f of declared) if (f.type === 'secret') this.noteSecret(f.key);
  }

  readonly handlers: Readonly<Record<string, Handler>> = {
    'settings.get': (args) => {
      const [key] = argsOf('settings.get', args, 1);
      if (typeof key !== 'string') throw invalid('the key must be a string');
      return this.get(key);
    },
    'settings.all': (args) => {
      argsOf('settings.all', args, 0);
      return this.all();
    },
    // API 1.1: the string the user set, or null; a key that is not a declared secret setting is refused.
    'settings.secret': (args) => {
      const [key] = argsOf('settings.secret', args, 1);
      if (typeof key !== 'string') throw invalid('the key must be a string');
      const field = this.declared.find((f) => f.key === key);
      if (field === undefined || field.type !== 'secret') throw invalid('the key is not a declared secret setting');
      this.noteSecret(key);
      return this.secretValue(key);
    },
  };

  private secretValue(key: string): string | null {
    const value = this.values.get(key);
    return typeof value === 'string' && value !== '' ? value : null;
  }

  private noteSecret(key: string): void {
    const value = this.secretValue(key);
    if (value !== null) this.onSecret(value);
  }

  /** Sets the user's value of `key` (any value: one that does not fit its declaration reads as the default). */
  setValue(key: string, value: unknown): void {
    this.values.set(key, structuredClone(value));
    if (this.declared.some((f) => f.key === key && f.type === 'secret')) this.noteSecret(key);
  }

  setValues(values: Readonly<Record<string, unknown>>): void {
    for (const [k, v] of Object.entries(values)) this.setValue(k, v);
  }

  /** Forgets the user's value of `key` (or all of them). */
  clearValue(key?: string): void {
    if (key === undefined) this.values.clear();
    else this.values.delete(key);
  }

  private effective(field: SettingDeclaration): unknown {
    if (this.values.has(field.key)) {
      const value = this.values.get(field.key);
      if (fits(field, value)) return structuredClone(value);
    }
    return structuredClone(field.default);
  }

  get(key: string): unknown {
    const field = this.declared.find((f) => f.key === key);
    return field === undefined || field.type === 'secret' ? null : this.effective(field);
  }

  all(): Record<string, unknown> {
    return Object.fromEntries(this.declared.filter((f) => f.type !== 'secret').map((f) => [f.key, this.effective(f)]));
  }
}

function fits(field: SettingDeclaration, value: unknown): boolean {
  switch (field.type) {
    case 'string':
      return typeof value === 'string';
    case 'boolean':
      return typeof value === 'boolean';
    case 'integer':
      return Number.isInteger(value);
    case 'enum':
      return typeof value === 'string' && (field.options ?? []).some((o) => o.value === value);
    default:
      return false;
  }
}
