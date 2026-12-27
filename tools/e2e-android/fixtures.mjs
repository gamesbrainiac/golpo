// The files the device journeys read from the repository (made-up audio, recorded plugin answers, TEST
// ONLY certificate keys, fonts), written as ONE JSON file of path to base64 into the asset folder of the
// test copy (`e2e` in app/android/app/build.gradle.kts). A phone has no checkout, so the journeys unpack
// it and run inside that copy of the tree (app/integration_test/e2e/runner.dart). Only the test copy has it.
// `make e2e-ios` writes the same file into the test copy's folder on the simulator.
//
//   node tools/e2e-android/fixtures.mjs [OUTPUT_FILE]
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, realpathSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

export const repoRoot = join(dirname(fileURLToPath(import.meta.url)), '..', '..');

/** Files, and folders taken whole, relative to the repository. */
export const FIXTURES = [
  'app/assets/fonts/Sora.ttf',
  'app/assets/fonts/Inter.ttf',
  'app/android/app/src/main/res/xml',
  'packages/golpo_core/test/fixtures/audio',
  'packages/golpo_core/test/fixtures/companion/dracula-shortened.epub',
  'packages/golpo_plugin_host/test/fixtures/conformance',
  'packages/golpo_plugin_host/test/fixtures/tls',
];

/**
 * Project Gutenberg, which the companion text journey uses and no finished version has. While the app's bundle is that of a
 * release, it is not in there: then it is built from its sources, signed with the TEST ONLY key, into this folder of the copy.
 */
const GUTENBERG = 'org.golpo.gutenberg';
export const DEVELOPMENT_PLUGINS = 'development-plugins';

/** Builds the plugin [id] for development into a new temporary folder (package and index.json) and answers the folder. */
export function buildDevelopmentPlugin(id, root = repoRoot) {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-development-plugin-'));
  const { RELEASE: _, ...env } = process.env;
  const r = spawnSync('sh', [join(root, 'tools/bundle-plugins.sh'), id], { env: { ...env, GOLPO_BUNDLE_OUT_DIR: dir }, encoding: 'utf8' });
  if (r.status === 0) return dir;
  rmSync(dir, { recursive: true });
  throw new Error(`${id} could not be built for development: ${r.stderr}`);
}

function developmentPlugins(root) {
  if (existsSync(join(root, `app/assets/plugins/${GUTENBERG}.golpo`))) return {};
  const dir = buildDevelopmentPlugin(GUTENBERG, root);
  const files = readdirSync(dir).map((name) => [`${DEVELOPMENT_PLUGINS}/${name}`, readFileSync(join(dir, name)).toString('base64')]);
  rmSync(dir, { recursive: true });
  return Object.fromEntries(files);
}

/** Where Gradle takes it from: `flutter_assets/` inside an APK is what Flutter's asset bundle reads. */
export const FIXTURES_ASSET = 'app/build/e2e/assets/flutter_assets/e2e/fixtures.json';

function filesUnder(path) {
  if (!statSync(path).isDirectory()) return [path];
  return readdirSync(path).sort().flatMap((name) => filesUnder(join(path, name)));
}

export function collectFixtures(root = repoRoot) {
  const out = {};
  for (const entry of FIXTURES) {
    for (const file of filesUnder(join(root, entry))) out[relative(root, file)] = readFileSync(file).toString('base64');
  }
  return { ...out, ...developmentPlugins(root) };
}

export function writeFixtures(target = join(repoRoot, FIXTURES_ASSET)) {
  mkdirSync(dirname(target), { recursive: true });
  writeFileSync(target, JSON.stringify(collectFixtures()));
  return target;
}

if (process.argv[1] && realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)) writeFixtures(process.argv[2]);
