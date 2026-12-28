// The files the device journeys read from the repository (made-up audio, recorded plugin answers, TEST
// ONLY certificate keys, fonts), written as ONE JSON file of path to base64 into the asset folder of the
// test copy (`e2e` in app/android/app/build.gradle.kts). A phone has no checkout, so the journeys unpack
// it and run inside that copy of the tree (app/integration_test/e2e/runner.dart). Only the test copy has it.
// `make e2e-ios` writes the same file into the test copy's folder on the simulator.
//
//   node tools/e2e-android/fixtures.mjs [OUTPUT_FILE]
//
// E2E_MADE_FIXTURES: files of this run only, as JSON { path in the tree: file } (run.mjs: the voice of `listening`).
import { mkdirSync, readdirSync, readFileSync, realpathSync, statSync, writeFileSync } from 'node:fs';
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
  'packages/golpo_core/test/fixtures/listening/journey.txt',
  'packages/golpo_plugin_host/test/fixtures/conformance',
  'packages/golpo_plugin_host/test/fixtures/tls',
];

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
  return out;
}

/** `made`: files of this run only, { path in the tree: file }. */
export function writeFixtures(target = join(repoRoot, FIXTURES_ASSET), made = {}) {
  mkdirSync(dirname(target), { recursive: true });
  const files = collectFixtures();
  for (const [path, file] of Object.entries(made)) files[path] = readFileSync(file).toString('base64');
  writeFileSync(target, JSON.stringify(files));
  return target;
}

if (process.argv[1] && realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)) writeFixtures(process.argv[2], JSON.parse(process.env.E2E_MADE_FIXTURES || '{}'));
