// The reference plugin org.golpo.mockstore (REF-502) stays a valid SDK project: `validate` accepts the committed
// manifest in place, `build` bundles a copy (the committed manifest gets bundle.sha256 only when built, so the
// repository copy is never written), and the bundle exposes exactly the seven entry points of its capabilities.
import { cpSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runInNewContext } from 'node:vm';
import { afterAll, describe, expect, it } from 'vitest';
import { type Output, run, runAsync } from '../src/cli.js';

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
