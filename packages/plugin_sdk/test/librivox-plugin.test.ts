// The first-party LibriVox plugin (REF-202) stays a valid SDK project: `validate` accepts its manifest, `build`
// bundles it, and the bundle exposes the search and source entry points and no account ones. The repository
// copy is never written: the build runs in a temporary copy, because `build` rewrites the manifest's hash.
import { cpSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterAll, describe, expect, it } from 'vitest';
import { type Output, run, runAsync } from '../src/cli.js';
import { MockHost, PluginFault } from '../src/index.js';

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
