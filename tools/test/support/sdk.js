import { spawnSync } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';

// Helpers for the @plugin-sdk step definitions. They drive the `golpo-plugin` CLI of
// packages/plugin_sdk (scaffolded by REF-102) inside a throwaway plugin project. Nothing here
// runs for deferred scenarios; a step that needs the CLI before it exists fails with
// SDK_NOT_BUILT instead of crashing the runner. Manifest, fixture and flag shapes written below
// are provisional until the implementing task (REF-1xx named in each feature) fixes them.

export const SDK_NOT_BUILT = 'golpo-plugin CLI not built yet';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
export const sdkDir = join(root, 'packages/plugin_sdk');

/** Absolute path of the CLI entry, from the SDK's package.json `bin`, or the default. */
export function cliPath() {
  let rel = 'bin/golpo-plugin.js';
  const pkg = join(sdkDir, 'package.json');
  if (existsSync(pkg)) {
    const bin = JSON.parse(readFileSync(pkg, 'utf8')).bin;
    rel = typeof bin === 'string' ? bin : (bin?.['golpo-plugin'] ?? rel);
  }
  return join(sdkDir, rel);
}

let sdkBuilt = false;

/**
 * Compiles the SDK (src/ to dist/, which the bin runs) once per test run, so scenarios always
 * exercise the current sources. Needs the SDK's dev dependencies (make setup).
 */
function buildSdk() {
  if (sdkBuilt) return;
  const tsc = join(sdkDir, 'node_modules/.bin/tsc');
  if (!existsSync(tsc)) throw new Error(`${SDK_NOT_BUILT}: run npm --prefix packages/plugin_sdk ci (make setup)`);
  const r = spawnSync(tsc, ['-p', 'tsconfig.build.json'], { cwd: sdkDir, encoding: 'utf8' });
  if (r.status !== 0) throw new Error(`building packages/plugin_sdk failed:\n${r.stdout}${r.stderr}`);
  sdkBuilt = true;
}

/** Throws a clear error unless the SDK package and its CLI exist; builds the CLI first. */
export function requireCli() {
  if (!existsSync(cliPath())) throw new Error(`${SDK_NOT_BUILT}: ${cliPath()} does not exist`);
  buildSdk();
  return cliPath();
}

/**
 * Calls `entry` of the scenario's test plugin in the SDK's harness engine (REF-111) and records
 * the result like a command. The bundle is the registered entries as global functions of a
 * classic script, which is how the app's sandbox finds entry points.
 */
export function runHarness(world, entry, args = [{ query: 'harness' }, null], { record } = {}) {
  const s = sdk(world);
  buildSdk();
  const bundle = Object.entries(s.entries)
    .map(([name, impl]) => `var ${name} = ${impl};`)
    .join('\n');
  world.writeFile('harness/bundle.js', `${bundle}\n`);
  const runner = join(dirname(fileURLToPath(import.meta.url)), 'harness-call.mjs');
  // The host is the SDK's mock host (REF-113) for the project's manifest: its grants, host.fetch from ./fixtures
  // (REF-112), fake storage, secure storage and settings. Without a manifest, a plugin that declares nothing.
  const manifestFile = join(world.repoDir, 'manifest.json');
  world.writeFile(
    'harness/options.json',
    JSON.stringify({
      ...(existsSync(manifestFile) ? { manifest: JSON.parse(readFileSync(manifestFile, 'utf8')) } : {}),
      fixturesDir: join(world.repoDir, 'fixtures'),
      ...(record ? { record } : {}),
    }),
  );
  const extra = [join(world.repoDir, 'harness/options.json')];
  const result = world.run(process.execPath, [
    runner,
    join(sdkDir, 'dist/index.js'),
    join(world.repoDir, 'harness/bundle.js'),
    entry,
    JSON.stringify(args),
    ...extra,
  ]);
  s.results.push({ command: `harness ${entry}`, ...result });
  return result;
}

/** Name the SDK package is imported by in plugin sources. */
export function sdkImportName() {
  const pkg = join(sdkDir, 'package.json');
  return existsSync(pkg) ? JSON.parse(readFileSync(pkg, 'utf8')).name : '@golpoaudio/plugin-sdk';
}

/** Split a command line into arguments, honouring single and double quotes. */
export function splitArgs(command) {
  return [...command.matchAll(/"([^"]*)"|'([^']*)'|(\S+)/g)].map((m) => m[1] ?? m[2] ?? m[3]);
}

/** Per-scenario SDK state hung off the world; creates the project directory on first use. */
export function sdk(world) {
  if (!world.sdk) world.sdk = { entries: {}, env: {}, results: [], preamble: '' };
  if (!world.repoDir) world.createFixtureRepo();
  return world.sdk;
}

/** Environment that makes any network use fail fast (offline machine). */
export const OFFLINE_ENV = {
  HTTP_PROXY: 'http://127.0.0.1:9',
  HTTPS_PROXY: 'http://127.0.0.1:9',
  http_proxy: 'http://127.0.0.1:9',
  https_proxy: 'http://127.0.0.1:9',
  NO_PROXY: '',
  npm_config_offline: 'true',
};

export const baseManifest = () => ({
  id: 'org.example.books',
  name: 'Example Books',
  version: '1.0.0',
  author: { name: 'Example Author' },
  description: 'A sample plugin.',
  apiVersion: '1.0',
  capabilities: ['search'],
  permissions: { network: ['example.org'], secureStorage: false },
  bundle: { file: 'plugin.js', sha256: '' },
});

export function readManifest(world) {
  return JSON.parse(readFileSync(join(world.repoDir, 'manifest.json'), 'utf8'));
}

export function editManifest(world, edit) {
  sdk(world);
  const m = readManifest(world);
  edit(m);
  world.writeFile('manifest.json', JSON.stringify(m, null, 2) + '\n');
}

/** Entry-point implementations that type-check against the SDK types (REF-104: the contract shapes are required). */
export const GOOD_ENTRIES = {
  search: `async (query, page) => ({ items: [{ id: 'b1', title: 'A Book', authors: ['An Author'], availability: 'free' }], nextPage: null })`,
  getDetails: `async (id) => ({ id, title: 'A Book', authors: ['An Author'], availability: 'free', description: 'A book.' })`,
  getDownload: `async (id) => ({ files: [{ url: 'https://example.org/book.mp3', sizeBytes: 1, mimeType: 'audio/mpeg' }] })`,
  signIn: `async () => {}`,
  signOut: `async () => {}`,
  getAccount: `async () => ({ signedIn: false })`,
  acquire: `async (id, method, options) => ({ status: 'owned' })`,
  lookupMetadata: `async (query) => []`,
  pushProgress: `async (entries) => ({ accepted: entries.length })`,
  pullProgress: `async (since) => []`,
  searchTexts: `async (query, page) => ({ items: [] })`,
  getTextDownload: `async (id, format) => ({ file: { url: 'https://example.org/book.txt' }, format })`,
};

/** The entry points each capability requires (host-api-v1.md section 2; the SDK's drift test keeps its own copy equal). */
export const CAPABILITY_ENTRY_POINTS = {
  search: ['search', 'getDetails'],
  source: ['getDownload'],
  account: ['signIn', 'signOut', 'getAccount', 'acquire'],
  metadata: ['lookupMetadata'],
  'progress-sync': ['pushProgress', 'pullProgress'],
  texts: ['searchTexts', 'getTextDownload'],
};

/** Valid implementations of every entry point the capabilities require. */
export function defaultEntries(capabilities) {
  return Object.fromEntries(capabilities.flatMap((c) => CAPABILITY_ENTRY_POINTS[c] ?? []).map((name) => [name, GOOD_ENTRIES[name]]));
}

const literal = (value) => JSON.stringify(value);

/**
 * Write src/index.ts from the entries registered on the world. The declaration given to `definePlugin` and the
 * project's `GolpoHostGrants` (src/golpo-grants.d.ts) are written from manifest.json, which is how an author keeps
 * the three equal.
 */
export function writeSource(world) {
  const s = sdk(world);
  const m = readManifest(world);
  const permissions = {
    ...(m.permissions?.network === undefined ? {} : { network: m.permissions.network }),
    ...(m.permissions?.secureStorage === undefined ? {} : { secureStorage: m.permissions.secureStorage }),
    ...(m.permissions?.signIn === undefined ? {} : { signIn: m.permissions.signIn }),
  };
  const declaration = { apiVersion: m.apiVersion, capabilities: m.capabilities, permissions };
  const grants = [
    `apiVersion: ${literal(m.apiVersion)};`,
    ...((m.permissions?.network ?? []).length > 0 ? ['network: true;'] : []),
    ...(m.permissions?.secureStorage === true ? ['secureStorage: true;'] : []),
    ...(m.capabilities.includes('account') ? ['account: true;'] : []),
  ];
  world.writeFile('src/golpo-grants.d.ts', `interface GolpoHostGrants {\n  ${grants.join('\n  ')}\n}\n`);
  const body = Object.entries(s.entries)
    .map(([name, impl]) => `  ${name}: ${impl},`)
    .join('\n');
  world.writeFile(
    'src/index.ts',
    `import { definePlugin } from '${sdkImportName()}';\n${s.preamble}\nexport default definePlugin(${literal(declaration)}, {\n${body}\n});\n`,
  );
}

/** Create a plugin project (manifest, tsconfig, source) declaring `capabilities`. */
export function createProject(world, capabilities) {
  const s = sdk(world);
  const m = baseManifest();
  m.capabilities = capabilities;
  if (capabilities.includes('account')) {
    // The account capability needs sign-in hosts, which the network list must match.
    m.permissions.network.push('login.example.org');
    m.permissions.signIn = ['login.example.org'];
  }
  world.writeFile('manifest.json', JSON.stringify(m, null, 2) + '\n');
  const name = sdkImportName();
  world.writeFile(
    'tsconfig.json',
    JSON.stringify(
      {
        compilerOptions: {
          strict: true,
          noEmit: true,
          target: 'ES2020',
          module: 'ESNext',
          moduleResolution: 'Bundler',
          skipLibCheck: true,
          paths: {
            [name]: [sdkDir],
            [`${name}/host`]: [join(sdkDir, 'types/host.d.ts')],
            [`${name}/entry-points`]: [join(sdkDir, 'types/entry-points.d.ts')],
          },
        },
        include: ['src'],
      },
      null,
      2,
    ),
  );
  s.entries = defaultEntries(capabilities);
  s.preamble = '';
  writeSource(world);
}

/** Run `golpo-plugin ...` (a full command line) in the project; records the result. */
export function runCli(world, command, { env = {} } = {}) {
  const s = sdk(world);
  const args = splitArgs(command);
  assert.equal(args[0], 'golpo-plugin', `expected a golpo-plugin command, got ${command}`);
  const result = world.run(process.execPath, [requireCli(), ...args.slice(1)], { env: { ...s.env, ...env } });
  s.results.push({ command, ...result });
  return result;
}

/** Run an arbitrary executable in the project with the scenario environment. */
export function runTool(world, command, args, { cwd } = {}) {
  const s = sdk(world);
  const r = spawnSync(command, args, { cwd: cwd ?? world.repoDir, encoding: 'utf8', env: { ...process.env, ...s.env } });
  world.result = { code: r.status ?? -1, stdout: r.stdout ?? '', stderr: r.stderr ?? '' };
  s.results.push({ command: [command, ...args].join(' '), ...world.result });
  return world.result;
}

export const output = (world) => world.result.stdout + world.result.stderr;

export function sha256File(path) {
  return spawnSync('shasum', ['-a', '256', path], { encoding: 'utf8' }).stdout.split(' ')[0];
}

export function bundlePath(world) {
  return join(world.repoDir, readManifest(world).bundle.file);
}

/** Flip the last byte of the bundle inside a .golpo zip (uses the system unzip and zip). */
export function tamperPackage(world, packageName) {
  const pkg = join(world.repoDir, packageName);
  const work = mkdtempSync(join(tmpdir(), 'golpo-tamper-'));
  const sh = (cmd, args, cwd) => {
    const r = spawnSync(cmd, args, { cwd, encoding: 'utf8' });
    assert.equal(r.status, 0, `${cmd} failed: ${r.stderr}`);
    return r.stdout;
  };
  try {
    sh('unzip', ['-q', pkg, '-d', work], world.repoDir);
    const names = sh('unzip', ['-Z1', pkg], world.repoDir).split('\n').filter(Boolean);
    const manifest = JSON.parse(readFileSync(join(work, 'manifest.json'), 'utf8'));
    const file = join(work, manifest.bundle.file);
    const bytes = readFileSync(file);
    bytes[bytes.length - 1] ^= 0x01;
    writeFileSync(file, bytes);
    rmSync(pkg);
    sh('zip', ['-X', '-q', pkg, ...names], work);
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
}
