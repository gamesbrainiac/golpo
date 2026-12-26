// Fixtures mode (REF-603): recorded LibriVox and archive.org answers and generated MP3s over TLS, chosen by SNI
// and the Host header, on the same listener as the store.
//
// The certificate for the fixture names here is a THROWAWAY self-signed end-entity certificate (CA:FALSE)
// made in a temporary folder for this test run, trusted only by this test's own client and deleted
// afterwards. It is not a CA and the repository holds no generator for one: how a developer gets the
// fixtures certificate is an open decision (see README, "Fixtures mode").
import { execFileSync, spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import https from 'node:https';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import type { TLSSocket } from 'node:tls';
import { fileURLToPath } from 'node:url';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { DEV_NAMES, STORE_NAME } from '../dns/responder.ts';
import { checkFixturesCertificate, createApp } from '../src/app.ts';
import { DEFAULT_FIXTURES_DIR, configFromEnv } from '../src/config.ts';
import { FIXTURE_AUDIO_HOST, FIXTURE_HOSTS, loadFixtures, requestKey } from '../src/fixtures.ts';
import { start } from './helpers.ts';

const here = dirname(fileURLToPath(import.meta.url));
const genScript = resolve(here, '../pki/gen.sh');
const repo = resolve(here, '../../..');
const hasOpenssl = spawnSync('openssl', ['version']).status === 0;
if (!hasOpenssl) console.warn('SKIPPED: openssl is not installed, so the fixtures-mode TLS tests cannot run');

const SEARCH = '/api/feed/audiobooks?format=json&extended=1&limit=20&title=%5Edracula';

/** A self-signed end-entity certificate (not a CA) for `names`, written to `dir/<stem>.pem` and `.key`. */
function leaf(dir: string, stem: string, names: readonly string[]): { cert: string; key: string } {
  const key = join(dir, `${stem}.key`);
  const cert = join(dir, `${stem}.pem`);
  const cnf = join(dir, `${stem}.cnf`);
  writeFileSync(
    cnf,
    [
      '[req]',
      'distinguished_name = dn',
      'prompt = no',
      'x509_extensions = v3',
      '[dn]',
      `CN = ${names[0] ?? 'none'}`,
      'O = Golpo test only (throwaway)',
      '[v3]',
      'basicConstraints = critical, CA:FALSE',
      'extendedKeyUsage = serverAuth',
      `subjectAltName = ${names.map((n) => (/^[0-9.]+$/.test(n) ? `IP:${n}` : `DNS:${n}`)).join(', ')}`,
      '',
    ].join('\n'),
  );
  execFileSync('openssl', ['ecparam', '-name', 'prime256v1', '-genkey', '-noout', '-out', key], { stdio: 'ignore' });
  execFileSync('openssl', ['req', '-x509', '-new', '-key', key, '-config', cnf, '-days', '2', '-sha256', '-out', cert], { stdio: 'ignore' });
  return { cert, key };
}

interface Reply {
  status: number;
  headers: Record<string, string | string[] | undefined>;
  body: Buffer;
  peer: string;
}

/** GET (or `method`) over loopback with TLS server name `servername` and Host `host` (default: the same). */
function request(
  port: number,
  path: string,
  { servername, host = servername, ca, method = 'GET', headers = {} }: { servername: string; host?: string; ca: Buffer; method?: string; headers?: Record<string, string> },
): Promise<Reply> {
  return new Promise((resolveReply, reject) => {
    const req = https.request(
      { host: '127.0.0.1', port, path, method, servername, ca, agent: false, headers: { host, ...headers } },
      (res) => {
        const peer = (res.socket as TLSSocket).getPeerCertificate().subjectaltname ?? '';
        const chunks: Buffer[] = [];
        res.on('data', (c: Buffer) => chunks.push(c));
        res.on('end', () => resolveReply({ status: res.statusCode ?? 0, headers: res.headers, body: Buffer.concat(chunks), peer }));
      },
    );
    req.on('error', reject);
    req.end();
  });
}

const json = (r: Reply): unknown => JSON.parse(r.body.toString('utf8'));

/** The first recorded response body (JSON) for `url` in the LibriVox plugin's fixture file `file`. */
function recorded(file: string, url: string): unknown {
  const doc = JSON.parse(readFileSync(join(DEFAULT_FIXTURES_DIR, file), 'utf8')) as {
    fixtures: { request: { url: string }; response?: { body?: { json?: unknown } } }[];
  };
  return doc.fixtures.find((f) => f.request.url === url)?.response?.body?.json;
}

describe('fixture host names', () => {
  it('are the DNS responder fixture names, the app list and the iOS script list', () => {
    expect([...FIXTURE_HOSTS].sort()).toEqual(DEV_NAMES.filter((n) => n !== STORE_NAME).sort());
    const dart = readFileSync(join(repo, 'packages/golpo_plugin_host/lib/src/services/dev_hosts.dart'), 'utf8');
    const list = /devFixtureHosts = \[([^\]]*)\]/.exec(dart)?.[1] ?? '';
    expect([...list.matchAll(/'([^']+)'/g)].map((m) => m[1]).sort()).toEqual([...FIXTURE_HOSTS].sort());
    const ios = readFileSync(join(repo, 'tools/ci/ios-sim-trust.sh'), 'utf8');
    expect((/^FIXTURE_NAMES=\(([^)]*)\)/m.exec(ios)?.[1] ?? '').trim().split(/\s+/).sort()).toEqual([...FIXTURE_HOSTS].sort());
    expect(FIXTURE_HOSTS).toContain(FIXTURE_AUDIO_HOST);
  });
});

describe('fixtures-mode configuration', () => {
  it('is off by default', () => {
    expect(configFromEnv({}).fixtures).toBeNull();
    expect(configFromEnv({ MOCK_STORE_FIXTURES: '0' }).fixtures).toBeNull();
  });

  it('needs an explicit certificate and key for the fixture names (no default file)', () => {
    expect(() => configFromEnv({ MOCK_STORE_FIXTURES: '1' })).toThrow(/MOCK_STORE_FIXTURES_TLS_CERT/);
    expect(() => configFromEnv({ MOCK_STORE_FIXTURES: '1', MOCK_STORE_FIXTURES_TLS_CERT: '/c.pem' })).toThrow(/MOCK_STORE_FIXTURES_TLS_KEY/);
    const on = configFromEnv({ MOCK_STORE_FIXTURES: '1', MOCK_STORE_FIXTURES_TLS_CERT: '/c.pem', MOCK_STORE_FIXTURES_TLS_KEY: '/c.key' });
    expect(on.fixtures).toEqual({ dir: DEFAULT_FIXTURES_DIR, certFile: '/c.pem', keyFile: '/c.key' });
  });

  it('never runs over plain HTTP', () => {
    expect(() =>
      configFromEnv({ MOCK_STORE_FIXTURES: '1', MOCK_STORE_INSECURE_HTTP: '1', MOCK_STORE_FIXTURES_TLS_CERT: '/c', MOCK_STORE_FIXTURES_TLS_KEY: '/k' }),
    ).toThrow(/HTTPS only/);
    expect(() => createApp({ fixtures: { dir: DEFAULT_FIXTURES_DIR, certFile: '/c', keyFile: '/k' } })).toThrow(/needs HTTPS/);
  });

  it('refuses fixture settings without the switch and an unknown switch value', () => {
    expect(() => configFromEnv({ MOCK_STORE_FIXTURES_TLS_CERT: '/c.pem' })).toThrow(/need MOCK_STORE_FIXTURES=1/);
    expect(() => configFromEnv({ MOCK_STORE_FIXTURES: 'yes' })).toThrow(/MOCK_STORE_FIXTURES must be 1/);
  });
});

describe('recorded fixtures as served', () => {
  const set = loadFixtures(DEFAULT_FIXTURES_DIR);

  it('loads the LibriVox plugin fixtures and only GETs on fixture hosts', () => {
    expect(set.size).toBeGreaterThan(20);
    for (const key of set.keys()) expect(FIXTURE_HOSTS).toContain(key.split('/')[0]);
  });

  it('matches the query as a set', () => {
    const a = set.lookup(new URL(`https://librivox.org${SEARCH}`));
    const b = set.lookup(new URL('https://librivox.org/api/feed/audiobooks?title=%5Edracula&limit=20&extended=1&format=json'));
    expect(a).toBeDefined();
    expect(b).toBe(a);
    expect(requestKey(new URL('https://ARCHIVE.org/x?b=2&a=1'))).toBe('archive.org/x?a=1&b=2');
  });

  it('holds nothing personal: no cookies, tokens or e-mail addresses', () => {
    const text = set
      .keys()
      .map((k) => {
        const a = set.lookup(new URL(`https://${k}`));
        return a === undefined || a === 'failure' || a.audio ? k : `${k} ${JSON.stringify(a.headers)} ${a.body.toString('utf8')}`;
      })
      .join('\n');
    expect(text).not.toMatch(/set-cookie|authorization|bearer\s|token=|api[_-]?key/i);
    expect(text).not.toMatch(/[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z.]{2,}/);
  });

  it('refuses a fixture for a host that is not a fixture host', () => {
    const dir = mkdtempSync(join(tmpdir(), 'golpo-fixtures-bad-'));
    try {
      writeFileSync(join(dir, 'x.json'), JSON.stringify({ format: 1, fixtures: [{ request: { method: 'GET', url: 'https://example.org/' }, response: { status: 200 } }] }));
      expect(() => loadFixtures(dir)).toThrow(/example\.org is not a fixture host/);
      writeFileSync(join(dir, 'x.json'), JSON.stringify({ format: 1, fixtures: [{ request: { method: 'GET', url: 'http://librivox.org/' }, response: { status: 200 } }] }));
      expect(() => loadFixtures(dir)).toThrow(/must be https/);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });
});

describe.skipIf(!hasOpenssl)('fixtures mode over TLS', () => {
  let dir: string;
  let devCa: Buffer;
  let fixturesCert: { cert: string; key: string };
  let trustFixtures: Buffer;

  beforeAll(() => {
    dir = mkdtempSync(join(tmpdir(), 'golpo-mock-store-fixtures-'));
    execFileSync('sh', [genScript, '--out', dir], { stdio: 'ignore' });
    devCa = readFileSync(join(dir, 'ca.pem'));
    fixturesCert = leaf(dir, 'fixtures', FIXTURE_HOSTS);
    trustFixtures = readFileSync(fixturesCert.cert);
  });
  afterAll(() => rmSync(dir, { recursive: true, force: true }));

  const store = { tlsCertFile: () => join(dir, 'server.pem'), tlsKeyFile: () => join(dir, 'server.key') };
  const fixturesApp = () =>
    start({
      tlsCertFile: store.tlsCertFile(),
      tlsKeyFile: store.tlsKeyFile(),
      fixtures: { dir: DEFAULT_FIXTURES_DIR, certFile: fixturesCert.cert, keyFile: fixturesCert.key },
    });
  const portOf = (url: string): number => Number(new URL(url).port);

  it('serves the recorded search for librivox.org with the fixtures certificate', async () => {
    const { url } = await fixturesApp();
    const r = await request(portOf(url), SEARCH, { servername: 'librivox.org', ca: trustFixtures });
    expect(r.status).toBe(200);
    expect(r.headers['content-type']).toBe('application/json; charset=utf-8');
    expect(json(r)).toEqual(recorded('search.json', `https://librivox.org${SEARCH}`));
    expect(r.peer).toBe(FIXTURE_HOSTS.map((n) => `DNS:${n}`).join(', '));
    expect(r.headers['set-cookie']).toBeUndefined();
  });

  it('still serves the store under its own name and certificate on the same port', async () => {
    const { url } = await fixturesApp();
    const r = await request(portOf(url), '/healthz', { servername: STORE_NAME, ca: devCa });
    expect(r.status).toBe(200);
    expect(json(r)).toEqual({ status: 'ok' });
    // The store's certificate is not valid for a fixture name, and the fixtures one not for the store.
    await expect(request(portOf(url), '/healthz', { servername: STORE_NAME, ca: trustFixtures })).rejects.toThrow();
  });

  it('answers 421 when the Host header and the TLS server name disagree', async () => {
    const { url } = await fixturesApp();
    const a = await request(portOf(url), SEARCH, { servername: 'librivox.org', host: STORE_NAME, ca: trustFixtures });
    expect(a.status).toBe(421);
    const b = await request(portOf(url), SEARCH, { servername: STORE_NAME, host: 'librivox.org', ca: devCa });
    expect(b.status).toBe(421);
    const c = await request(portOf(url), SEARCH, { servername: 'librivox.org', host: 'archive.org', ca: trustFixtures });
    expect(c.status).toBe(421);
  });

  it('answers 404 for an unrecorded request and 405 for anything but GET and HEAD', async () => {
    const { url } = await fixturesApp();
    const missing = await request(portOf(url), '/api/feed/audiobooks?format=json&title=%5Enothing-recorded', { servername: 'librivox.org', ca: trustFixtures });
    expect(missing.status).toBe(404);
    const post = await request(portOf(url), SEARCH, { servername: 'librivox.org', ca: trustFixtures, method: 'POST' });
    expect(post.status).toBe(405);
    expect(post.headers['allow']).toBe('GET, HEAD');
  });

  it('serves the recorded 429 with its Retry-After', async () => {
    const { url } = await fixturesApp();
    const r = await request(portOf(url), '/api/feed/audiobooks?format=json&extended=1&limit=20&title=%5Erate-limited-30', {
      servername: 'librivox.org',
      ca: trustFixtures,
    });
    expect(r.status).toBe(429);
    expect(r.headers['retry-after']).toBe('30');
  });

  it('closes the connection for a request recorded only as offline', async () => {
    const { url } = await fixturesApp();
    await expect(
      request(portOf(url), '/api/feed/audiobooks?format=json&extended=1&limit=20&title=%5Euncached-offline', { servername: 'librivox.org', ca: trustFixtures }),
    ).rejects.toThrow(/socket hang up|ECONNRESET/);
  });

  it('archive metadata gives the served MP3 sizes; the download redirects to the recorded host and plays', async () => {
    const { url } = await fixturesApp();
    const port = portOf(url);
    const meta = await request(port, '/metadata/secret_garden_librivox', { servername: 'archive.org', ca: trustFixtures });
    expect(meta.status).toBe(200);
    const files = (json(meta) as { files: { name: string; size: string | number }[] }).files;
    const mp3s = files.filter((f) => f.name.endsWith('.mp3'));
    expect(mp3s.length).toBe(12);
    const first = mp3s[0] as { name: string; size: string | number };

    const hop = await request(port, `/download/secret_garden_librivox/${encodeURIComponent(first.name)}`, { servername: 'archive.org', ca: trustFixtures });
    expect(hop.status).toBe(302);
    const location = new URL(String(hop.headers['location']));
    expect(location.hostname).toBe(FIXTURE_AUDIO_HOST);

    const audio = await request(port, location.pathname, { servername: FIXTURE_AUDIO_HOST, ca: trustFixtures });
    expect(audio.status).toBe(200);
    expect(audio.headers['content-type']).toBe('audio/mpeg');
    expect(audio.body.length).toBe(Number(first.size));
    expect(audio.body.length).toBeLessThan(100_000);
    expect(audio.body.subarray(0, 3).toString('latin1')).toBe('ID3');

    const part = await request(port, location.pathname, { servername: FIXTURE_AUDIO_HOST, ca: trustFixtures, headers: { range: 'bytes=10-19' } });
    expect(part.status).toBe(206);
    expect(part.headers['content-range']).toBe(`bytes 10-19/${audio.body.length}`);
    expect(part.body.equals(audio.body.subarray(10, 20))).toBe(true);

    const head = await request(port, location.pathname, { servername: FIXTURE_AUDIO_HOST, ca: trustFixtures, method: 'HEAD' });
    expect(head.headers['content-length']).toBe(String(audio.body.length));
  });

  it('keeps the recorded Dracula redirect and the unknown-size entry as recorded', async () => {
    const { url } = await fixturesApp();
    const port = portOf(url);
    const hop = await request(port, '/download/dracula_librivox/dracula_01_stoker_64kb.mp3', { servername: 'archive.org', ca: trustFixtures });
    expect(hop.status).toBe(302);
    expect(hop.headers['location']).toBe('https://dn720001.ca.archive.org/0/items/dracula_librivox/dracula_01_stoker_64kb.mp3');
    const audio = await request(port, '/0/items/dracula_librivox/dracula_01_stoker_64kb.mp3', { servername: FIXTURE_AUDIO_HOST, ca: trustFixtures });
    expect(audio.status).toBe(200);
    expect(audio.body.length).toBeGreaterThan(1000);

    const meta = await request(port, '/metadata/secret_garden_nosize_librivox', { servername: 'archive.org', ca: trustFixtures });
    const original = recorded('download.json', 'https://archive.org/metadata/secret_garden_nosize_librivox') as { files: { name: string; size?: unknown }[] };
    const served = (json(meta) as { files: { name: string; size?: unknown }[] }).files;
    const unsized = original.files.filter((f) => f.size === undefined).map((f) => f.name);
    expect(unsized.length).toBe(1);
    expect(served.filter((f) => f.size === undefined).map((f) => f.name)).toEqual(unsized);
  });

  it('without fixtures mode, a fixture name gets no fixture answer and no fixtures certificate', async () => {
    const { url } = await start({ tlsCertFile: store.tlsCertFile(), tlsKeyFile: store.tlsKeyFile() });
    await expect(request(portOf(url), SEARCH, { servername: 'librivox.org', ca: trustFixtures })).rejects.toThrow();
    // Even trusting the development CA, the store's certificate does not name librivox.org.
    await expect(request(portOf(url), SEARCH, { servername: 'librivox.org', ca: devCa })).rejects.toThrow(/librivox\.org|altnames/i);
  });

  it('refuses a fixtures certificate that names anything else or misses a name', () => {
    const extra = leaf(dir, 'extra', [...FIXTURE_HOSTS, 'example.org']);
    expect(() => checkFixturesCertificate(readFileSync(extra.cert), 'extra.pem')).toThrow(/must name exactly/);
    const short = leaf(dir, 'short', ['librivox.org']);
    expect(() => checkFixturesCertificate(readFileSync(short.cert), 'short.pem')).toThrow(/must name exactly/);
    const ip = leaf(dir, 'ip', [...FIXTURE_HOSTS, '127.0.0.1']);
    expect(() => checkFixturesCertificate(readFileSync(ip.cert), 'ip.pem')).toThrow(/DNS names only/);
    expect(() => checkFixturesCertificate(devCa, 'ca.pem')).toThrow(/CA certificate/);
    expect(() =>
      createApp({
        port: 0,
        tlsCertFile: store.tlsCertFile(),
        tlsKeyFile: store.tlsKeyFile(),
        fixtures: { dir: DEFAULT_FIXTURES_DIR, certFile: extra.cert, keyFile: extra.key },
      }),
    ).toThrow(/must name exactly/);
  });
});
