import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import http from 'node:http';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { DEFAULT_PLUGIN_DIR } from '../src/config.ts';
import { stalePackageReason } from '../src/plugin-package.ts';
import { start } from './helpers.ts';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..', '..');
const pluginSource = join(root, 'plugins', 'org.golpo.mockstore');
const cli = join(pluginSource, 'node_modules', '.bin', 'golpo-plugin');
const script = resolve(dirname(fileURLToPath(import.meta.url)), '..', 'scripts', 'build-plugin.sh');
const keysFile = join(root, 'packages', 'golpo_plugin_host', 'test', 'fixtures', 'packages', 'keys', 'keys.json');
const ID = 'org.golpo.mockstore';

let work = '';
let built = '';

function build(out: string): void {
  execFileSync('sh', [script, out], { stdio: 'pipe', env: { ...process.env, GOLPO_PLUGIN_KEY: '' } });
}

function verify(target: string): string {
  return execFileSync(cli, ['verify', target], { encoding: 'utf8' });
}

interface Reply {
  status: number;
  headers: http.IncomingHttpHeaders;
  body: Buffer;
}

/** A raw request: the path is sent exactly as given (no client-side normalisation). */
function raw(url: string, path: string, method = 'GET', headers: Record<string, string> = {}): Promise<Reply> {
  const u = new URL(url);
  return new Promise((resolveReply, reject) => {
    const req = http.request({ host: u.hostname, port: u.port, path, method, headers }, (res) => {
      const chunks: Buffer[] = [];
      res.on('data', (c: Buffer) => chunks.push(c));
      res.on('end', () => resolveReply({ status: res.statusCode ?? 0, headers: res.headers, body: Buffer.concat(chunks) }));
    });
    req.on('error', reject);
    req.end();
  });
}

beforeAll(() => {
  work = mkdtempSync(join(tmpdir(), 'golpo-packages-test-'));
  built = join(work, 'dist');
  build(built);
}, 120_000);

afterAll(() => {
  rmSync(work, { recursive: true, force: true });
});

describe('plugin package endpoints', () => {
  it('serves the archive, and `golpo-plugin verify` accepts what was fetched', async () => {
    const { url } = await start({ pluginDir: built });
    const r = await raw(url, `/plugins/${ID}.golpo`);
    expect(r.status).toBe(200);
    expect(r.headers['content-type']).toBe('application/octet-stream');
    expect(r.headers['content-length']).toBe(String(r.body.length));
    expect(r.headers['etag']).toBe(`"${createHash('sha256').update(r.body).digest('hex')}"`);
    expect(r.headers['x-content-type-options']).toBe('nosniff');
    expect(r.body.equals(readFileSync(join(built, `${ID}.golpo`)))).toBe(true);
    const file = join(work, 'fetched.golpo');
    writeFileSync(file, r.body);
    expect(verify(file)).toContain(`valid (${ID} 0.`);
  });

  it('serves the unpacked form file by file, and `golpo-plugin verify` accepts the fetched folder', async () => {
    const { url } = await start({ pluginDir: built });
    const dir = join(work, 'fetched-unpacked');
    mkdirSync(dir);
    const names = readdirSync(join(built, ID)).sort();
    expect(names).toEqual(expect.arrayContaining(['manifest.json', 'signature']));
    for (const name of names) {
      const r = await raw(url, `/plugins/${ID}/${name}`);
      expect(r.status, name).toBe(200);
      expect(r.headers['content-length']).toBe(String(r.body.length));
      writeFileSync(join(dir, name), r.body);
    }
    expect((await raw(url, `/plugins/${ID}/manifest.json`)).headers['content-type']).toBe('application/json');
    expect((await raw(url, `/plugins/${ID}/plugin.js`)).headers['content-type']).toContain('text/javascript');
    expect((await raw(url, `/plugins/${ID}/signature`)).headers['content-type']).toBe('application/octet-stream');
    expect(verify(dir)).toContain(`valid (${ID} 0.`);
  });

  it('answers HEAD with the GET headers and no body, and 304 for a matching ETag', async () => {
    const { url } = await start({ pluginDir: built });
    for (const path of [`/plugins/${ID}.golpo`, `/plugins/${ID}/manifest.json`]) {
      const get = await raw(url, path);
      const head = await raw(url, path, 'HEAD');
      expect(head.status).toBe(200);
      expect(head.body.length).toBe(0);
      expect(head.headers['content-length']).toBe(String(get.body.length));
      expect(head.headers['etag']).toBe(get.headers['etag']);
      expect(head.headers['content-type']).toBe(get.headers['content-type']);
      const again = await raw(url, path, 'GET', { 'if-none-match': String(get.headers['etag']) });
      expect(again.status).toBe(304);
      expect(again.body.length).toBe(0);
      expect((await raw(url, path, 'GET', { 'if-none-match': '"other"' })).status).toBe(200);
    }
  });

  it('refuses other methods and unknown names', async () => {
    const { url } = await start({ pluginDir: built });
    const post = await raw(url, `/plugins/${ID}.golpo`, 'POST');
    expect(post.status).toBe(405);
    expect(post.headers['allow']).toBe('GET, HEAD');
    expect((await raw(url, `/plugins/${ID}/missing.js`)).status).toBe(404);
    expect((await raw(url, `/plugins/${ID}`)).status).toBe(404);
    expect((await raw(url, `/plugins/other.golpo`)).status).toBe(404);
  });

  it('answers 404 with the build hint when no package is built', async () => {
    const { url } = await start({ pluginDir: join(work, 'nothing-here') });
    for (const path of [`/plugins/${ID}.golpo`, `/plugins/${ID}/manifest.json`]) {
      const r = await raw(url, path);
      expect(r.status).toBe(404);
      expect(r.body.toString()).toContain('build-plugin.sh');
    }
  });
});

describe('path traversal under /plugins/org.golpo.mockstore/', () => {
  it('serves nothing outside the package folder', async () => {
    const dir = join(work, 'traversal');
    cpSync(built, dir, { recursive: true });
    // Something sensitive sits beside and above the package folder.
    writeFileSync(join(dir, 'secret.txt'), 'top secret');
    writeFileSync(join(work, 'outside.txt'), 'top secret');
    symlinkSync(join(work, 'outside.txt'), join(dir, ID, 'link.json'));
    symlinkSync(join(work, 'outside.txt'), join(dir, 'link.golpo'));
    const { url } = await start({ pluginDir: dir });
    const paths = [
      `/plugins/${ID}/../secret.txt`,
      `/plugins/${ID}/../../outside.txt`,
      `/plugins/${ID}/%2e%2e/secret.txt`,
      `/plugins/${ID}/%2E%2E/secret.txt`,
      `/plugins/${ID}/.%2e/secret.txt`,
      `/plugins/${ID}/%2e%2e%2fsecret.txt`,
      `/plugins/${ID}/..%2fsecret.txt`,
      `/plugins/${ID}/..%5csecret.txt`,
      `/plugins/${ID}/..\\secret.txt`,
      `/plugins/${ID}/%2fetc%2fpasswd`,
      `/plugins/${ID}//etc/passwd`,
      `/plugins/${ID}/%00manifest.json`,
      `/plugins/${ID}/%zz`,
      `/plugins/${ID}/${join(work, 'outside.txt')}`,
      `/plugins/${ID}/link.json`,
      `/plugins/link.golpo`,
    ];
    for (const path of paths) {
      const r = await raw(url, path);
      expect(r.status, path).not.toBe(200);
      expect(r.body.toString(), path).not.toContain('top secret');
      expect(r.body.toString(), path).not.toContain('root:');
    }
    // The symbolic link is refused even where its own name is a plain file name.
    expect((await raw(url, `/plugins/${ID}/link.json`)).status).toBe(404);
    // A link in place of the archive is refused too.
    rmSync(join(dir, `${ID}.golpo`));
    symlinkSync(join(work, 'outside.txt'), join(dir, `${ID}.golpo`));
    expect((await raw(url, `/plugins/${ID}.golpo`)).status).toBe(404);
  });
});

describe('the served package is the plugin source, not a stale copy', () => {
  const source = JSON.parse(readFileSync(join(pluginSource, 'manifest.json'), 'utf8')) as { id: string; version: string };

  it('has the source manifest version and a bundle that matches its hash', () => {
    const served = JSON.parse(readFileSync(join(built, ID, 'manifest.json'), 'utf8')) as {
      id: string;
      version: string;
      bundle?: { file?: string; sha256?: string };
      keyId?: string;
    };
    expect(served.id).toBe(source.id);
    expect(served.version).toBe(source.version);
    const bundle = readFileSync(join(built, ID, served.bundle?.file ?? 'plugin.js'));
    expect(createHash('sha256').update(bundle).digest('hex')).toBe(served.bundle?.sha256);
    expect(stalePackageReason(built, join(pluginSource, 'manifest.json'))).toBeNull();
  });

  it('is signed with the TEST ONLY unknown-publisher key and never the first-party key', () => {
    const keys = (JSON.parse(readFileSync(keysFile, 'utf8')) as { keys: { label: string; keyId: string }[] }).keys;
    const keyId = (label: string): string | undefined => keys.find((k) => k.label === label)?.keyId;
    const served = JSON.parse(readFileSync(join(built, ID, 'manifest.json'), 'utf8')) as { keyId: string };
    expect(served.keyId).toBe(keyId('golpo TEST ONLY unknown publisher key'));
    expect(served.keyId).not.toBe(keyId('golpo TEST ONLY first-party key'));
  });

  it('is byte for byte what a fresh build of the source gives (both forms)', () => {
    const fresh = join(work, 'fresh');
    build(fresh);
    expect(readFileSync(join(fresh, `${ID}.golpo`)).equals(readFileSync(join(built, `${ID}.golpo`)))).toBe(true);
    for (const name of readdirSync(join(fresh, ID))) {
      expect(readFileSync(join(fresh, ID, name)).equals(readFileSync(join(built, ID, name))), name).toBe(true);
    }
    // The archive and the unpacked form hold the same manifest.
    expect(verify(join(fresh, `${ID}.golpo`))).toContain('sha256');
  }, 120_000);

  it('notices a package built from an older source', () => {
    const old = join(work, 'old');
    cpSync(built, old, { recursive: true });
    const manifestPath = join(old, ID, 'manifest.json');
    const m = JSON.parse(readFileSync(manifestPath, 'utf8')) as { version: string };
    writeFileSync(manifestPath, JSON.stringify({ ...m, version: '0.0.1-stale' }));
    expect(stalePackageReason(old, join(pluginSource, 'manifest.json'))).toContain('0.0.1-stale');
    expect(stalePackageReason(join(work, 'empty'), join(pluginSource, 'manifest.json'))).toContain('no built package');
    expect(stalePackageReason(old, join(work, 'no-source.json'))).toBeNull();
  });

  it('keeps the default package folder, when it is built, in step with the source', () => {
    if (!existsSync(join(DEFAULT_PLUGIN_DIR, ID, 'manifest.json'))) return;
    expect(stalePackageReason(DEFAULT_PLUGIN_DIR, join(pluginSource, 'manifest.json'))).toBeNull();
  });
});
