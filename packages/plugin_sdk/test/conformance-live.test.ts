// Live mode of the harness (REF-514): the configuration file's refusals, the transport's name mapping and that
// the app's request rules still run before any live transport does. The run against the real mock store is
// `make mock-store-conformance`; nothing here opens a socket.
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { liveTransport, MockFetch, parseLiveConfig, type HopResponse } from '../src/harness/index.js';

const CERT = '-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n';

function project(ca: string, hosts: unknown): string {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-live-'));
  writeFileSync(join(dir, 'ca.pem'), ca);
  const file = join(dir, 'live.json');
  writeFileSync(file, JSON.stringify({ format: 1, ca: 'ca.pem', hosts, signIn: { username: 'u', password: 'p' } }));
  return file;
}
const parse = (file: string) => parseLiveConfig(readFileSync(file, 'utf8'), file);

describe('live configuration', () => {
  it('reads a loopback mapping, the CA text and the sign-in account', () => {
    const file = project(CERT, { 'Mock-Store.golpo.test': '127.0.0.1:8443' });
    const live = parse(file);
    expect(live.hosts['mock-store.golpo.test']).toEqual({ address: '127.0.0.1', port: 8443 });
    expect(live.ca).toBe(CERT);
    expect(live.signIn).toEqual({ username: 'u', password: 'p' });
  });

  it('refuses a target that is not a loopback address', () => {
    expect(() => parse(project(CERT, { 'mock-store.golpo.test': '10.0.0.5:8443' }))).toThrow(/not a loopback address/);
  });

  it('refuses a CA file that holds a private key', () => {
    expect(() => parse(project(`${CERT}-----BEGIN PRIVATE KEY-----\nAA\n-----END PRIVATE KEY-----\n`, { a: '127.0.0.1:1' }))).toThrow(/certificates only/);
  });
});

describe('live transport and the request rules', () => {
  it('refuses a host that is not listed, without a connection', async () => {
    const transport = liveTransport({ ca: CERT, hosts: { 'mock-store.golpo.test': { address: '127.0.0.1', port: 1 } } });
    await expect(transport({ method: 'GET', url: 'https://other.example/', headers: {}, body: undefined }, { maxBytes: 1000, deadlineMs: 1000 })).rejects.toMatchObject({ reason: 'dns-failed' });
  });

  it('still refuses port 8443 and plain http in the plugin URL before the transport is asked', async () => {
    const seen: string[] = [];
    const live = (req: { url: string }): Promise<HopResponse> => {
      seen.push(req.url);
      return Promise.resolve({ status: 200, headers: { 'content-type': ['application/json'] }, body: new TextEncoder().encode('{}') });
    };
    const fetch = new MockFetch({ allowlist: ['mock-store.golpo.test'], live });
    await expect(fetch.fetch(['https://mock-store.golpo.test:8443/healthz'])).rejects.toMatchObject({ code: 'network' });
    await expect(fetch.fetch(['http://mock-store.golpo.test/healthz'])).rejects.toMatchObject({ code: 'network' });
    expect(seen).toEqual([]);
    const ok = await fetch.fetch(['https://mock-store.golpo.test/healthz', { responseType: 'json' }]);
    expect(ok['status']).toBe(200);
    expect(seen).toEqual(['https://mock-store.golpo.test/healthz']);
  });
});
