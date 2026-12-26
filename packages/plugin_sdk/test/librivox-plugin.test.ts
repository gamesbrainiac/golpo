// The first-party LibriVox plugin (REF-202) stays a valid SDK project: `validate` accepts its manifest, `build`
// bundles it, and the bundle exposes the search and source entry points and no account ones. The repository
// copy is never written: the build runs in a temporary copy, because `build` rewrites the manifest's hash.
import { cpSync, mkdtempSync, readdirSync, readFileSync, rmSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterAll, describe, expect, it } from 'vitest';
import { type Output, run, runAsync } from '../src/cli.js';
import { loadFixtureDir, MockHost, parseFixtureFile, PluginFault } from '../src/index.js';

interface Captured extends Output {
  stdout: string;
  stderr: string;
}

function capture(): Captured {
  const io = {
    stdout: '',
    stderr: '',
    out(text: string) {
      io.stdout += text;
    },
    err(text: string) {
      io.stderr += text;
    },
  };
  return io;
}

const PLUGIN_DIR = resolve(dirname(fileURLToPath(import.meta.url)), '../../../plugins/org.golpo.librivox');
const SOURCE_ENTRY_POINTS = ['search', 'getDetails', 'getDownload'];
const ACCOUNT_ENTRY_POINTS = ['signIn', 'signOut', 'getAccount', 'acquire'];

const scratch: string[] = [];
afterAll(() => {
  for (const dir of scratch.splice(0)) rmSync(dir, { recursive: true, force: true });
});

describe('the LibriVox reference plugin skeleton (REF-202)', () => {
  it('is accepted by golpo-plugin validate', () => {
    const io = capture();
    expect(run(['validate', PLUGIN_DIR], io), io.stdout + io.stderr).toBe(0);
  });

  it('builds into a bundle with the search and source entry points and no account entry points', async () => {
    const dir = mkdtempSync(join(tmpdir(), 'golpo-librivox-test-'));
    scratch.push(dir);
    const copy = join(dir, 'org.golpo.librivox');
    cpSync(PLUGIN_DIR, copy, {
      recursive: true,
      filter: (path) => !/(^|\/)(node_modules|dist|\.dev-keys)(\/|$)/.test(path.slice(PLUGIN_DIR.length)),
    });

    const io = capture();
    expect(await runAsync(['build', copy], io), io.stdout + io.stderr).toBe(0);

    const manifest = JSON.parse(readFileSync(join(copy, 'manifest.json'), 'utf8'));
    const bundle = readFileSync(join(copy, manifest.bundle.file as string), 'utf8');
    const host = new MockHost({ manifest, fixturesDir: join(copy, 'fixtures') });
    const engine = await host.load(bundle, { entryPoints: SOURCE_ENTRY_POINTS });
    try {
      for (const name of ACCOUNT_ENTRY_POINTS) {
        const error = await engine.call(name, []).then(
          () => undefined,
          (e: unknown) => e,
        );
        expect(error, name).toBeInstanceOf(PluginFault);
        expect((error as PluginFault).reason, name).toBe('missing-entry-point');
      }
    } finally {
      await engine.dispose();
    }
  });
});

describe('the LibriVox fixtures (REF-203)', () => {
  const FIXTURES = join(PLUGIN_DIR, 'fixtures');
  const SUPPORT = resolve(dirname(fileURLToPath(import.meta.url)), '../../../tools/test/support/librivox.js');
  const manifest = JSON.parse(readFileSync(join(PLUGIN_DIR, 'manifest.json'), 'utf8')) as { permissions: { network: string[] } };
  const files = readdirSync(FIXTURES)
    .filter((f) => f.endsWith('.json'))
    .sort();
  const MAX_BYTES = 50 * 1024;
  const API = 'https://librivox.org/api/feed/audiobooks?format=json&extended=1';
  const META = 'https://archive.org/metadata/';
  const REDIRECT_FROM = 'https://archive.org/download/dracula_librivox/dracula_01_stoker_64kb.mp3';

  // The request URL the plugin is written to send for each CASES entry (README: request URL contract).
  const CONTRACT: Record<string, string[]> = {
    titleQuery: [`${API}&limit=20&title=%5Edracula`],
    author: [`${API}&limit=20&author=Stoker`],
    pagedQuery: [`${API}&limit=20&title=%5Esynthetic-paged`, `${API}&limit=20&title=%5Esynthetic-paged&offset=20`],
    noMatches: [`${API}&limit=20&title=%5Ezzz-no-such-recording`],
    oneMalformed: [`${API}&limit=20&title=%5Eone-malformed-record`],
    htmlPage: [`${API}&limit=20&title=%5Ehtml-error-page`],
    rateLimited: [`${API}&limit=20&title=%5Erate-limited-30`],
    serverError: [`${API}&limit=20&title=%5Eserver-error`],
    cachedSearch: [`${API}&limit=20&title=%5Ecached-search`],
    uncachedOffline: [`${API}&limit=20&title=%5Euncached-offline`],
    burst: [`${API}&limit=20&title=%5Edracula`, `${API}&limit=20&title=%5Efrankenstein`],
    details12: [`${API}&id=56`],
    unknownRecording: [`${API}&id=999999999`],
    download12: [`${API}&id=56`, `${META}secret_garden_librivox`],
    downloadNoSize: [`${API}&id=10001`, `${META}secret_garden_nosize_librivox`],
    downloadMissingSection: [`${API}&id=10002`, `${META}secret_garden_missing_librivox`],
    redirectFrom: [REDIRECT_FROM],
  };

  const allowed = (host: string) =>
    manifest.permissions.network.some((p) =>
      p.startsWith('*.') ? host.split('.').length === p.split('.').length && host.endsWith(p.slice(1)) : host === p,
    );

  it('every fixture file parses with the SDK fixture loader', () => {
    expect(files.length).toBeGreaterThan(0);
    let total = 0;
    for (const f of files) total += parseFixtureFile(readFileSync(join(FIXTURES, f), 'utf8'), f).length;
    expect(loadFixtureDir(FIXTURES)).toHaveLength(total);
  });

  it('names every CASES entry of tools/test/support/librivox.js and gives it a fixture at the documented URL', () => {
    const source = readFileSync(SUPPORT, 'utf8');
    const block = source.slice(source.indexOf('export const CASES'), source.indexOf('};', source.indexOf('export const CASES')));
    // The entries that name a scenario input (strings or lists of strings); numbers are not inputs.
    const caseKeys = [...block.matchAll(/^ {2}(\w+): ['[]/gm)].map((m) => m[1]);
    expect([...caseKeys].sort()).toEqual(Object.keys(CONTRACT).sort());
    const requested = new Set(loadFixtureDir(FIXTURES).map((f) => f.request.url));
    for (const [key, urls] of Object.entries(CONTRACT)) {
      for (const url of urls) expect(requested, `${key}: ${url}`).toContain(url);
    }
  });

  it('answers the download redirect with a 302 whose Location is a dn*.ca.archive.org host', () => {
    const redirect = loadFixtureDir(FIXTURES).find((f) => f.request.url === REDIRECT_FROM);
    expect(redirect?.response?.status).toBe(302);
    const location = new URL(String(redirect?.response?.headers?.['location']));
    expect(location.protocol).toBe('https:');
    expect(location.hostname).toMatch(/^dn\d+\.ca\.archive\.org$/);
    expect(allowed(location.hostname)).toBe(true);
  });

  it('requests only HTTPS URLs on hosts the manifest allows', () => {
    for (const f of loadFixtureDir(FIXTURES)) {
      const url = new URL(f.request.url);
      expect(url.protocol, f.request.url).toBe('https:');
      expect(allowed(url.hostname), f.request.url).toBe(true);
    }
  });

  it('holds no cookie, authorization header, token or API key', () => {
    for (const f of files) {
      expect(readFileSync(join(FIXTURES, f), 'utf8').toLowerCase(), f).not.toMatch(/set-cookie|cookie|authorization|token=|api_key/);
    }
  });

  it('keeps every fixture file under the size bound', () => {
    for (const f of files) expect(statSync(join(FIXTURES, f)).size, f).toBeLessThan(MAX_BYTES);
  });

  it('documents every fixture file in the fixtures README', () => {
    const readme = readFileSync(join(FIXTURES, 'README.md'), 'utf8');
    for (const f of files) expect(readme, f).toContain(f);
  });
});
