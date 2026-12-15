// The mock host's `host.crypto` (board task PLG-314): real randomness and a real SHA-256 in the harness engine, a
// seam that makes the randomness deterministic for a test, and the security properties the app has (the plugin
// cannot seed or read the generator, `Math.random` is untouched, two hosts never repeat each other, nothing reaches
// the log). The rules themselves are proven by the shared vectors in mock-permissions.test.ts (`cryptoCases`).
import { describe, expect, it } from 'vitest';
import type { HarnessEngine } from '../src/harness/engine.js';
import { FakeCrypto, secureRandomBytes } from '../src/harness/mock-crypto.js';
import { MockHost } from '../src/harness/mock-host.js';

const bare = { id: 'org.example.crypto', capabilities: ['search'], permissions: { network: [], secureStorage: false } } as const;

async function withPlugin<T>(host: MockHost, bundle: string, entryPoints: string[], run: (engine: HarnessEngine) => Promise<T>): Promise<T> {
  const engine = await host.load(bundle, { entryPoints });
  try {
    return await run(engine);
  } finally {
    await engine.dispose();
  }
}

const base64url = (b64: string): string => b64.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

describe('host.crypto in the harness engine', () => {
  it('exists for a plugin with no permission and is frozen with exactly two functions', async () => {
    const probe = `async function search() {
      return {
        keys: Object.keys(host.crypto),
        frozen: Object.isFrozen(host.crypto),
        types: [typeof host.crypto.randomBytes, typeof host.crypto.sha256],
        own: [Object.getOwnPropertyNames(host.crypto.randomBytes).filter((n) => n !== 'length' && n !== 'name')],
        mathRandom: typeof Math.random,
      };
    }`;
    await withPlugin(new MockHost({ manifest: bare }), probe, ['search'], async (engine) => {
      expect(await engine.call('search')).toEqual({ keys: ['randomBytes', 'sha256'], frozen: true, types: ['function', 'function'], own: [[]], mathRandom: 'function' });
    });
  });

  it('makes a PKCE verifier and challenge (RFC 7636 appendix B through a fixed source)', async () => {
    // The appendix's 32 octets, given through the test seam.
    const octets = [116, 24, 223, 180, 151, 153, 224, 37, 79, 250, 96, 125, 216, 173, 187, 186, 22, 212, 37, 77, 105, 214, 191, 240, 91, 88, 5, 88, 83, 132, 141, 121];
    const host = new MockHost({ manifest: bare, randomBytes: (n) => Uint8Array.from(octets.slice(0, n)) });
    const bundle = `
      function base64url(b) { return b.replace(/\\+/g, '-').replace(/\\//g, '_').replace(/=+$/, ''); }
      async function search() {
        const verifier = base64url(await host.crypto.randomBytes(32));
        return { verifier, challenge: base64url(await host.crypto.sha256(verifier)) };
      }`;
    await withPlugin(host, bundle, ['search'], async (engine) => {
      expect(await engine.call('search')).toEqual({
        verifier: 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk',
        challenge: 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
      });
    });
  });

  it('gives real randomness by default: no repeat within a host or across two hosts of the same plugin', async () => {
    const bundle = `async function search() { const out = []; for (let i = 0; i < 8; i++) out.push(await host.crypto.randomBytes(32)); return out; }`;
    const seen = new Set<string>();
    for (const host of [new MockHost({ manifest: bare }), new MockHost({ manifest: bare })]) {
      await withPlugin(host, bundle, ['search'], async (engine) => {
        for (const value of (await engine.call('search')) as string[]) {
          expect(Buffer.from(value, 'base64')).toHaveLength(32);
          seen.add(value);
        }
      });
    }
    expect(seen.size).toBe(16);
  });

  it('leaves Math.random alone and offers no way to seed or read the generator', async () => {
    const bundle = `async function search() {
      const before = Math.random;
      const tries = [];
      for (const args of [[32, 'seed'], [32, { seed: 1 }], [], [{ length: 32 }]]) {
        try { await host.crypto.randomBytes(...args); tries.push('accepted'); }
        catch (e) { tries.push(e.code + '/' + e.reason); }
      }
      try { host.crypto.seed = () => 1; tries.push('assigned'); } catch (e) { tries.push(e instanceof TypeError ? 'TypeError' : 'other'); }
      await host.crypto.randomBytes(16);
      const r = Math.random();
      return { tries, same: Math.random === before, inRange: r >= 0 && r < 1, seed: typeof host.crypto.seed };
    }`;
    await withPlugin(new MockHost({ manifest: bare }), bundle, ['search'], async (engine) => {
      expect(await engine.call('search')).toEqual({
        tries: ['plugin-fault/invalid-argument', 'plugin-fault/invalid-argument', 'plugin-fault/invalid-argument', 'plugin-fault/invalid-argument', 'TypeError'],
        same: true,
        inRange: true,
        seed: 'undefined',
      });
    });
  });

  it('refuses an oversize input before hashing and writes nothing to the log', async () => {
    const host = new MockHost({ manifest: bare });
    const bundle = `async function search() {
      const secret = await host.crypto.randomBytes(32);
      const digest = await host.crypto.sha256(secret);
      let refused;
      try { await host.crypto.sha256('a'.repeat(64 * 1024 + 1)); } catch (e) { refused = e.code + '/' + e.reason; }
      return { secret, digest, refused };
    }`;
    const out = (await withPlugin(host, bundle, ['search'], (engine) => engine.call('search'))) as { secret: string; digest: string; refused: string };
    expect(out.refused).toBe('plugin-fault/invalid-argument');
    expect(host.log.entries).toEqual([]);
    expect(JSON.stringify(host.log.entries)).not.toContain(out.secret);
  });
});

describe('FakeCrypto', () => {
  it('checks the size before it hashes or decodes', () => {
    let pulled = 0;
    const crypto = new FakeCrypto({
      randomBytes: (n) => {
        pulled += n;
        return secureRandomBytes(n);
      },
    });
    expect(() => crypto.randomBytes(0)).toThrow(/integer from 1 to 1024/);
    expect(() => crypto.randomBytes(1025)).toThrow(/integer from 1 to 1024/);
    expect(pulled).toBe(0);
    expect(() => crypto.sha256({ base64: 'A'.repeat(4 * 21846) })).toThrow(/over 65536 bytes/);
    expect(base64url(crypto.sha256(''))).toBe('47DEQpj8HBSa-_TImW-5JCeuQeRkm5NMpJWZG3hSuFU');
  });

  it('refuses a test source that returns the wrong length', () => {
    const crypto = new FakeCrypto({ randomBytes: () => new Uint8Array(3) });
    expect(() => crypto.randomBytes(4)).toThrow(/returned 3 bytes, not 4/);
  });
});
