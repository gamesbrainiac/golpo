// The reference plugin org.golpo.mockstore (REF-502) stays a valid SDK project: `validate` accepts the committed
// manifest in place, `build` bundles a copy (the committed manifest gets bundle.sha256 only when built, so the
// repository copy is never written), and the bundle exposes exactly the seven entry points of its capabilities.
import { spawnSync } from 'node:child_process';
import { cpSync, mkdtempSync, readdirSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runInNewContext } from 'node:vm';
import { afterAll, describe, expect, it } from 'vitest';
import { type Output, run, runAsync } from '../src/cli.js';
import { loadFixtureDir } from '../src/harness/fixtures.js';

const PLUGIN_DIR = resolve(fileURLToPath(new URL('.', import.meta.url)), '../../../plugins/org.golpo.mockstore');
const ENTRY_POINTS = ['acquire', 'getAccount', 'getDetails', 'getDownload', 'search', 'signIn', 'signOut'];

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

const roots: string[] = [];
afterAll(() => {
  for (const root of roots.splice(0)) rmSync(root, { recursive: true, force: true });
});

describe('the reference plugin org.golpo.mockstore', () => {
  it('validates as committed', () => {
    const io = capture();
    expect(run(['validate', PLUGIN_DIR], io)).toBe(0);
    expect(io.stderr).toBe('');
  });

  it('builds into exactly the seven entry points of its capabilities', async () => {
    // Build a copy: the bundle and the manifest's bundle.sha256 are written beside the manifest.
    const root = mkdtempSync(join(tmpdir(), 'golpo-mockstore-test-'));
    roots.push(root);
    const dir = join(root, 'org.golpo.mockstore');
    cpSync(PLUGIN_DIR, dir, {
      recursive: true,
      filter: (path) => !/(^|\/)(node_modules|keys|build)(\/|$)/.test(path.slice(PLUGIN_DIR.length)),
    });

    const io = capture();
    expect(await runAsync(['build', dir], io)).toBe(0);
    expect(io.stderr).toBe('');

    const manifest = JSON.parse(readFileSync(join(dir, 'manifest.json'), 'utf8')) as {
      bundle: { file: string; sha256: string };
    };
    const bundle = readFileSync(join(dir, manifest.bundle.file), 'utf8');
    // The bundle installs its entry points as enumerable globals and touches no host member at load time.
    const sandbox: Record<string, unknown> = {};
    runInNewContext(bundle, sandbox, { timeout: 5000 });
    expect(Object.keys(sandbox).sort()).toEqual(ENTRY_POINTS);
  });
});

// The recorded fixtures (REF-503): recorded from the mock store service by scripts/record-fixtures.mjs.
const FIXTURES = join(PLUGIN_DIR, 'fixtures');
const RECORDER = join(PLUGIN_DIR, 'scripts/record-fixtures.mjs');
const STORE = 'https://mock-store.golpo.test';
const PLACEHOLDER = /^(access|refresh|code)-[a-z0-9-]+$/;
const FAKE_KEY = Buffer.alloc(32, 0x11).toString('base64');
const FAKE_SIG = 'FAKE'.repeat(11).slice(0, 43);
const hasOpenssl = spawnSync('openssl', ['version']).status === 0;

type Json = Record<string, unknown>;
interface RawFixture {
  readonly request: { readonly url: string; readonly headers?: Record<string, string>; readonly body?: { form?: [string, string][]; json?: Json } };
  readonly response?: { readonly body?: { json?: Json } };
}
interface RawFile {
  readonly name: string;
  readonly text: string;
  readonly fixtures: RawFixture[];
}

function committedFiles(): RawFile[] {
  return readdirSync(FIXTURES)
    .filter((name) => name.endsWith('.json'))
    .sort()
    .map((name) => {
      const text = readFileSync(join(FIXTURES, name), 'utf8');
      return { name, text, fixtures: (JSON.parse(text) as { fixtures: RawFixture[] }).fixtures };
    });
}

describe('the mock store fixtures (REF-503)', () => {
  it('every fixture file parses with the SDK fixture loader and names every case', () => {
    const parsed = loadFixtureDir(FIXTURES);
    expect(parsed.length).toBe(committedFiles().reduce((n, f) => n + f.fixtures.length, 0));
    expect(committedFiles().map((f) => f.name)).toEqual([
      'account.json',
      'details.json',
      'faults.json',
      'library.json',
      'licence.json',
      'purchase.json',
      'refresh.json',
      'search.json',
      'sign-in.json',
      'signout.json',
    ]);
  });

  it('every request goes to https://mock-store.golpo.test', () => {
    for (const file of committedFiles()) {
      for (const fixture of file.fixtures) {
        expect(fixture.request.url.startsWith(`${STORE}/`), `${file.name}: ${fixture.request.url}`).toBe(true);
      }
    }
  });

  it('no fixture holds a real-looking secret', () => {
    for (const file of committedFiles()) {
      expect(file.text).not.toMatch(/golpo-test-password/i);
      expect(file.text).not.toMatch(/set-cookie/i);
      expect(file.text).not.toMatch(/cookie/i);
      for (const fixture of file.fixtures) {
        const auth = fixture.request.headers?.authorization;
        if (auth !== undefined) expect(auth, file.name).toMatch(/^Bearer (access|refresh)-[a-z0-9-]+$/);
        for (const [name, value] of fixture.request.body?.form ?? []) {
          if (['code', 'refresh_token', 'token'].includes(name)) expect(value, file.name).toMatch(PLACEHOLDER);
          if (name === 'code_verifier') expect(value, file.name).toBe('[REDACTED]');
        }
        for (const body of [fixture.request.body?.json, fixture.response?.body?.json]) {
          if (body === undefined || body === null) continue;
          for (const key of ['access_token', 'refresh_token', 'code']) {
            if (typeof body[key] === 'string') expect(body[key], file.name).toMatch(PLACEHOLDER);
          }
          if (typeof body.key === 'string') expect(body.key, file.name).toBe(FAKE_KEY);
        }
        for (const sig of fixture.request.url.matchAll(/sig=([^&]*)/g)) expect(sig[1], file.name).toBe(FAKE_SIG);
      }
    }
  });

  it.skipIf(!hasOpenssl)(
    'the recorded fixtures are current: two recordings are byte-identical and equal the committed files',
    () => {
      const dirs = [0, 1].map(() => {
        const dir = mkdtempSync(join(tmpdir(), 'golpo-mockstore-fixtures-'));
        roots.push(dir);
        const recording = spawnSync(process.execPath, [RECORDER, '--out', dir], { encoding: 'utf8', timeout: 240_000 });
        expect(recording.status, `${recording.stdout}${recording.stderr}`).toBe(0);
        return dir;
      });
      const committed = committedFiles();
      for (const dir of dirs) {
        expect(readdirSync(dir).filter((n) => n.endsWith('.json')).sort()).toEqual(committed.map((f) => f.name));
        for (const file of committed) expect(readFileSync(join(dir, file.name), 'utf8'), file.name).toBe(file.text);
      }
    },
    600_000,
  );
});
