// `npm run check:policy`: fails when policy/limits.json differs from what the
// Dart generator (packages/golpo_plugin_host/tool/export_limits.dart) writes
// now, so a hand edit or a changed policy.dart cannot go unnoticed.
//
// Outside the monorepo (no packages/golpo_plugin_host next to this package,
// as in an installed or exported SDK) there is nothing to compare with: the
// check says so and passes, because the file ships with the package and the
// SDK validates its shape on load. Inside the monorepo a missing Dart
// toolchain is a FAILURE, never a silent pass.
import { spawnSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const sdkDir = join(dirname(fileURLToPath(import.meta.url)), '..');
const hostDir = join(sdkDir, '..', 'golpo_plugin_host');
const committedPath = join(sdkDir, 'policy', 'limits.json');
const regenerate = 'cd packages/golpo_plugin_host && fvm dart run tool/export_limits.dart';

if (!existsSync(join(hostDir, 'tool', 'export_limits.dart'))) {
  console.log('check:policy: skipped, the Dart generator is not part of this checkout (not the Golpo monorepo).');
  process.exit(0);
}

const usesFvm =
  existsSync(join(sdkDir, '..', '..', '.fvmrc')) && !spawnSync('fvm', ['--version'], { stdio: 'ignore' }).error;
const [command, ...prefix] = usesFvm ? ['fvm', 'dart'] : ['dart'];
const result = spawnSync(command, [...prefix, 'run', 'tool/export_limits.dart', '--stdout'], {
  cwd: hostDir,
  encoding: 'utf8',
  maxBuffer: 16 * 1024 * 1024,
});
if (result.error) {
  console.error(
    `check:policy: FAILED, cannot run ${command} (${result.error.message}). ` +
      'The Dart toolchain is required in the monorepo to verify policy/limits.json.',
  );
  process.exit(1);
}
if (result.status !== 0) {
  console.error(`check:policy: FAILED, the Dart generator exited with ${result.status}.\n${result.stderr}`);
  process.exit(1);
}
const committed = existsSync(committedPath) ? readFileSync(committedPath, 'utf8') : undefined;
if (committed !== result.stdout) {
  console.error(
    `check:policy: FAILED, packages/plugin_sdk/policy/limits.json is ${committed === undefined ? 'missing' : 'not what the generator writes'}.\n` +
      `Regenerate it (never edit by hand):\n  ${regenerate}`,
  );
  process.exit(1);
}
console.log('check:policy: policy/limits.json matches the Dart generator.');
