// `host.settings.secret` (API 1.1) in the mock host (task 1.6 of add-librivox-debrid): the value or null, a refusal for a
// key that is not a declared secret, absence from get/all, and redaction in the log capture. Values are TEST-KEY only.
import { describe, expect, it } from 'vitest';
import type { HarnessEngine } from '../src/harness/engine.js';
import { grantHostMembers, IncompatibleApiError, MockHost, type ManifestJson } from '../src/harness/mock-host.js';

const manifest = (apiVersion: string): ManifestJson => ({
  id: 'org.example.debrid',
  apiVersion,
  capabilities: ['search'],
  settings: [
    { key: 'downloadRoute', type: 'enum', default: 'direct', options: [{ value: 'direct' }, { value: 'torbox' }] },
    { key: 'torboxApiKey', type: 'secret', default: '' },
    { key: 'premiumizeApiKey', type: 'secret', default: '' },
  ],
});

async function withPlugin<T>(host: MockHost, bundle: string, run: (engine: HarnessEngine) => Promise<T>): Promise<T> {
  const engine = await host.load(bundle, { entryPoints: ['search'] });
  try {
    return await run(engine);
  } finally {
    await engine.dispose();
  }
}

const catching = (body: string): string => `try { ${body} } catch (e) { return { code: e.code, reason: e.reason }; }`;

describe('host.settings.secret in the mock host', () => {
  it('a 1.1 plugin reads the value, or null when unset', async () => {
    const host = new MockHost({ manifest: manifest('1.1'), hostApi: '1.1', settings: { torboxApiKey: 'TEST-KEY' } });
    const bundle = `async function search() { return [typeof host.settings.secret, await host.settings.secret('torboxApiKey'), await host.settings.secret('premiumizeApiKey'), host.apiVersion]; }`;
    await withPlugin(host, bundle, async (engine) => {
      expect(await engine.call('search')).toEqual(['function', 'TEST-KEY', null, '1.1']);
    });
  });

  it('get gives null and all leaves the secret keys out', async () => {
    const host = new MockHost({ manifest: manifest('1.1'), hostApi: '1.1', settings: { torboxApiKey: 'TEST-KEY' } });
    const bundle = `async function search() { return [await host.settings.get('torboxApiKey'), await host.settings.all()]; }`;
    await withPlugin(host, bundle, async (engine) => {
      expect(await engine.call('search')).toEqual([null, { downloadRoute: 'direct' }]);
    });
  });

  it('a key that is undeclared or not a secret is refused with invalid-argument', async () => {
    const host = new MockHost({ manifest: manifest('1.1'), hostApi: '1.1' });
    const bundle = `async function search() { return [
      await (async () => { ${catching("await host.settings.secret('downloadRoute'); return 'read';")} })(),
      await (async () => { ${catching("await host.settings.secret('nope'); return 'read';")} })(),
    ]; }`;
    await withPlugin(host, bundle, async (engine) => {
      const refused = { code: 'plugin-fault', reason: 'invalid-argument' };
      expect(await engine.call('search')).toEqual([refused, refused]);
    });
  });

  it('a logged secret is redacted in the log capture', async () => {
    const host = new MockHost({ manifest: manifest('1.1'), hostApi: '1.1', settings: { torboxApiKey: 'TEST-KEY' } });
    const bundle = `async function search() { const k = await host.settings.secret('torboxApiKey'); host.log.info('key is ' + k, { k }); return 1; }`;
    await withPlugin(host, bundle, async (engine) => {
      await engine.call('search');
    });
    const text = JSON.stringify(host.log.entries);
    expect(text).not.toContain('TEST-KEY');
    expect(text).toContain('[REDACTED]');
  });

  it('a value the test sets later is redacted too', async () => {
    const host = new MockHost({ manifest: manifest('1.1'), hostApi: '1.1' });
    host.settings.setValue('premiumizeApiKey', 'TEST-KEY');
    const bundle = `async function search() { host.log.info('key ' + (await host.settings.secret('premiumizeApiKey'))); return 1; }`;
    await withPlugin(host, bundle, async (engine) => {
      await engine.call('search');
    });
    expect(JSON.stringify(host.log.entries)).not.toContain('TEST-KEY');
  });

  it('a 1.0 plugin has no secret reader, and 1.1 needs a host that supports 1.1', async () => {
    const host = new MockHost({ manifest: manifest('1.0'), hostApi: '1.1' });
    expect(host.members).not.toContain('settings.secret');
    await withPlugin(host, `async function search() { return typeof host.settings.secret; }`, async (engine) => {
      expect(await engine.call('search')).toBe('undefined');
    });
    expect(() => new MockHost({ manifest: manifest('1.1'), hostApi: '1.0' })).toThrow(IncompatibleApiError);
    expect(grantHostMembers({ apiVersion: '1.1', capabilities: [], network: [], secureStorage: false }, '1.1').map((m) => m.name)).toContain('settings.secret');
  });
});
