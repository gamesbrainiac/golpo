// The mock host enforces permissions like the app (task REF-113, spec
// plugin-sdk "Mock host enforces permissions like the app"): the grant table,
// host.fetch's network rules, host.storage, host.secureStorage and
// host.settings, all driven by the shared vectors that the app runs through
// its own code:
//
//   host-services.json  grantCases, storageCases, secureStorageCases,
//                       settingsCases, cryptoCases (app: golpo_plugin_host
//                       test/services/host_services_vectors_test.dart)
//   fetch-safety.json   every section, including addressCases through record
//                       mode's address vetting (app: golpo_plugin_host
//                       test/security/network_policy_test.dart)
//
// Every case of every section runs, and the counts run are asserted equal to
// the files' counts, so nothing is silently dropped. Then end-to-end tests run
// real bundles in the harness engine with the mock host.
import { describe, expect, it } from 'vitest';
import { classifyAddress, vetAddresses } from '../src/harness/address-policy.js';
import { MOCK_CLOCK_START_MS, MockClock, systemClock } from '../src/harness/clock.js';
import { type HarnessEngine, HostCallRejection, type HostCallError } from '../src/harness/engine.js';
import { type Fixture, parseFixtureFile } from '../src/harness/fixtures.js';
import { hostJsonText } from '../src/harness/host-json.js';
import { FetchFailure } from '../src/harness/mock-fetch.js';
import { grantHostMembers, IncompatibleApiError, MockHost, type ManifestJson, signInCallbackUrl } from '../src/harness/mock-host.js';
import { FakeSettings, FakeStorage } from '../src/harness/mock-stores.js';
import { vettedTransport } from '../src/harness/vetted-transport.js';
import { getLimits } from '../src/policy/limits.js';
import { casesOf, loadVectors, type VectorCase } from '../src/testing/vectors.js';

const limits = getLimits();

/** Tests registered per vector section (one per case), checked against the files' counts. */
const ran = new Map<string, number>();
function count(section: string): void {
  ran.set(section, (ran.get(section) ?? 0) + 1);
}

function fixtures(...list: unknown[]): Fixture[] {
  return parseFixtureFile(JSON.stringify({ format: 1, fixtures: list }), 'inline.json');
}

type Outcome = { ok: true; value: unknown } | { ok: false; error: HostCallError };

async function outcome(p: Promise<unknown>): Promise<Outcome> {
  try {
    return { ok: true, value: await p };
  } catch (e) {
    if (e instanceof HostCallRejection) return { ok: false, error: e.error };
    if (e instanceof FetchFailure) return { ok: false, error: e.toRejection().error };
    throw e;
  }
}

// =============================================================================================
// host-services.json

const services = loadVectors('host-services');
const world = services.header['world'] as { pluginId: string; otherPluginId: string };

/** Expands the README's `{"$repeat": unit, "count": n}` strings. */
function expand(v: unknown): unknown {
  if (Array.isArray(v)) return v.map(expand);
  if (typeof v === 'object' && v !== null) {
    const o = v as Record<string, unknown>;
    if (typeof o['$repeat'] === 'string' && typeof o['count'] === 'number') return o['$repeat'].repeat(o['count']);
    return Object.fromEntries(Object.entries(o).map(([k, x]) => [k, expand(x)]));
  }
  return v;
}

interface Step {
  call?: string;
  args?: unknown[];
  argsJson?: string;
  plugin?: 'other';
  expected?: { ok: boolean; result?: unknown; length?: number; byteLength?: number; code?: string; reason?: string; retryAfterSeconds?: number };
  usedBytes?: number;
  fill?: { member: string; keyPrefix: string; count: number; value: unknown };
  secureStore?: 'available' | 'locked' | 'unavailable';
}

/** The step's arguments as the engine hands them to the host: parsed from the sandbox's JSON text. */
function argsOf(step: Step): unknown[] {
  return JSON.parse(step.argsJson ?? JSON.stringify(expand(step.args))) as unknown[];
}

function checkOutcome(got: Outcome, expected: NonNullable<Step['expected']>, at: string): void {
  if (expected.ok) {
    expect(got.ok, `${at}: ${got.ok ? '' : JSON.stringify(got.error)}`).toBe(true);
    const value = got.ok ? JSON.parse(JSON.stringify(got.value) ?? 'null') : undefined; // what crosses the bridge
    if (expected.length !== undefined) expect((value as unknown[]).length, at).toBe(expected.length);
    else if (expected.byteLength !== undefined) {
      // Random bytes: canonical standard base64 of exactly that many.
      expect(typeof value, at).toBe('string');
      const bytes = Buffer.from(value as string, 'base64');
      expect(bytes.toString('base64'), `${at}: canonical base64`).toBe(value);
      expect(bytes.length, at).toBe(expected.byteLength);
    } else {
      expect(value, at).toEqual(expected.result);
      if (typeof expected.result === 'object' && expected.result !== null && !Array.isArray(expected.result)) {
        expect(Object.keys(value as object), `${at}: member order`).toEqual(Object.keys(expected.result));
      }
    }
  } else {
    expect(got.ok, `${at}: expected a refusal`).toBe(false);
    const error = got.ok ? undefined : got.error;
    expect({ code: error?.code, reason: error?.reason, retryAfterSeconds: error?.retryAfterSeconds }, at).toEqual({
      code: expected.code,
      reason: expected.reason,
      retryAfterSeconds: expected.retryAfterSeconds,
    });
  }
}

async function runSteps(steps: readonly Step[], hosts: { mine: MockHost; other: MockHost }): Promise<void> {
  for (const [i, step] of steps.entries()) {
    const host = step.plugin === 'other' ? hosts.other : hosts.mine;
    const at = `step ${i}`;
    if (step.usedBytes !== undefined) {
      expect(host.storage.usedBytes(), at).toBe(step.usedBytes);
    } else if (step.fill !== undefined) {
      const { member, keyPrefix, count: n, value } = step.fill;
      for (let k = 0; k < n; k++) {
        const got = await outcome(host.onHostCall(member, [`${keyPrefix}${k}`, value]));
        expect(got.ok, `${at} fill ${k}`).toBe(true);
      }
    } else if (step.secureStore !== undefined) {
      host.secureStorage?.setState(step.secureStore);
    } else {
      const got = await outcome(host.onHostCall(step.call as string, argsOf(step)));
      checkOutcome(got, step.expected as NonNullable<Step['expected']>, `${at} ${step.call}`);
    }
  }
}

function hostFor(id: string, extra: Partial<ManifestJson> = {}, settings: Record<string, unknown> = {}): MockHost {
  return new MockHost({
    manifest: { id, apiVersion: '1.0', capabilities: ['search'], permissions: { network: [], secureStorage: true }, ...extra },
    settings,
  });
}

describe('host-services.json', () => {
  it('assumes the limits the SDK has', () => {
    expect(services.limits).toEqual({
      pluginStorageQuotaBytes: limits.storage.pluginStorageQuotaBytes,
      storageEntryOverheadBytes: limits.storage.storageEntryOverheadBytes,
      maxStorageKeyChars: limits.storage.maxStorageKeyChars,
      maxStorageEntries: limits.storage.maxStorageEntries,
      maxPluginValueDepth: limits.sandbox.maxPluginValueDepth,
      maxSecureStorageEntries: limits.secureStorage.maxSecureStorageEntries,
      maxSecureStorageValueBytes: limits.secureStorage.maxSecureStorageValueBytes,
      maxSecureStorageKeyChars: limits.secureStorage.maxSecureStorageKeyChars,
      secureStorageLockedRetryAfterSeconds: limits.secureStorage.secureStorageLockedRetryAfterSeconds,
      maxCryptoRandomBytes: limits.crypto.maxCryptoRandomBytes,
      maxCryptoHashInputBytes: limits.crypto.maxCryptoHashInputBytes,
    });
  });

  describe('grantCases: the granted members equal the app grant table', () => {
    for (const c of casesOf(services, 'grantCases')) {
      count('grantCases');
      it(c.name, () => {
        const manifest = c['manifest'] as { apiVersion: string; capabilities: string[]; network: string[]; secureStorage: boolean };
        const expected = c['expected'] as { ok: boolean; apiVersion?: string; members?: string[] };
        const json: ManifestJson = {
          id: world.pluginId,
          apiVersion: manifest.apiVersion,
          capabilities: manifest.capabilities,
          permissions: { network: manifest.network, secureStorage: manifest.secureStorage },
        };
        if (!expected.ok) {
          expect(() => grantHostMembers(manifest)).toThrow(IncompatibleApiError);
          expect(() => new MockHost({ manifest: json })).toThrow(IncompatibleApiError);
          return;
        }
        expect(grantHostMembers(manifest).map((m) => m.name)).toEqual(expected.members);
        const host = new MockHost({ manifest: json });
        expect(host.members).toEqual(expected.members);
        expect(host.apiVersion).toBe(expected.apiVersion);
        // What the engine installs: the async members in table order, and auth.callbackUrl as a value.
        const options = host.engineOptions();
        const asyncNames = (expected.members as string[]).filter((n) => !['apiVersion', 'PluginError', 'auth.callbackUrl'].includes(n) && !n.startsWith('log.'));
        expect(options.hostMembers).toEqual(asyncNames);
        expect(Object.keys(options.hostValues)).toEqual((expected.members as string[]).includes('auth.callbackUrl') ? ['auth.callbackUrl'] : []);
        expect(host.fetch === undefined).toBe(!(expected.members as string[]).includes('fetch'));
        expect(host.secureStorage === undefined).toBe(!(expected.members as string[]).includes('secureStorage.get'));
      });
    }
  });

  describe('storageCases', () => {
    for (const c of casesOf(services, 'storageCases')) {
      count('storageCases');
      it(c.name, async () => {
        await runSteps(c['steps'] as Step[], { mine: hostFor(world.pluginId), other: hostFor(world.otherPluginId) });
      });
    }
  });

  describe('secureStorageCases', () => {
    for (const c of casesOf(services, 'secureStorageCases')) {
      count('secureStorageCases');
      it(c.name, async () => {
        await runSteps(c['steps'] as Step[], { mine: hostFor(world.pluginId), other: hostFor(world.otherPluginId) });
      });
    }
  });

  describe('settingsCases', () => {
    for (const c of casesOf(services, 'settingsCases')) {
      count('settingsCases');
      it(c.name, async () => {
        const settings = c['settings'] as ManifestJson['settings'];
        const stored = c['stored'] as Record<string, unknown>;
        await runSteps(c['steps'] as Step[], {
          mine: hostFor(world.pluginId, { settings: settings ?? [] }, stored),
          other: hostFor(world.otherPluginId),
        });
      });
    }
  });
});

describe('host-services.json cryptoCases', () => {
  for (const c of casesOf(services, 'cryptoCases')) {
    count('cryptoCases');
    it(c.name, async () => {
      await runSteps(c['steps'] as Step[], { mine: hostFor(world.pluginId), other: hostFor(world.otherPluginId) });
    });
  }
});

// =============================================================================================
// fetch-safety.json through the mock host

const safety = loadVectors('fetch-safety');
const net = safety.header['world'] as {
  allowlist: string[];
  urlAllowlist: string[];
  appVersion: string;
  pluginId: string;
  defaultUserAgent: string;
  redirectUrl: string;
  headerRequest: { url: string; method: string; body: string };
  methodUrl: string;
  userAgentUrl: string;
};
const METHODS = ['DELETE', 'GET', 'HEAD', 'OPTIONS', 'PATCH', 'POST', 'PUT'];
const expectedOf = (c: VectorCase): { ok: boolean; code?: string; reason?: string; host?: string; header?: string; received?: string } =>
  c['expected'] as { ok: boolean; code?: string; reason?: string };

function netHost(allowlist: string[], list: unknown[] = []): MockHost {
  return new MockHost({
    manifest: { id: net.pluginId, apiVersion: '1.0', capabilities: ['search'], permissions: { network: allowlist, secureStorage: false } },
    fixtures: fixtures(...list),
    appVersion: net.appVersion,
  });
}

const answerAll = (url: string, response: Record<string, unknown>): unknown[] => METHODS.map((method) => ({ request: { method, url }, response }));

/** A refusal as code and reason; a request that got as far as asking for a fixture counts as allowed. */
async function verdict(host: MockHost, args: unknown[]): Promise<{ ok: true } | { ok: false; code: string | undefined; reason: string | undefined }> {
  const got = await outcome(host.onHostCall('fetch', args));
  if (got.ok || got.error.reason === 'no-fixture') return { ok: true };
  return { ok: false, code: got.error.code, reason: got.error.reason };
}

const sent = (host: MockHost): readonly { method: string; url: string; headers: Record<string, string>; body: string | undefined }[] => host.fetch?.requests ?? [];

describe('fetch-safety.json through the mock host', () => {
  describe('urlCases', () => {
    for (const c of casesOf(safety, 'urlCases')) {
      count('urlCases');
      it(c.name, async () => {
        const host = netHost(net.urlAllowlist);
        expect(await verdict(host, [c['url']])).toEqual(expectedOf(c));
        expect(sent(host)).toHaveLength(0);
      });
    }
  });

  describe('equivalentUrlCases', () => {
    for (const c of casesOf(safety, 'equivalentUrlCases')) {
      count('equivalentUrlCases');
      it(c.name, async () => {
        const host = netHost(net.urlAllowlist);
        expect(await verdict(host, [c['url']])).toEqual({ ok: true });
        expect(new URL(sent(host)[0]?.url ?? 'https://none/').hostname).toBe(expectedOf(c).host);
      });
    }
  });

  describe('redirectCases', () => {
    for (const c of casesOf(safety, 'redirectCases')) {
      count('redirectCases');
      it(c.name, async () => {
        const host = netHost(net.allowlist, answerAll(net.redirectUrl, { status: 302, headers: { location: c['location'] } }));
        const expected = expectedOf(c);
        const got = await verdict(host, [net.redirectUrl]);
        if (!expected.ok) {
          expect(got).toEqual({ ok: false, code: expected.code, reason: expected.reason });
          expect(sent(host)).toHaveLength(1);
        } else {
          expect(got).toEqual({ ok: true });
          const reached = (c['reaches'] as string | null) ?? new URL(net.redirectUrl).hostname;
          expect(new URL(sent(host)[1]?.url ?? 'https://none/').hostname).toBe(reached);
        }
      });
    }
  });

  describe('redirectChainCases: hop limit, https, allowlist per hop, method and body rules, credentials across hosts', () => {
    for (const c of casesOf(safety, 'redirectChainCases')) {
      count('redirectChainCases');
      it(c.name, async () => {
        const request = c['request'] as { url: string; method?: string; headers?: Record<string, string>; body?: string };
        const server = c['server'] as { url: string; status: number; location?: string; body?: string }[];
        const list = server.flatMap((hop) =>
          answerAll(hop.url, { status: hop.status, ...(hop.location === undefined ? {} : { headers: { location: hop.location } }), body: hop.body ?? '' }),
        );
        const host = netHost(net.allowlist, list);
        const options: Record<string, unknown> = {};
        if (request.method !== undefined) options['method'] = request.method;
        if (request.headers !== undefined) options['headers'] = request.headers;
        if (request.body !== undefined) options['body'] = request.body;
        const expected = expectedOf(c);
        const got = await verdict(host, [request.url, options]);
        expect(got).toEqual(expected.ok ? { ok: true } : { ok: false, code: expected.code, reason: expected.reason });
        expect(host.fetch?.unmatched).toEqual([]);
        const received = c['received'] as { url: string; method: string; body?: string; headers?: Record<string, string | null> }[];
        expect(sent(host).length, 'consumed fixtures').toBe(received.length);
        received.forEach((want, i) => {
          const hop = sent(host)[i];
          expect(hop?.url, `hop ${i}`).toBe(want.url);
          expect(hop?.method, `hop ${i}`).toBe(want.method);
          if (want.body !== undefined) expect(hop?.body ?? '', `hop ${i} body`).toBe(want.body);
          for (const [name, value] of Object.entries(want.headers ?? {})) expect(hop?.headers[name] ?? null, `hop ${i} ${name}`).toBe(value);
        });
      });
    }
  });

  describe('headerCases', () => {
    const { url, method, body } = net.headerRequest;
    for (const c of casesOf(safety, 'headerCases')) {
      count('headerCases');
      it(c.name, async () => {
        const host = netHost(net.allowlist, [{ request: { method, url }, response: { status: 200 } }]);
        const headers = c['headers'] as Record<string, string>;
        const expected = expectedOf(c);
        const got = await verdict(host, [url, { method, body, headers }]);
        if (!expected.ok) {
          expect(got).toEqual({ ok: false, code: expected.code, reason: expected.reason });
          expect(sent(host)).toHaveLength(0);
          return;
        }
        expect(got).toEqual({ ok: true });
        const given = Object.entries(headers).find(([name]) => name.toLowerCase() === expected.header)?.[1];
        const value = sent(host)[0]?.headers[expected.header as string];
        if (expected.received === 'sent') expect(value).toBe(given?.trim());
        else expect(value).not.toBe(given);
      });
    }
  });

  describe('methodCases', () => {
    for (const c of casesOf(safety, 'methodCases')) {
      count('methodCases');
      it(c.name, async () => {
        const host = netHost(net.allowlist, answerAll(net.methodUrl, { status: 200 }));
        const expected = expectedOf(c);
        const got = await verdict(host, [net.methodUrl, { method: c['method'] }]);
        if (!expected.ok) expect(got).toEqual({ ok: false, code: expected.code, reason: expected.reason });
        else expect(sent(host).map((r) => r.method)).toEqual([expected.received]);
      });
    }
  });

  describe('userAgentCases', () => {
    for (const c of casesOf(safety, 'userAgentCases')) {
      count('userAgentCases');
      it(c.name, async () => {
        const host = netHost(net.allowlist, answerAll(net.userAgentUrl, { status: 200 }));
        const ua = c['userAgent'] as string | null;
        await host.onHostCall('fetch', [net.userAgentUrl, ua === null ? {} : { headers: { 'User-Agent': ua } }]);
        expect(sent(host)[0]?.headers['user-agent']).toBe(expectedOf(c).received === 'sent' ? ua : net.defaultUserAgent);
      });
    }
  });

  describe('addressCases: record mode vets every resolved address before it connects', () => {
    for (const c of casesOf(safety, 'addressCases')) {
      count('addressCases');
      it(c.name, async () => {
        const addresses = c['addresses'] as string[];
        const expected = expectedOf(c);
        const refusal = vetAddresses(addresses);
        expect(refusal === undefined ? { ok: true } : { ok: false, code: 'network', reason: refusal }).toEqual(expected);
        if (!expected.ok) {
          // Through the real record-mode transport, with the case's DNS answer: refused, and no socket was opened.
          const transport = vettedTransport({
            resolve: (name) => {
              expect(name).toBe('api.example.org');
              return Promise.resolve(addresses.map((address) => ({ address, family: address.includes(':') ? 6 : 4 })));
            },
          });
          const e = await transport({ method: 'GET', url: 'https://api.example.org/', headers: {}, body: undefined }, { maxBytes: 1024, deadlineMs: 5000 }).then(
            () => undefined,
            (x: unknown) => x,
          );
          expect(e).toBeInstanceOf(FetchFailure);
          expect({ code: (e as FetchFailure).code, reason: (e as FetchFailure).reason }).toEqual({ code: expected.code, reason: expected.reason });
        }
      });
    }
  });
});

describe('record mode transport', () => {
  const lim = { maxBytes: 1024, deadlineMs: 5000 };
  const failure = (p: Promise<unknown>): Promise<unknown> => p.then(() => undefined, (e: unknown) => e);

  it('refuses plain http and maps a failed lookup to dns-failed, connecting nothing', async () => {
    const plain = await failure(vettedTransport({ resolve: () => Promise.reject(new Error('never asked')) })({ method: 'GET', url: 'http://example.org/', headers: {}, body: undefined }, lim));
    expect(plain).toMatchObject({ code: 'network', reason: 'insecure-scheme' });
    const notFound = Object.assign(new Error('getaddrinfo ENOTFOUND'), { code: 'ENOTFOUND' });
    const dns = await failure(vettedTransport({ resolve: () => Promise.reject(notFound) })({ method: 'GET', url: 'https://example.org/', headers: {}, body: undefined }, lim));
    expect(dns).toMatchObject({ code: 'network', reason: 'dns-failed' });
  });

  it('refuses a name that resolves to loopback (the default record transport is this one)', async () => {
    const e = await failure(
      vettedTransport({ resolve: () => Promise.resolve([{ address: '127.0.0.1', family: 4 }]) })({ method: 'GET', url: 'https://example.org/', headers: {}, body: undefined }, lim),
    );
    expect(e).toMatchObject({ code: 'network', reason: 'address-not-allowed' });
  });
});

describe('address classification details', () => {
  it('reads addresses as the app does: strict text, brackets and zones', () => {
    expect(classifyAddress('[::1]')).toBe('loopback');
    expect(classifyAddress('fe80::1%en0')).toBe('linkLocal');
    expect(classifyAddress('127.0.0.1%en0')).toBe('reserved');
    expect(classifyAddress('127.1')).toBe('reserved');
    expect(classifyAddress('0x7f.0.0.1')).toBe('reserved');
    expect(classifyAddress('example.org')).toBe('reserved');
    expect(classifyAddress('1:2:3:4:5:6:7:8:9')).toBe('reserved');
    expect(classifyAddress('3fff::1')).toBe('documentation');
    expect(classifyAddress('2001:2::1')).toBe('benchmarking');
    expect(classifyAddress('2001:10::1')).toBe('reserved');
    expect(classifyAddress('2606:4700::1111')).toBe('public');
  });
});

describe('vector sections', () => {
  it('every case of every section of both files has its test (nothing silently dropped)', () => {
    const expected: Record<string, number> = {};
    for (const section of Object.keys(services.sections)) expected[section] = casesOf(services, section).length;
    for (const section of Object.keys(safety.sections)) expected[section] = casesOf(safety, section).length;
    expect(Object.fromEntries(ran)).toEqual(expected);
  });

  it('every section of both files is consumed by this test', () => {
    expect(Object.keys(services.sections).sort()).toEqual(['cryptoCases', 'grantCases', 'secureStorageCases', 'settingsCases', 'storageCases']);
    expect(Object.keys(safety.sections).sort()).toEqual([
      'addressCases',
      'equivalentUrlCases',
      'headerCases',
      'methodCases',
      'redirectCases',
      'redirectChainCases',
      'urlCases',
      'userAgentCases',
    ]);
  });
});

// =============================================================================================
// The mock's own pieces

describe('host JSON accounting', () => {
  it('writes numbers as the app writes them back', () => {
    expect(hostJsonText(JSON.parse('100000000000000000000'))).toBe('100000000000000000000.0');
    expect(hostJsonText(2 ** 63 - 1024)).toBe('9223372036854775000');
    expect(hostJsonText(2 ** 63)).toBe('9223372036854776000.0');
    expect(hostJsonText(-(2 ** 63))).toBe('-9223372036854776000.0');
    expect(hostJsonText(-0)).toBe('0');
    expect(hostJsonText(1e21)).toBe('1e+21');
    expect(hostJsonText({ a: ['\u0001', 1.5] })).toBe('{"a":["\\u0001",1.5]}');
    expect(() => hostJsonText(undefined)).toThrow(TypeError);
  });

  it('a seeded store follows the plugin rules; snapshots are copies', () => {
    const s = new FakeStorage();
    s.seed({ b: { n: 1 }, a: [1] });
    const snap = s.snapshot();
    expect(Object.keys(snap)).toEqual(['a', 'b']);
    (snap['b'] as { n: number }).n = 2;
    expect(s.get('b')).toEqual({ n: 1 });
    expect(() => s.seed({ '': 1 })).toThrow(HostCallRejection);
    s.clear();
    expect(s.usedBytes()).toBe(0);
  });

  it('settings take user values that fit and ignore the rest', () => {
    const s = new FakeSettings([{ key: 'n', type: 'integer', default: 1 }], { n: 2 });
    expect(s.get('n')).toBe(2);
    s.setValue('n', 2.5);
    expect(s.all()).toEqual({ n: 1 });
    s.clearValue();
    expect(s.get('n')).toBe(1);
  });
});

describe('the clock', () => {
  it('stands still until moved', () => {
    const clock = new MockClock();
    expect(clock.now()).toBe(MOCK_CLOCK_START_MS);
    clock.advance(1500);
    expect(clock.iso()).toBe('2026-01-01T00:00:01.500Z');
    clock.set('2027-06-01T12:00:00Z');
    expect(clock.now()).toBe(Date.UTC(2027, 5, 1, 12));
    expect(() => clock.advance(-1)).toThrow(RangeError);
    expect(() => clock.set('not a date')).toThrow(RangeError);
    expect(Math.abs(systemClock.now() - Date.now())).toBeLessThan(1000);
  });

  it('a secure store locked until a time opens when the clock reaches it', async () => {
    const clock = new MockClock();
    const host = new MockHost({ manifest: { id: 'org.example.alpha', permissions: { secureStorage: true } }, clock });
    host.secureStorage?.lockUntil(clock.now() + 60_000);
    const locked = await outcome(host.onHostCall('secureStorage.get', ['token']));
    expect(locked).toEqual({ ok: false, error: expect.objectContaining({ code: 'rate-limited', reason: 'secure-storage-locked', retryAfterSeconds: 60 }) });
    clock.advance(59_999);
    expect(host.secureStorage?.currentState()).toBe('locked');
    clock.advance(1);
    expect(await outcome(host.onHostCall('secureStorage.get', ['token']))).toEqual({ ok: true, value: null });
  });
});

describe('the dispatcher', () => {
  it('refuses a member that was not granted as the app router does', async () => {
    const host = new MockHost({ manifest: { id: 'org.example.alpha' } });
    for (const member of ['fetch', 'secureStorage.get', 'auth.openSignIn', 'storage.clear', 'log.info']) {
      expect(await outcome(host.onHostCall(member, []))).toEqual({
        ok: false,
        error: { code: 'plugin-fault', reason: 'unknown-member', message: 'the host member is not available' },
      });
    }
    expect(host.calls.map((c) => c.member)).toEqual(['fetch', 'secureStorage.get', 'auth.openSignIn', 'storage.clear', 'log.info']);
  });

  it('has no sign-in sheet unless the test supplies one', async () => {
    const host = new MockHost({ manifest: { id: 'org.example.store', capabilities: ['account'] }, flavour: 'open' });
    expect(host.engineOptions().hostValues).toEqual({ 'auth.callbackUrl': 'golpo-open-plugin://callback/org.example.store' });
    expect(await outcome(host.onHostCall('auth.openSignIn', [{ url: 'https://login.example.org/' }]))).toEqual({
      ok: false,
      error: expect.objectContaining({ code: 'auth-required', reason: 'sign-in-unavailable' }),
    });
    const answered = new MockHost({ manifest: { id: 'org.example.store', capabilities: ['account'] }, openSignIn: () => ({ callbackUrl: 'x', cookies: [] }) });
    expect(await answered.onHostCall('auth.openSignIn', [{}])).toEqual({ callbackUrl: 'x', cookies: [] });
    expect(signInCallbackUrl('a.b', 'store')).toBe('golpo-plugin://callback/a.b');
  });

  it('opens no sheet while acquire runs, whatever the test supplies', async () => {
    let asked = 0;
    const host = new MockHost({
      manifest: { id: 'org.example.store', capabilities: ['account'] },
      openSignIn: () => {
        asked++;
        return { callbackUrl: 'x', cookies: [] };
      },
    });
    const engine = await host.load(
      `async function open() { return host.auth.openSignIn({ url: 'https://login.example.org/' }); }
       async function signIn() { await open(); }
       async function acquire() {
         try { await open(); } catch (e) { return [e instanceof host.PluginError, e.code, e.reason]; }
         return 'opened';
       }`,
      { entryPoints: ['signIn', 'acquire'] },
    );
    try {
      expect(await engine.call('acquire')).toEqual([true, 'auth-required', 'sign-in-during-acquire']);
      expect(asked).toBe(0);
      await engine.call('signIn');
      expect(asked).toBe(1);
      expect(await engine.call('acquire')).toEqual([true, 'auth-required', 'sign-in-during-acquire']);
      expect(asked).toBe(1);
    } finally {
      await engine.dispose();
    }
  });

  it('two mock hosts never share state', async () => {
    const a = new MockHost({ manifest: { id: 'org.example.alpha' } });
    const b = new MockHost({ manifest: { id: 'org.example.alpha' } });
    await a.onHostCall('storage.set', ['k', 1]);
    expect(await b.onHostCall('storage.get', ['k'])).toBeNull();
  });

  it('refuses a response head over fetchMaxResponseHeaderBytes on any hop', async () => {
    const big = 'x'.repeat(limits.fetch.fetchMaxResponseHeaderBytes);
    const host = netHost(['example.org'], [{ request: { method: 'GET', url: 'https://example.org/h' }, response: { status: 200, headers: { 'X-Big': big } } }]);
    expect(await verdict(host, ['https://example.org/h'])).toEqual({ ok: false, code: 'network', reason: 'response-too-large' });
    const fits = netHost(['example.org'], [{ request: { method: 'GET', url: 'https://example.org/h' }, response: { status: 200, headers: { 'X-Big': big.substring(5) } } }]);
    expect(await verdict(fits, ['https://example.org/h'])).toEqual({ ok: true });
  });
});

// =============================================================================================
// End to end: real bundles in the harness engine with the mock host.

async function withPlugin<T>(host: MockHost, bundle: string, entryPoints: string[], run: (engine: HarnessEngine) => Promise<T>): Promise<T> {
  const engine = await host.load(bundle, { entryPoints });
  try {
    return await run(engine);
  } finally {
    await engine.dispose();
  }
}

const catching = (body: string): string =>
  `try { ${body} } catch (e) { return { code: e.code, reason: e.reason, retryAfterSeconds: e.retryAfterSeconds === undefined ? null : e.retryAfterSeconds }; }`;

describe('end to end in the harness engine', () => {
  it('installs exactly the granted members', async () => {
    const probe = `async function search() {
      return {
        apiVersion: host.apiVersion,
        fetch: typeof host.fetch,
        storage: typeof host.storage.get,
        secureStorage: typeof host.secureStorage,
        auth: typeof host.auth,
        settings: typeof host.settings.all,
        log: typeof host.log.info,
      };
    }`;
    const bare = new MockHost({ manifest: { id: 'org.example.alpha', capabilities: ['search'], permissions: { network: [], secureStorage: false } } });
    await withPlugin(bare, probe, ['search'], async (engine) => {
      expect(await engine.call('search')).toEqual({
        apiVersion: '1.4',
        fetch: 'undefined',
        storage: 'function',
        secureStorage: 'undefined',
        auth: 'undefined',
        settings: 'function',
        log: 'function',
      });
    });
    const full = new MockHost({ manifest: { id: 'org.example.alpha', capabilities: ['account'], permissions: { network: ['example.org'], secureStorage: true } } });
    await withPlugin(full, `${probe}\nasync function cb() { return host.auth.callbackUrl; }`, ['search', 'cb'], async (engine) => {
      expect(await engine.call('search')).toMatchObject({ fetch: 'function', secureStorage: 'object', auth: 'object' });
      expect(await engine.call('cb')).toBe('golpo-plugin://callback/org.example.alpha');
    });
  });

  it('storage round trip and the quota error', async () => {
    const host = new MockHost({ manifest: { id: 'org.example.alpha' } });
    const bundle = `
      async function save() { await host.storage.set('n', { count: 3, list: ['a'] }); return host.storage.get('n'); }
      async function keys() { return host.storage.keys(); }
      async function big() { ${catching("await host.storage.set('big', 'x'.repeat(1024 * 1024 + 1)); return 'stored';")} }`;
    await withPlugin(host, bundle, ['save', 'keys', 'big'], async (engine) => {
      expect(await engine.call('save')).toEqual({ count: 3, list: ['a'] });
      expect(await engine.call('big')).toEqual({ code: 'plugin-fault', reason: 'storage-quota', retryAfterSeconds: null });
      expect(await engine.call('keys')).toEqual(['n']);
    });
    expect(host.storage.snapshot()).toEqual({ n: { count: 3, list: ['a'] } });
    expect(host.storage.usedBytes()).toBe(1 + '{"count":3,"list":["a"]}'.length + 64);
  });

  it('an undeclared setting is null and all() lists the declared ones', async () => {
    const host = new MockHost({
      manifest: { id: 'org.example.alpha', settings: [{ key: 'region', type: 'string', default: 'us' }] },
      settings: { region: 'uk', other: 'x' },
    });
    const bundle = `async function search() { return [await host.settings.get('nope'), await host.settings.get('region'), await host.settings.all()]; }`;
    await withPlugin(host, bundle, ['search'], async (engine) => {
      expect(await engine.call('search')).toEqual([null, 'uk', { region: 'uk' }]);
    });
  });

  it('an off-allowlist fetch is refused before any fixture or connection', async () => {
    const host = netHost(['example.org']);
    const bundle = `async function search() { ${catching("await host.fetch('https://other.example/'); return 'fetched';")} }`;
    await withPlugin(host, bundle, ['search'], async (engine) => {
      expect(await engine.call('search')).toEqual({ code: 'network', reason: 'domain-not-allowed', retryAfterSeconds: null });
    });
    expect(sent(host)).toEqual([]);
    expect(host.calls).toEqual([expect.objectContaining({ member: 'fetch', ok: false })]);
  });

  it('a redirect to another host keeps only the safe headers, and the log never shows the credentials', async () => {
    const host = netHost(
      ['example.org', 'cdn.example.org'],
      [
        { request: { method: 'GET', url: 'https://example.org/a' }, response: { status: 302, headers: { Location: 'https://cdn.example.org/b' } } },
        { request: { method: 'GET', url: 'https://cdn.example.org/b' }, response: { status: 200, body: 'done' } },
      ],
    );
    const bundle = `async function search() {
      const token = 'Bearer s3cr3t-token-value';
      const res = await host.fetch('https://example.org/a', { headers: { Authorization: token, Cookie: 'sid=cookie-secret-1', 'X-Api-Key': 'api-key-secret-1', Accept: 'text/plain' } });
      host.log.info('sent ' + token + ' and sid=cookie-secret-1', { auth: token });
      return { status: res.status, url: res.url, body: res.body };
    }`;
    await withPlugin(host, bundle, ['search'], async (engine) => {
      expect(await engine.call('search')).toEqual({ status: 200, url: 'https://cdn.example.org/b', body: 'done' });
    });
    const [first, second] = sent(host);
    expect(first?.headers).toMatchObject({ authorization: 'Bearer s3cr3t-token-value', cookie: 'sid=cookie-secret-1', 'x-api-key': 'api-key-secret-1', accept: 'text/plain' });
    expect(second?.headers['authorization']).toBeUndefined();
    expect(second?.headers['cookie']).toBeUndefined();
    expect(second?.headers['x-api-key']).toBeUndefined();
    expect(second?.headers['accept']).toBe('text/plain');
    const [entry] = host.log.entries;
    expect(entry?.message).toBe('sent [REDACTED] and [REDACTED]');
    expect(entry?.fields).toEqual({ auth: '[REDACTED]' });
  });

  it('secure storage is absent without the permission, and its values are kept out of logs with it', async () => {
    const without = new MockHost({ manifest: { id: 'org.example.alpha', permissions: { secureStorage: false } } });
    const probe = `async function search() { host.log.info('host.secureStorage=' + typeof host.secureStorage); return null; }`;
    await withPlugin(without, probe, ['search'], async (engine) => {
      await engine.call('search');
    });
    expect(without.log.lines()).toEqual(['[info] host.secureStorage=undefined']);

    const withIt = new MockHost({ manifest: { id: 'org.example.alpha', permissions: { secureStorage: true } } });
    const bundle = `async function search() {
      await host.secureStorage.set('token', 'refresh-token-123456');
      host.log.warn('token is ' + (await host.secureStorage.get('token')));
      return host.secureStorage.get('token');
    }`;
    await withPlugin(withIt, bundle, ['search'], async (engine) => {
      expect(await engine.call('search')).toBe('refresh-token-123456');
    });
    expect(withIt.log.lines()).toEqual(['[warn] token is [REDACTED]']);
    expect(withIt.secureStorage?.snapshot()).toEqual({ token: 'refresh-token-123456' });
  });

  it("the clock drives the plugin's Date: a ten-minute cache expires when the test moves the clock", async () => {
    const clock = new MockClock('2026-03-01T09:00:00Z');
    const host = new MockHost({
      manifest: { id: 'org.example.alpha', permissions: { network: ['example.org'] } },
      clock,
      fixtures: fixtures(
        { request: { method: 'GET', url: 'https://example.org/v' }, response: { status: 200, body: 'first' } },
        { request: { method: 'GET', url: 'https://example.org/v' }, response: { status: 200, body: 'second' } },
      ),
    });
    const bundle = `
      async function search() {
        const cached = await host.storage.get('cache');
        if (cached !== null && Date.now() - cached.at < 10 * 60 * 1000) return { body: cached.body, at: new Date(cached.at).toISOString(), cached: true };
        const res = await host.fetch('https://example.org/v');
        await host.storage.set('cache', { at: Date.now(), body: res.body });
        return { body: res.body, at: new Date().toISOString(), cached: false };
      }`;
    await withPlugin(host, bundle, ['search'], async (engine) => {
      expect(await engine.call('search')).toEqual({ body: 'first', at: '2026-03-01T09:00:00.000Z', cached: false });
      clock.advance(10 * 60 * 1000 - 1);
      expect(await engine.call('search')).toEqual({ body: 'first', at: '2026-03-01T09:00:00.000Z', cached: true });
      clock.advance(1);
      expect(await engine.call('search')).toEqual({ body: 'second', at: '2026-03-01T09:10:00.000Z', cached: false });
    });
    expect(sent(host)).toHaveLength(2);
    expect(host.calls.map((c) => c.time)).toContain(Date.parse('2026-03-01T09:10:00Z'));
  });

  it('log entries follow the app: JSON messages, dropped fields, truncation, at most 200 per call, clock time stamps', async () => {
    const clock = new MockClock();
    const host = new MockHost({ manifest: { id: 'org.example.alpha' }, clock });
    const bundle = `async function search() {
      host.log.debug({ a: 1 });
      host.log.info('with fields', 'not an object');
      host.log.error('x'.repeat(2500));
      host.log.info();
      for (let i = 0; i < 205; i++) host.log.info('n' + i);
      return null;
    }`;
    await withPlugin(host, bundle, ['search'], async (engine) => {
      await engine.call('search');
    });
    const entries = host.log.entries;
    expect(entries[0]).toMatchObject({ level: 'debug', message: '{"a":1}', time: MOCK_CLOCK_START_MS, fromHost: false });
    expect(entries[1]?.message).toBe('with fields [fields omitted]');
    expect(entries[2]?.message).toHaveLength(limits.logs.maxLogMessageChars);
    expect(entries[2]?.message.endsWith('…')).toBe(true);
    expect(entries[3]?.message).toBe('');
    expect(entries.filter((e) => !e.fromHost)).toHaveLength(limits.logs.maxLogEntriesPerCall);
    expect(entries.at(-1)).toMatchObject({ level: 'warn', fromHost: true, message: '9 log entries were dropped (at most 200 per call)' });
  });
});
