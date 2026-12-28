// The mock host: the `host` object a plugin sees in the harness, built from its manifest the way the
// app builds it, so that a plugin that passes in the harness behaves the same
// in the app.
//
// Which members exist is the app's grant table
// (packages/golpo_plugin_host/lib/src/services/host_api.dart `hostApiMembers`
// and `HostApiSurface.grant`), ported below and proven against it by the
// `grantCases` of the shared vectors (host-services.json): a member that is
// not granted does not exist on `host` (reading it gives `undefined`), never a
// function that throws. Every plugin has `apiVersion`, `PluginError`, the four
// `log` members, `storage.*`, `settings.*` and `crypto.*`; `fetch` needs a
// `permissions.network` domain, `secureStorage.*` needs
// `permissions.secureStorage: true`, and `auth.openSignIn` and
// `auth.callbackUrl` need the `account` capability. A manifest declaring an
// API the host does not support (another major, a newer minor) gets no host at
// all: the app refuses to install or launch it (IncompatibleApiError).
//
// The answers come from the mock's own services, each with the app's rules
// and the shared vectors as proof: `fetch` (mock-fetch.ts, fetch-safety.json),
// `storage`, `secureStorage` and `settings` (mock-stores.ts,
// host-services.json), `crypto` (mock-crypto.ts, host-services.json: real
// randomness and a real SHA-256; `randomBytes` makes it deterministic) and
// `log` (mock-log.ts). A request for a member that was
// not granted is refused as the app's router refuses it (`plugin-fault`
// reason `unknown-member`). `auth.openSignIn` has no sheet to show here: it
// rejects with `auth-required` reason `sign-in-unavailable` (the app's answer
// when no sheet can be shown) unless the test supplies `openSignIn`. During
// `acquire` it always rejects with `auth-required` reason
// `sign-in-during-acquire`, as the app does, and never asks the test.
//
// Time: everything time-dependent reads the host's clock (clock.ts; a
// MockClock by default), including the plugin's own `Date` in the engine.
import { formatApiVersion, HOST_API, checkApiCompatibility, parseApiVersion } from '../manifest/versions.js';
import { anyHostSupported, DomainAllowlist } from '../manifest/allowlist.js';
import { JsonFloat, type JsonValue } from '../manifest/strict-json.js';
import type { PluginManifest } from '../manifest/parse.js';
import { judgePreparingDetail, type PreparingVerdict } from './preparing.js';
import { getLimits, type Limits } from '../policy/limits.js';
import { type Clock, MockClock } from './clock.js';
import { HarnessEngine, type HarnessEngineOptions, HostCallRejection } from './engine.js';
import { FakeCrypto, type RandomBytesSource } from './mock-crypto.js';
import type { Fixture } from './fixtures.js';
import { FetchFailure, type LiveTransport, MockFetch, type RecordOptions } from './mock-fetch.js';
import { MockLog, type MockLogEntry } from './mock-log.js';
import { MockRequestLog } from './request-log.js';
import { FakeSecureStorage, FakeSettings, FakeStorage, type SettingDeclaration } from './mock-stores.js';

/** What a manifest must declare for a member to be granted (host_api.dart HostGrant). */
export type HostGrant = 'always' | 'networkPermission' | 'secureStoragePermission' | 'accountCapability';

/** How a member exists in the sandbox (host_api.dart HostMemberKind). */
export type HostMemberKind = 'value' | 'constructor' | 'async' | 'notify';

export interface HostApiMember {
  readonly name: string;
  readonly kind: HostMemberKind;
  readonly since: string;
  readonly grant: HostGrant;
}

/** The app's host API member table (1.0 members plus those added since, each with its `since`), in the app's order (host_api.dart `hostApiMembers`). */
export const HOST_API_MEMBERS: readonly HostApiMember[] = [
  { name: 'apiVersion', kind: 'value', since: '1.0', grant: 'always' },
  { name: 'PluginError', kind: 'constructor', since: '1.0', grant: 'always' },
  { name: 'log.debug', kind: 'notify', since: '1.0', grant: 'always' },
  { name: 'log.info', kind: 'notify', since: '1.0', grant: 'always' },
  { name: 'log.warn', kind: 'notify', since: '1.0', grant: 'always' },
  { name: 'log.error', kind: 'notify', since: '1.0', grant: 'always' },
  { name: 'fetch', kind: 'async', since: '1.0', grant: 'networkPermission' },
  { name: 'storage.get', kind: 'async', since: '1.0', grant: 'always' },
  { name: 'storage.set', kind: 'async', since: '1.0', grant: 'always' },
  { name: 'storage.remove', kind: 'async', since: '1.0', grant: 'always' },
  { name: 'storage.keys', kind: 'async', since: '1.0', grant: 'always' },
  { name: 'secureStorage.get', kind: 'async', since: '1.0', grant: 'secureStoragePermission' },
  { name: 'secureStorage.set', kind: 'async', since: '1.0', grant: 'secureStoragePermission' },
  { name: 'secureStorage.remove', kind: 'async', since: '1.0', grant: 'secureStoragePermission' },
  { name: 'auth.openSignIn', kind: 'async', since: '1.0', grant: 'accountCapability' },
  { name: 'auth.callbackUrl', kind: 'value', since: '1.0', grant: 'accountCapability' },
  { name: 'settings.get', kind: 'async', since: '1.0', grant: 'always' },
  { name: 'settings.all', kind: 'async', since: '1.0', grant: 'always' },
  { name: 'settings.secret', kind: 'async', since: '1.1', grant: 'always' },
  { name: 'crypto.randomBytes', kind: 'async', since: '1.0', grant: 'always' },
  { name: 'crypto.sha256', kind: 'async', since: '1.0', grant: 'always' },
];

/** The manifest facts the grant depends on. */
export interface GrantFacts {
  /** `apiVersion` as written (`1.0`). */
  readonly apiVersion: string;
  readonly capabilities: readonly string[];
  /** `permissions.network`. */
  readonly network: readonly string[];
  /** `permissions.secureStorage`. */
  readonly secureStorage: boolean;
}

/** The `auth-required` reason of a `host.auth.openSignIn` made during `acquire` (sign_in_service.dart). */
export const SIGN_IN_DURING_ACQUIRE = 'sign-in-during-acquire';

/** A manifest the host refuses to run: its API is not this host's (section 1 of the host API document). */
export class IncompatibleApiError extends Error {
  override readonly name = 'IncompatibleApiError';
}

function grants(grant: HostGrant, facts: GrantFacts): boolean {
  switch (grant) {
    case 'always':
      return true;
    case 'networkPermission':
      return facts.network.length > 0;
    case 'secureStoragePermission':
      return facts.secureStorage;
    case 'accountCapability':
      return facts.capabilities.includes('account');
    default:
      return false;
  }
}

/**
 * The members the app grants a plugin with these facts, in table order (HostApiSurface.grant). Throws
 * IncompatibleApiError when the declared API is not supported by the host (API 1.0).
 */
export function grantHostMembers(facts: GrantFacts, hostApi: string = formatApiVersion(HOST_API)): HostApiMember[] {
  const declared = parseApiVersion(facts.apiVersion);
  if (declared === undefined) throw new IncompatibleApiError(`"${facts.apiVersion}" is not an API version`);
  const host = parseApiVersion(hostApi);
  if (host === undefined) throw new IncompatibleApiError(`"${hostApi}" is not an API version`);
  const compatible = checkApiCompatibility(declared, host);
  if (!compatible.ok) throw new IncompatibleApiError(compatible.error.detail ?? compatible.error.code);
  return HOST_API_MEMBERS.filter((m) => {
    const since = parseApiVersion(m.since) as NonNullable<typeof declared>;
    return since.major === declared.major && declared.minor >= since.minor && grants(m.grant, facts);
  });
}

/** The sign-in callback address of a plugin in a build flavour (sign_in_callback.dart). */
export function signInCallbackUrl(pluginId: string, flavour: 'store' | 'open'): string {
  return `${flavour === 'store' ? 'golpo-plugin' : 'golpo-open-plugin'}://callback/${pluginId}`;
}

/** A manifest as its JSON (what `manifest.json` holds); only the members the host uses are read. */
export interface ManifestJson {
  readonly id?: string;
  readonly apiVersion?: string;
  readonly capabilities?: readonly string[];
  readonly permissions?: { readonly network?: readonly string[]; readonly secureStorage?: boolean };
  readonly settings?: readonly SettingDeclaration[];
}

export interface MockHostOptions {
  /** The plugin's manifest: a validated PluginManifest, or the manifest's JSON. */
  readonly manifest: PluginManifest | ManifestJson;
  /**
   * The API the mock host supports (default: the SDK's `HOST_API`, 1.3). Pass `'1.1'` to test what a plugin that
   * declares 1.2 meets on an app that supports only 1.1: no host at all (`IncompatibleApiError`).
   */
  readonly hostApi?: string;
  /** The clock (default: a new MockClock at 2026-01-01T00:00:00Z; pass `systemClock` for real time). */
  readonly clock?: Clock;
  /** `host.fetch` fixtures: a directory (record mode writes there) or fixtures given directly. */
  readonly fixturesDir?: string;
  readonly fixtures?: readonly Fixture[];
  /** Record mode (mock-fetch.ts). */
  readonly record?: RecordOptions;
  /** Live mode (mock-fetch.ts): requests go to a real service through this transport. */
  readonly live?: LiveTransport;
  /** The app version in the default User-Agent. */
  readonly appVersion?: string;
  /** Secrets to keep out of logs, diagnostics and recordings. */
  readonly secrets?: readonly string[];
  /** The user's setting values. */
  readonly settings?: Readonly<Record<string, unknown>>;
  /** The flavour whose `host.auth.callbackUrl` the plugin sees (default `store`). */
  readonly flavour?: 'store' | 'open';
  /** Answers `host.auth.openSignIn`; without it the call rejects as "no sheet". Never asked during `acquire`: the app refuses that. */
  readonly openSignIn?: (args: readonly unknown[]) => unknown;
  /**
   * Where `host.crypto.randomBytes` takes its bytes (default: Node's secure generator). Pass a seeded source to make
   * a test deterministic; it must return exactly the length asked for. The plugin can never reach it.
   */
  readonly randomBytes?: RandomBytesSource;
  /** Called with every kept log entry (secrets removed). */
  readonly onLog?: (entry: MockLogEntry) => void;
  readonly limits?: Limits;
}

/** One host call the plugin made, with its outcome. */
export interface HostCallRecord {
  readonly member: string;
  readonly args: readonly unknown[];
  readonly ok: boolean;
  /** The result, or the error the plugin's promise rejected with. */
  readonly value: unknown;
  /** The clock's time when it was answered. */
  readonly time: number;
}

function jsonValue(v: JsonValue | unknown): unknown {
  if (v instanceof JsonFloat) return v.value;
  if (v instanceof Map) return Object.fromEntries([...v.entries()].map(([k, x]) => [k, jsonValue(x)]));
  if (Array.isArray(v)) return v.map(jsonValue);
  return v;
}

function isParsed(m: PluginManifest | ManifestJson): m is PluginManifest {
  return typeof (m as PluginManifest).apiVersion === 'object';
}

/** Whether a plugin declaring `apiVersion` may use the network permission `*` (as the app's `DomainAllowlist.fromManifest`). */
function anyHostAllowed(apiVersion: string): boolean {
  const v = parseApiVersion(apiVersion);
  return v !== undefined && anyHostSupported(v);
}

/** The `host` of one plugin in the harness. */
export class MockHost {
  readonly pluginId: string;
  /** `host.apiVersion`. */
  readonly apiVersion: string;
  /** Every granted member, in the app's table order (`apiVersion`, `PluginError`, `log.debug`, ...). */
  readonly members: readonly string[];
  readonly clock: Clock;
  /** `host.fetch`, when granted. */
  readonly fetch: MockFetch | undefined;
  readonly storage: FakeStorage;
  /** `host.secureStorage`, when granted. */
  readonly secureStorage: FakeSecureStorage | undefined;
  readonly settings: FakeSettings;
  /** `host.crypto` (every plugin). */
  readonly crypto: FakeCrypto;
  readonly log: MockLog;
  /**
   * The requests the plugin made, as the app's request log has them (one entry per `host.fetch`, redirect hop and
   * refused request; secrets removed; no durations): `host.requestLog.entries`. Empty without `permissions.network`.
   */
  readonly requestLog: MockRequestLog;
  /** Every host call, in order. */
  readonly calls: HostCallRecord[] = [];
  /** Every option label of the manifest's `enum` settings: the words a `preparing.provider` may be (API 1.2). */
  readonly enumOptionLabels: ReadonlySet<string>;
  private readonly asyncMembers: readonly string[];
  private readonly values: Readonly<Record<string, string>>;
  private readonly openSignIn: ((args: readonly unknown[]) => unknown) | undefined;

  constructor(options: MockHostOptions) {
    const limits = options.limits ?? getLimits();
    const m = options.manifest;
    const parsed = isParsed(m);
    const facts: GrantFacts = parsed
      ? {
          apiVersion: formatApiVersion(m.apiVersion),
          capabilities: m.capabilities,
          network: m.permissions.network,
          secureStorage: m.permissions.secureStorage,
        }
      : {
          apiVersion: m.apiVersion ?? formatApiVersion(HOST_API),
          capabilities: m.capabilities ?? [],
          network: m.permissions?.network ?? [],
          secureStorage: m.permissions?.secureStorage === true,
        };
    const granted = grantHostMembers(facts, options.hostApi);
    this.pluginId = m.id ?? 'org.example.plugin';
    this.apiVersion = facts.apiVersion;
    this.members = granted.map((g) => g.name);
    this.asyncMembers = granted.filter((g) => g.kind === 'async').map((g) => g.name);
    this.values = this.members.includes('auth.callbackUrl')
      ? { 'auth.callbackUrl': signInCallbackUrl(this.pluginId, options.flavour ?? 'store') }
      : {};
    this.clock = options.clock ?? new MockClock();
    this.openSignIn = options.openSignIn;
    this.log = new MockLog({
      clock: this.clock,
      limits,
      ...(options.secrets === undefined ? {} : { secrets: options.secrets }),
      ...(options.onLog === undefined ? {} : { onEntry: options.onLog }),
    });
    this.requestLog = new MockRequestLog({ clock: this.clock, redact: (text) => this.log.redactText(text) });
    this.fetch = this.members.includes('fetch')
      ? new MockFetch({
          allowlist: DomainAllowlist.parse(facts.network, anyHostAllowed(facts.apiVersion)),
          pluginId: this.pluginId,
          limits,
          requestLog: this.requestLog,
          ...(options.appVersion === undefined ? {} : { appVersion: options.appVersion }),
          ...(options.fixturesDir === undefined ? {} : { fixturesDir: options.fixturesDir }),
          ...(options.fixtures === undefined ? {} : { fixtures: options.fixtures }),
          ...(options.record === undefined ? {} : { record: options.record }),
          ...(options.live === undefined ? {} : { live: options.live }),
          ...(options.secrets === undefined ? {} : { secrets: options.secrets }),
        })
      : undefined;
    this.storage = new FakeStorage(limits);
    this.secureStorage = this.members.includes('secureStorage.get')
      ? new FakeSecureStorage({ limits, clock: this.clock, onSecret: (v) => this.log.addSecret(v) })
      : undefined;
    const declared: SettingDeclaration[] = parsed
      ? m.settings.map((s) => ({ key: s.key, type: s.type, default: jsonValue(s.default), options: s.options }))
      : [...(m.settings ?? [])];
    this.enumOptionLabels = new Set(
      declared.filter((s) => s.type === 'enum').flatMap((s) => (s.options ?? []).flatMap((o) => (o.label === undefined ? [] : [o.label]))),
    );
    // A secret value the test sets is registered with log redaction, as the app does before it hands one over.
    this.settings = new FakeSettings(declared, options.settings ?? {}, (v) => this.log.addSecret(v));
    this.crypto = new FakeCrypto({ limits, ...(options.randomBytes === undefined ? {} : { randomBytes: options.randomBytes }) });
  }

  /**
   * What the app keeps of a `preparing` detail this plugin gave on a still-preparing `getDownload` answer (API 1.2,
   * the app's rules in preparing.ts), and why the rest was dropped. Secrets registered with this host's log count.
   */
  judgePreparing(raw: unknown): PreparingVerdict {
    return judgePreparingDetail(raw, {
      apiVersion: this.apiVersion,
      enumOptionLabels: this.enumOptionLabels,
      redact: (text) => this.log.redactText(text),
    });
  }

  /** The engine options that install this host: members, values, API version, handlers and clock. */
  engineOptions(): Required<Pick<HarnessEngineOptions, 'hostMembers' | 'hostValues' | 'apiVersion' | 'onHostCall' | 'onLog' | 'onLogsDropped' | 'clock'>> {
    return {
      hostMembers: this.asyncMembers,
      hostValues: this.values,
      apiVersion: this.apiVersion,
      onHostCall: this.onHostCall,
      onLog: this.log.onLog,
      onLogsDropped: this.log.onLogsDropped,
      clock: this.clock,
    };
  }

  /** Loads `bundle` in the harness engine with this host. */
  load(bundle: string | Uint8Array, options: Omit<HarnessEngineOptions, keyof ReturnType<MockHost['engineOptions']>> = {}): Promise<HarnessEngine> {
    return HarnessEngine.load(bundle, { ...options, ...this.engineOptions() });
  }

  /** Throws when the plugin made a request no fixture answers (mock-fetch.ts UnmatchedRequestError). */
  assertNoUnmatched(): void {
    this.fetch?.assertNoUnmatched();
  }

  /**
   * `HarnessEngineOptions.onHostCall`: answers a granted member or rejects as the app does. `entryPoint` is the entry
   * point that made the call.
   */
  readonly onHostCall = async (member: string, args: readonly unknown[], entryPoint?: string): Promise<unknown> => {
    try {
      const value = await this.answer(member, args, entryPoint);
      this.calls.push({ member, args, ok: true, value, time: this.clock.now() });
      return value;
    } catch (e) {
      const error = e instanceof FetchFailure ? e.toRejection() : e;
      if (error instanceof HostCallRejection) this.calls.push({ member, args, ok: false, value: error.error, time: this.clock.now() });
      throw error;
    }
  };

  private answer(member: string, args: readonly unknown[], entryPoint: string | undefined): unknown {
    if (!this.asyncMembers.includes(member)) {
      throw new HostCallRejection({ code: 'plugin-fault', reason: 'unknown-member', message: 'the host member is not available' });
    }
    if (member === 'fetch') {
      this.noteCredentials(args);
      return (this.fetch as MockFetch).fetch(args);
    }
    if (member === 'auth.openSignIn') {
      if (entryPoint === 'acquire') {
        throw new HostCallRejection({
          code: 'auth-required',
          reason: SIGN_IN_DURING_ACQUIRE,
          message: 'sign-in is not possible while a credit is spent; let acquire fail with auth-required, and the app offers the sign-in',
        });
      }
      if (this.openSignIn !== undefined) return this.openSignIn(args);
      throw new HostCallRejection({ code: 'auth-required', reason: 'sign-in-unavailable', message: 'The sign-in sheet could not be shown' });
    }
    const handler =
      this.storage.handlers[member] ??
      this.secureStorage?.handlers[member] ??
      this.settings.handlers[member] ??
      this.crypto.handlers[member];
    if (handler === undefined) throw new Error(`no mock implementation of host.${member}`);
    return handler(args);
  }

  /** The app registers the Authorization and Cookie values a plugin sends, so its logs never show them. */
  private noteCredentials(args: readonly unknown[]): void {
    const options = args[1];
    if (typeof options !== 'object' || options === null) return;
    const headers = (options as { headers?: unknown }).headers;
    if (typeof headers !== 'object' || headers === null) return;
    for (const [name, value] of Object.entries(headers)) {
      const lower = name.toLowerCase();
      if (typeof value === 'string' && (lower === 'authorization' || lower === 'cookie')) this.log.addSecretHeader(lower, value);
    }
  }
}
