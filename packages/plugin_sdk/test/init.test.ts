// `golpo-plugin init` (REF-110): the generated project validates, builds and passes the conformance suite
// with no network, through the same CLI entry the bin uses; the options, refusals and file list are exact.
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import dns from 'node:dns';
import net from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { type Output, run, runAsync } from '../src/cli.js';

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

/** Every file under `dir` as a sorted, `/`-separated relative path. */
function listFiles(dir: string, prefix = ''): string[] {
  return readdirSync(join(dir, prefix), { withFileTypes: true })
    .flatMap((entry) => {
      const rel = prefix === '' ? entry.name : `${prefix}/${entry.name}`;
      return entry.isDirectory() ? listFiles(dir, rel) : [rel];
    })
    .sort();
}

const readText = (dir: string, rel: string): string => readFileSync(join(dir, ...rel.split('/')), 'utf8');

const EXPECTED_FILES = [
  '.agents/skills/golpo-plugin/SKILL.md',
  '.claude/skills/golpo-plugin/SKILL.md',
  '.gitignore',
  'README.md',
  'conformance.json',
  'fixtures/sample.json',
  'manifest.json',
  'package.json',
  'src/golpo-grants.d.ts',
  'src/index.ts',
  'tsconfig.json',
];

// Each test makes its own temporary root and removes it, so nothing is left behind even when a test fails.
const roots: string[] = [];
const everyRoot: string[] = [];
function tempRoot(): string {
  const root = mkdtempSync(join(tmpdir(), 'golpo-init-test-'));
  roots.push(root);
  everyRoot.push(root);
  return root;
}

afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
  for (const root of roots.splice(0)) rmSync(root, { recursive: true, force: true });
});

describe('golpo-plugin init', () => {
  it('scaffolds a project that validates, builds and passes the conformance suite offline', async () => {
    const root = tempRoot();
    const dir = join(root, 'org.example.books');

    // The machine has no network: any attempt to reach it fails the test. Proxies point at a closed port, the
    // global fetch and the socket and DNS entry points of this process throw, and the suite answers every
    // host.fetch from its fixtures (bundle.fixtures) instead of the network.
    vi.stubEnv('HTTP_PROXY', 'http://127.0.0.1:9');
    vi.stubEnv('HTTPS_PROXY', 'http://127.0.0.1:9');
    vi.stubEnv('npm_config_offline', 'true');
    const fetchSpy = vi.fn(() => Promise.reject(new Error('network is disabled in this test')));
    vi.stubGlobal('fetch', fetchSpy);
    const connectSpy = vi.spyOn(net.Socket.prototype, 'connect').mockImplementation(() => {
      throw new Error('network is disabled in this test');
    });
    const lookupSpy = vi.spyOn(dns, 'lookup').mockImplementation((() => {
      throw new Error('network is disabled in this test');
    }) as unknown as typeof dns.lookup);

    const init = capture();
    expect(run(['init', dir, '--capabilities', 'search'], init)).toBe(0);
    expect(init.stderr).toBe('');

    const validate = capture();
    expect(run(['validate', dir], validate)).toBe(0);

    const build = capture();
    expect(await runAsync(['build', dir], build)).toBe(0);
    expect(build.stderr).toBe('');
    expect(existsSync(join(dir, 'plugin.js'))).toBe(true);

    const test = capture();
    expect(await runAsync(['test', '--conformance', dir], test)).toBe(0);
    expect(test.stdout).toMatch(/Conformant: \d+ passed, 0 failed/);

    expect(fetchSpy).not.toHaveBeenCalled();
    expect(connectSpy).not.toHaveBeenCalled();
    expect(lookupSpy).not.toHaveBeenCalled();
  });

  it('writes the given --id and --name into the manifest and package.json', () => {
    const root = tempRoot();
    const dir = join(root, 'project');
    const io = capture();
    expect(run(['init', dir, '--id', 'org.example.custom', '--name', 'Custom "Quoted" Name'], io)).toBe(0);

    const manifest = JSON.parse(readText(dir, 'manifest.json')) as { id: string; name: string; capabilities: string[] };
    expect(manifest.id).toBe('org.example.custom');
    expect(manifest.name).toBe('Custom "Quoted" Name');
    expect(manifest.capabilities).toEqual(['search']);
    expect((JSON.parse(readText(dir, 'package.json')) as { name: string }).name).toBe('org.example.custom');
  });

  it('refers to the SDK by its package name and writes no absolute path of this machine', () => {
    const dir = join(tempRoot(), 'portable');
    expect(run(['init', dir, '--id', 'org.example.portable'], capture())).toBe(0);
    const pkg = JSON.parse(readText(dir, 'package.json')) as { scripts: Record<string, string>; devDependencies: Record<string, string> };
    expect(Object.keys(pkg.devDependencies)).toEqual(['@golpoaudio/plugin-sdk']);
    expect(pkg.scripts['build']).toBe('golpo-plugin build');
    for (const rel of ['package.json', 'tsconfig.json']) {
      expect(readText(dir, rel)).not.toMatch(/(^|["'\s])(\/|[A-Za-z]:\\)[^"'\s]*(plugin_sdk|node)/);
    }
    expect((JSON.parse(readText(dir, 'tsconfig.json')) as { compilerOptions: Record<string, unknown> }).compilerOptions['paths']).toBeUndefined();
  });

  it('takes the id from the directory name and capitalises the last id segment as the default name', () => {
    const root = tempRoot();
    const dir = join(root, 'org.example.books');
    expect(run(['init', dir], capture())).toBe(0);
    const manifest = JSON.parse(readText(dir, 'manifest.json')) as { id: string; name: string };
    expect(manifest.id).toBe('org.example.books');
    expect(manifest.name).toBe('Books');
  });

  it('refuses an invalid id with the app error for id, exits 1 and creates nothing', () => {
    const root = tempRoot();
    const dir = join(root, 'my-plugin');
    const io = capture();
    expect(run(['init', dir, '--id', 'My Plugin'], io)).toBe(1);
    expect(io.stderr).toContain('manifest.invalid-field');
    expect(io.stderr).toContain('id');
    expect(io.stdout).toBe('');
    expect(existsSync(dir)).toBe(false);
  });

  it('asks for --id when the directory name is not a valid id, and creates nothing', () => {
    const root = tempRoot();
    const dir = join(root, 'My Plugin');
    const io = capture();
    expect(run(['init', dir], io)).toBe(1);
    expect(io.stderr).toContain('manifest.invalid-field');
    expect(io.stderr).toContain('--id');
    expect(existsSync(dir)).toBe(false);
  });

  it('refuses an existing non-empty directory, names it and leaves it untouched', () => {
    const root = tempRoot();
    const dir = join(root, 'org.example.books');
    mkdirSync(dir);
    writeFileSync(join(dir, 'keep.txt'), 'existing content\n');
    writeFileSync(join(dir, 'manifest.json'), '{"mine": true}\n');
    const before = listFiles(dir);
    const io = capture();
    expect(run(['init', dir], io)).toBe(1);
    expect(io.stderr).toContain('org.example.books');
    expect(listFiles(dir)).toEqual(before);
    expect(readText(dir, 'keep.txt')).toBe('existing content\n');
    expect(readText(dir, 'manifest.json')).toBe('{"mine": true}\n');
  });

  it('refuses a path that is a file, not a directory', () => {
    const root = tempRoot();
    const file = join(root, 'plugin');
    writeFileSync(file, 'not a directory\n');
    const io = capture();
    expect(run(['init', file, '--id', 'org.example.plugin'], io)).toBe(1);
    expect(io.stderr).toContain('plugin');
    expect(readText(root, 'plugin')).toBe('not a directory\n');
  });

  it('accepts an existing empty directory', () => {
    const root = tempRoot();
    const dir = join(root, 'empty');
    mkdirSync(dir);
    const io = capture();
    expect(run(['init', dir, '--id', 'org.example.empty'], io)).toBe(0);
    expect(listFiles(dir)).toEqual(EXPECTED_FILES);
  });

  it('places the packaged golpo-plugin skill, byte for byte, where each agent tool looks for it', () => {
    const dir = join(tempRoot(), 'org.example.books');
    expect(run(['init', dir], capture())).toBe(0);
    const source = readFileSync(new URL('../skills/golpo-plugin/SKILL.md', import.meta.url), 'utf8');
    expect(source).toMatch(/^---\nname: golpo-plugin\ndescription: .+\n---\n/);
    expect(readText(dir, '.claude/skills/golpo-plugin/SKILL.md')).toBe(source);
    expect(readText(dir, '.agents/skills/golpo-plugin/SKILL.md')).toBe(source);
  });

  it('creates exactly the expected files and lists them, then the next commands', () => {
    const root = tempRoot();
    const dir = join(root, 'org.example.books');
    const io = capture();
    expect(run(['init', dir], io)).toBe(0);
    expect(listFiles(dir)).toEqual(EXPECTED_FILES);
    for (const rel of EXPECTED_FILES) expect(io.stdout).toContain(`  ${rel}`);
    expect(io.stdout).toContain('npm run validate');
    expect(io.stdout).toContain('npm run build');
    expect(io.stdout).toContain('npm run test');
    // Files are plain: normal permissions, no executable bit.
    for (const rel of EXPECTED_FILES) {
      expect(statSync(join(dir, ...rel.split('/'))).mode & 0o111).toBe(0);
    }
  });

  it('produces identical files on two runs with the same options', () => {
    const root = tempRoot();
    const a = join(root, 'a');
    const b = join(root, 'b');
    expect(run(['init', a, '--id', 'org.example.same', '--name', 'Same'], capture())).toBe(0);
    expect(run(['init', b, '--id', 'org.example.same', '--name', 'Same'], capture())).toBe(0);
    expect(listFiles(a)).toEqual(listFiles(b));
    for (const rel of EXPECTED_FILES) expect(readText(a, rel)).toBe(readText(b, rel));
  });

  it('leaves no temporary directory behind from the tests above', () => {
    expect(everyRoot.length).toBeGreaterThan(0);
    for (const root of everyRoot) expect(existsSync(root)).toBe(false);
  });
});
