// `npm run sdk-pack-check` (make sdk-pack-check): the release check of the SDK package, run on a real tarball.
//   1. `npm pack` builds the tarball into a temporary folder (the `prepack` step builds docs-dist/ and docs-src/).
//   2. The tarball is unpacked and checked with the same rules as `npm run check:package` (scripts/check-package.mjs):
//      every file must be on its ALLOWLIST, none may look like a secret, a test or a fixture, and no file may hold a
//      private-key block or internal text (scripts/public-text.mjs). Offenders are printed one per line and the check fails.
//   3. The tarball is installed into an empty temporary project, and `golpo-plugin init`, `validate` and `test
//      --conformance` run there, the way an author who installed the package would run them.
// Step 3 installs the SDK's two dependencies. It prefers the npm cache; when the cache lacks them and the network is
// not reachable, the check FAILS with a message that says so: it never passes without having run the commands.
// It never publishes and never logs in: `npm pack` and `npm install <file>` only.
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readdirSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { checkContents, checkListing } from './check-package.mjs';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const NETWORK_ERROR = /ENOTFOUND|EAI_AGAIN|ENETUNREACH|ECONNREFUSED|ETIMEDOUT|ECONNRESET|ENOTCACHED|network|offline/i;

/** @param {string} p */
const toPosix = (p) => p.split('\\').join('/');

/**
 * Every file under `dir` as { path (posix, relative), size }.
 * @param {string} dir
 * @returns {{ path: string, size: number }[]}
 */
function walk(dir) {
  /** @type {{ path: string, size: number }[]} */
  const files = [];
  /** @param {string} current */
  const visit = (current) => {
    for (const entry of readdirSync(current, { withFileTypes: true })) {
      const abs = join(current, entry.name);
      if (entry.isDirectory()) visit(abs);
      else if (entry.isFile()) files.push({ path: toPosix(relative(dir, abs)), size: statSync(abs).size });
    }
  };
  visit(dir);
  return files.sort((a, b) => (a.path < b.path ? -1 : 1));
}

/**
 * Unpacks `tarball` into `into` and checks it. Returns { files, problems } where `problems` is empty when the package
 * is fine. Throws when the tarball cannot be unpacked.
 * @param {string} tarball
 * @param {string} into
 */
export function inspectTarball(tarball, into) {
  mkdirSync(into, { recursive: true });
  const untar = spawnSync('tar', ['-xzf', tarball, '-C', into], { encoding: 'utf8' });
  if (untar.status !== 0) throw new Error(`cannot unpack ${tarball}: ${untar.stderr}`);
  const root = join(into, 'package'); // npm puts everything under package/
  const files = walk(root);
  const listing = { files, size: statSync(tarball).size, unpackedSize: files.reduce((sum, f) => sum + f.size, 0) };
  const problems = [...checkListing(listing), ...checkContents(root, files.map((f) => f.path))];
  return { files, problems, root };
}

/**
 * @param {string} command
 * @param {string[]} args
 * @param {import('node:child_process').SpawnSyncOptionsWithStringEncoding | object} options
 */
function run(command, args, options) {
  const result = spawnSync(command, args, { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024, ...options });
  return { status: result.status, out: `${result.stdout ?? ''}${result.stderr ?? ''}` };
}

function main() {
  const work = mkdtempSync(join(tmpdir(), 'golpo-sdk-pack-check-'));
  /** @param {string} message */
  const fail = (message) => {
    console.error(`sdk-pack-check: FAILED, ${message}`);
    process.exitCode = 1;
  };
  try {
    /** @type {NodeJS.ProcessEnv} */
    const env = { ...process.env, npm_config_audit: 'false', npm_config_fund: 'false', npm_config_update_notifier: 'false', npm_config_loglevel: 'notice' };
    delete env.GOLPO_PLUGIN_KEY;
    // A stale dist/ (for example with source maps from an older build) must not leak into the tarball.
    rmSync(join(packageRoot, 'dist'), { recursive: true, force: true });
    const dest = join(work, 'pack');
    mkdirSync(dest);
    const packed = run('npm', ['pack', '--silent', '--pack-destination', dest], { cwd: packageRoot, env: { ...env, npm_config_offline: 'true' } });
    if (packed.status !== 0) return fail(`npm pack exited ${packed.status}\n${packed.out}`);
    const tarball = join(dest, packed.out.trim().split('\n').pop() ?? '');

    const { files, problems } = inspectTarball(tarball, join(work, 'unpacked'));
    if (problems.length > 0) return fail(`the tarball has ${problems.length} problem(s):\n${problems.map((p) => `  ${p}`).join('\n')}`);
    console.log(`sdk-pack-check: ${files.length} files, all on the allowlist, no secrets, no internal text; ${statSync(tarball).size} bytes packed.`);

    // Step 3: install the tarball into an empty project and run the commands an author runs.
    const project = join(work, 'empty-project');
    mkdirSync(project);
    writeFileSync(join(project, 'package.json'), `${JSON.stringify({ name: 'sdk-pack-check-project', version: '0.0.0', private: true }, null, 2)}\n`);
    /** @param {string} cwd */
    const install = (cwd) => {
      const result = run('npm', ['install', '--save-dev', '--prefer-offline', tarball], { cwd, env });
      if (result.status === 0) return true;
      if (NETWORK_ERROR.test(result.out)) {
        fail(
          `npm could not install the tarball's dependencies (esbuild, markdown-it): they are not in the npm cache and the network is not reachable.\n` +
            `Run \`npm ci\` in packages/plugin_sdk while online (it fills the cache), then run this check again. This check never passes without installing and running the CLI.\n${result.out}`,
        );
      } else {
        fail(`npm install of the tarball exited ${result.status}\n${result.out}`);
      }
      return false;
    };
    if (!install(project)) return;
    const bin = join(project, 'node_modules', '.bin', 'golpo-plugin');
    /**
     * @param {string} cwd
     * @param {string[]} args
     */
    const step = (cwd, args) => {
      console.log(`$ golpo-plugin ${args.join(' ')}`);
      const result = run(bin, args, { cwd, env });
      if (result.status !== 0) {
        fail(`\`golpo-plugin ${args.join(' ')}\` exited ${result.status} in the installed package\n${result.out}`);
        return false;
      }
      return true;
    };
    if (!step(project, ['init', 'sample', '--id', 'org.example.sample', '--name', 'Sample'])) return;
    const plugin = join(project, 'sample');
    if (!install(plugin)) return;
    for (const args of [['validate'], ['build'], ['test', '--conformance']]) if (!step(plugin, args)) return;
    console.log('sdk-pack-check: PASS, the installed package ran init, validate, build and test --conformance.');
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) main();
