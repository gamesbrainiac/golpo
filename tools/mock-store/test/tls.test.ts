import { execFileSync, spawnSync } from 'node:child_process';
import { X509Certificate } from 'node:crypto';
import { mkdtempSync, readFileSync, rmSync, statSync } from 'node:fs';
import http from 'node:http';
import https from 'node:https';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import tls from 'node:tls';
import { fileURLToPath } from 'node:url';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createApp } from '../src/app.ts';
import { configFromEnv } from '../src/config.ts';
import { start } from './helpers.ts';

const here = dirname(fileURLToPath(import.meta.url));
const genScript = resolve(here, '../pki/gen.sh');
const hasOpenssl = spawnSync('openssl', ['version']).status === 0;
if (!hasOpenssl) console.warn('SKIPPED: openssl is not installed, so the TLS tests that run pki/gen.sh cannot run');

// Names only: with IP addresses in the certificate, Flutter's TLS library on Android refuses the chain.
const SANS = ['mock-store.golpo.test', 'localhost'] as const;
const NOT_SANS = ['127.0.0.1', '::1', '10.0.2.2'] as const;

function gen(out: string, ...args: string[]): string {
  return execFileSync('sh', [genScript, '--out', out, ...args], { encoding: 'utf8' });
}

interface Reply {
  status: number;
  body: string;
  protocol: string | null;
}

/** HTTPS request to `url`'s port over loopback. `servername` selects the name that is validated. */
function get(
  port: number,
  path: string,
  { ca, servername, host = '127.0.0.1', ...extra }: { ca?: Buffer; servername?: string; host?: string } & tls.ConnectionOptions = {},
): Promise<Reply> {
  return new Promise((resolveReply, reject) => {
    const req = https.request(
      { host, port, path, method: 'GET', ...(ca ? { ca } : {}), ...(servername ? { servername } : {}), ...extra },
      (res) => {
        const protocol = (res.socket as tls.TLSSocket).getProtocol();
        const chunks: Buffer[] = [];
        res.on('data', (c: Buffer) => chunks.push(c));
        res.on('end', () =>
          resolveReply({
            status: res.statusCode ?? 0,
            body: Buffer.concat(chunks).toString('utf8'),
            protocol,
          }),
        );
      },
    );
    req.on('error', reject);
    req.end();
  });
}

describe.skipIf(!hasOpenssl)('development PKI (pki/gen.sh) and TLS serving', () => {
  let dir: string;
  let ca: Buffer;
  let genOutput: string;

  beforeAll(() => {
    dir = mkdtempSync(join(tmpdir(), 'golpo-mock-store-pki-'));
    genOutput = gen(dir);
    ca = readFileSync(join(dir, 'ca.pem'));
  });
  afterAll(() => rmSync(dir, { recursive: true, force: true }));

  const tlsApp = () => start({ tlsCertFile: join(dir, 'server.pem'), tlsKeyFile: join(dir, 'server.key') });

  it('serves health and about over https, validated against the generated CA', async () => {
    const { url, app } = await tlsApp();
    expect(url).toMatch(/^https:\/\/127\.0\.0\.1:\d+$/);
    const port = new URL(url).port;
    const health = await get(Number(port), '/healthz', { ca, servername: 'mock-store.golpo.test' });
    expect(health.status).toBe(200);
    expect(JSON.parse(health.body)).toEqual({ status: 'ok' });
    const about = await get(Number(port), '/about', { ca, servername: 'mock-store.golpo.test' });
    expect(about.status).toBe(200);
    expect((JSON.parse(about.body) as { name: string }).name).toBe('Golpo mock store');
    expect(app.server.listening).toBe(true);
  });

  it.each(['mock-store.golpo.test', 'localhost'])('accepts the DNS name %s, connecting to loopback', async (name) => {
    const { url } = await tlsApp();
    const res = await get(Number(new URL(url).port), '/healthz', { ca, servername: name });
    expect(res.status).toBe(200);
  });

  it('refuses the loopback IP address 127.0.0.1 used directly: the certificate names no address', async () => {
    const { url } = await tlsApp();
    await expect(get(Number(new URL(url).port), '/healthz', { ca })).rejects.toThrow();
  });

  it.each(NOT_SANS)('presents a certificate that does not match the address %s', async (name) => {
    const { url } = await tlsApp();
    const cert = await new Promise<tls.PeerCertificate>((resolveCert, reject) => {
      const socket = tls.connect({ host: '127.0.0.1', port: Number(new URL(url).port), ca, checkServerIdentity: () => undefined }, () => {
        const peer = socket.getPeerCertificate();
        socket.end();
        resolveCert(peer);
      });
      socket.on('error', reject);
    });
    expect(tls.checkServerIdentity(name, cert)).toBeInstanceOf(Error);
  });

  it.each(SANS)('presents a certificate that matches the SAN %s', async (name) => {
    const { url } = await tlsApp();
    const cert = await new Promise<tls.PeerCertificate>((resolveCert, reject) => {
      const socket = tls.connect({ host: '127.0.0.1', port: Number(new URL(url).port), ca, checkServerIdentity: () => undefined }, () => {
        const peer = socket.getPeerCertificate();
        socket.end();
        resolveCert(peer);
      });
      socket.on('error', reject);
    });
    expect(tls.checkServerIdentity(name, cert)).toBeUndefined();
  });

  it('refuses a client that does not trust the CA', async () => {
    const { url } = await tlsApp();
    await expect(get(Number(new URL(url).port), '/healthz', { servername: 'mock-store.golpo.test' })).rejects.toMatchObject({
      code: expect.stringMatching(/SELF_SIGNED_CERT_IN_CHAIN|UNABLE_TO_VERIFY_LEAF_SIGNATURE|UNABLE_TO_GET_ISSUER_CERT/) as string,
    });
  });

  it('refuses a host name that is not in the certificate', async () => {
    const { url } = await tlsApp();
    await expect(get(Number(new URL(url).port), '/healthz', { ca, servername: 'mock-store.example.com' })).rejects.toMatchObject({
      code: 'ERR_TLS_CERT_ALTNAME_INVALID',
    });
  });

  it('refuses TLS 1.1 and serves TLS 1.2 and 1.3', async () => {
    const { url } = await tlsApp();
    const port = Number(new URL(url).port);
    await expect(
      get(port, '/healthz', { ca, servername: 'localhost', minVersion: 'TLSv1', maxVersion: 'TLSv1.1', ciphers: 'DEFAULT:@SECLEVEL=0' }),
    ).rejects.toBeInstanceOf(Error);
    const v12 = await get(port, '/healthz', { ca, servername: 'localhost', maxVersion: 'TLSv1.2' });
    expect(v12.protocol).toBe('TLSv1.2');
    const v13 = await get(port, '/healthz', { ca, servername: 'localhost', minVersion: 'TLSv1.3' });
    expect(v13.protocol).toBe('TLSv1.3');
  });

  it('has no plain-HTTP listener on the TLS port', async () => {
    const { url } = await tlsApp();
    const outcome = await new Promise<string>((resolveOutcome) => {
      const req = http.get({ host: '127.0.0.1', port: Number(new URL(url).port), path: '/healthz', timeout: 3000 }, (res) => {
        resolveOutcome(`answered ${res.statusCode}`);
        res.resume();
      });
      req.on('error', () => resolveOutcome('failed'));
      req.on('timeout', () => {
        req.destroy();
        resolveOutcome('failed');
      });
    });
    expect(outcome).toBe('failed');
  });

  it('issues certificates with the expected extensions and validity', () => {
    const caCert = new X509Certificate(ca);
    const server = new X509Certificate(readFileSync(join(dir, 'server.pem')));
    expect(caCert.ca).toBe(true);
    expect(server.ca).toBe(false);
    expect(server.checkIssued(caCert)).toBe(true);
    expect(server.verify(caCert.publicKey)).toBe(true);
    expect(caCert.verify(caCert.publicKey)).toBe(true);
    expect(server.subjectAltName?.split(', ').sort()).toEqual(
      ['DNS:mock-store.golpo.test', 'DNS:localhost'].sort(),
    );
    const text = execFileSync('openssl', ['x509', '-noout', '-text'], { input: server.toString(), encoding: 'utf8' });
    expect(text).toMatch(/TLS Web Server Authentication/);
    expect(text).toMatch(/Digital Signature/);
    const caText = execFileSync('openssl', ['x509', '-noout', '-text'], { input: caCert.toString(), encoding: 'utf8' });
    expect(caText).toMatch(/CA:TRUE, pathlen:0/);
    expect(caText).toMatch(/Certificate Sign, CRL Sign/);
    expect(caText).toMatch(/Name Constraints: critical[\s\S]*DNS:golpo\.test/);
    const days = (new Date(server.validTo).getTime() - new Date(server.validFrom).getTime()) / 86_400_000;
    expect(days).toBeGreaterThan(300);
    expect(days).toBeLessThan(398);
    expect(new Date(server.validTo).getTime()).toBeGreaterThan(Date.now());
    expect(caCert.publicKey.asymmetricKeyType).toBe('ec');
    expect(server.publicKey.asymmetricKeyType).toBe('ec');
  });

  it('writes private keys with mode 0600 and prints the CA path and fingerprint but never key material', () => {
    for (const name of ['ca.key', 'server.key']) {
      expect(statSync(join(dir, name)).mode & 0o777).toBe(0o600);
    }
    expect(genOutput).toMatch(/CA certificate: .*\/ca\.pem$/m);
    expect(genOutput).toMatch(/CA SHA-256 fingerprint: ([0-9A-F]{2}:){31}[0-9A-F]{2}/);
    expect(genOutput).not.toMatch(/PRIVATE|MII|[A-Za-z0-9+/]{60}/);
  });

  it('is idempotent and refuses to replace an existing CA unless forced', () => {
    const caBefore = readFileSync(join(dir, 'ca.pem'));
    const serverBefore = readFileSync(join(dir, 'server.pem'));
    const again = gen(dir);
    expect(again).toContain('keeping the existing CA');
    expect(again).toContain('keeping the existing server certificate');
    expect(readFileSync(join(dir, 'ca.pem')).equals(caBefore)).toBe(true);
    expect(readFileSync(join(dir, 'server.pem')).equals(serverBefore)).toBe(true);

    const other = mkdtempSync(join(tmpdir(), 'golpo-mock-store-pki-'));
    try {
      gen(other);
      const first = readFileSync(join(other, 'ca.pem'));
      gen(other, '--force');
      expect(readFileSync(join(other, 'ca.pem')).equals(first)).toBe(false);
      rmSync(join(other, 'ca.key'));
      const partial = spawnSync('sh', [genScript, '--out', other], { encoding: 'utf8' });
      expect(partial.status).not.toBe(0);
      expect(partial.stderr).toMatch(/part of a CA/);
    } finally {
      rmSync(other, { recursive: true, force: true });
    }
  });

  it('reissues a missing server certificate from the same CA', () => {
    const other = mkdtempSync(join(tmpdir(), 'golpo-mock-store-pki-'));
    try {
      gen(other);
      const caBefore = readFileSync(join(other, 'ca.pem'));
      rmSync(join(other, 'server.pem'));
      expect(gen(other)).toContain('issued the server certificate');
      expect(readFileSync(join(other, 'ca.pem')).equals(caBefore)).toBe(true);
      const server = new X509Certificate(readFileSync(join(other, 'server.pem')));
      expect(server.checkIssued(new X509Certificate(caBefore))).toBe(true);
    } finally {
      rmSync(other, { recursive: true, force: true });
    }
  });
});

describe('TLS configuration', () => {
  it('fails at startup with a clear message when the configured files are missing', () => {
    expect(() => createApp({ port: 0, tlsCertFile: '/nonexistent/server.pem', tlsKeyFile: '/nonexistent/server.key' })).toThrow(
      /cannot read the TLS certificate \/nonexistent\/server\.pem \(ENOENT\).*gen\.sh/,
    );
  });

  it('requires certificate and key together', () => {
    expect(() => createApp({ port: 0, tlsCertFile: '/x.pem', tlsKeyFile: null })).toThrow(/together/);
  });

  it('defaults to https with the generated PKI paths, and plain http only as an explicit opt-in', () => {
    const secure = configFromEnv({});
    expect(secure.tlsCertFile).toMatch(/pki\/server\.pem$/);
    expect(secure.tlsKeyFile).toMatch(/pki\/server\.key$/);
    const plain = configFromEnv({ MOCK_STORE_INSECURE_HTTP: '1' });
    expect(plain.tlsCertFile).toBeNull();
    expect(plain.tlsKeyFile).toBeNull();
    expect(() => configFromEnv({ MOCK_STORE_INSECURE_HTTP: '1', MOCK_STORE_TLS_CERT: '/c.pem' })).toThrow(/cannot be combined/);
    expect(configFromEnv({ MOCK_STORE_TLS_CERT: '/c.pem', MOCK_STORE_TLS_KEY: '/k.pem' }).tlsCertFile).toBe('/c.pem');
  });

  it('keeps plain http as the createApp default for in-process tests', async () => {
    const { url } = await start();
    expect(url).toMatch(/^http:\/\/127\.0\.0\.1:/);
  });
});

describe('no private key is tracked by git under tools/mock-store', () => {
  it('lists no key files and no PEM private key blocks', () => {
    const repo = resolve(here, '../../..');
    const listed = spawnSync('git', ['-C', repo, 'ls-files', '-z', 'tools/mock-store'], { encoding: 'utf8' });
    if (listed.status !== 0) {
      console.warn('SKIPPED: not a git checkout');
      return;
    }
    const files = listed.stdout.split('\0').filter(Boolean);
    const keyNames = files.filter((f) => /\.(key|p12|pfx|jks)$/i.test(f) || /(^|\/)(ca|server)\.pem$/.test(f));
    expect(keyNames).toEqual([]);
    const marker = new RegExp(`-----BEGIN (?:[A-Z]+ )?${'PRIV'}ATE KEY-----`);
    const withKey = files.filter((f) => {
      try {
        return marker.test(readFileSync(join(repo, f), 'utf8'));
      } catch {
        return false;
      }
    });
    expect(withKey).toEqual([]);
  });

  it('git-ignores every generated file', () => {
    const repo = resolve(here, '../../..');
    const check = spawnSync('git', ['-C', repo, 'check-ignore', '-q', 'tools/mock-store/pki/ca.key', 'tools/mock-store/pki/server.key', 'tools/mock-store/pki/ca.pem'], {
      encoding: 'utf8',
    });
    if (check.error || check.status === 128) return;
    expect(check.status).toBe(0);
  });
});
