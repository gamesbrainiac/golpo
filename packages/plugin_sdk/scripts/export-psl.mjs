// Generates policy/public-suffix.json from the app's Public Suffix List
// snapshot, and (with --check) fails when the committed copy differs.
//
//   node scripts/export-psl.mjs            write policy/public-suffix.json
//   node scripts/export-psl.mjs --check    `npm run check:psl`: compare, never write
//
// The source of truth is packages/golpo_core/lib/src/plugins/psl/
// public_suffix_list.g.dart (refreshed by tools/psl/update-psl.sh), the very
// data the app's DomainAllowlist reads. The SDK copy is derived from that file
// byte for byte (the two rule blocks, the provenance), never maintained by
// hand and never taken from an npm package that could hold another list
// version. `golpo-plugin validate` and the app therefore apply the same public
// suffix rules.
//
// Outside the monorepo (no golpo_core next to this package) there is nothing
// to compare with: --check says so and passes, because the JSON ships with the
// package and the SDK validates its shape on load. Inside the monorepo a
// missing source is a failure.
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const sdkDir = join(dirname(fileURLToPath(import.meta.url)), '..');
const sourcePath = join(sdkDir, '..', 'golpo_core', 'lib', 'src', 'plugins', 'psl', 'public_suffix_list.g.dart');
const outPath = join(sdkDir, 'policy', 'public-suffix.json');
const check = process.argv.includes('--check');

/** The text of a Dart raw triple-quoted string constant. */
function rawBlock(source, name) {
  const match = new RegExp(`const ${name} = r'''\\n([\\s\\S]*?)'''`).exec(source);
  if (match === null) throw new Error(`${name} not found in ${sourcePath}`);
  return match[1];
}

function constant(source, name) {
  const match = new RegExp(`const ${name} =\\s*'([^']*)'`).exec(source);
  if (match === null) throw new Error(`${name} not found in ${sourcePath}`);
  return match[1];
}

function generate() {
  const source = readFileSync(sourcePath, 'utf8');
  const doc = {
    format: 1,
    generatedFrom: 'packages/golpo_core/lib/src/plugins/psl/public_suffix_list.g.dart',
    source: constant(source, 'pslSnapshotSource'),
    date: constant(source, 'pslSnapshotDate'),
    sha256: constant(source, 'pslSnapshotSha256'),
    icannRules: rawBlock(source, 'pslIcannRules'),
    privateRules: rawBlock(source, 'pslPrivateRules'),
  };
  return `${JSON.stringify(doc, null, 2)}\n`;
}

if (!existsSync(sourcePath)) {
  if (check) {
    console.log('check:psl: skipped, the app snapshot is not part of this checkout (not the Golpo monorepo).');
    process.exit(0);
  }
  console.error(`export-psl: ${sourcePath} not found`);
  process.exit(1);
}

const generated = generate();
if (!check) {
  writeFileSync(outPath, generated);
  console.log(`export-psl: wrote ${outPath}`);
} else {
  const committed = existsSync(outPath) ? readFileSync(outPath, 'utf8') : undefined;
  if (committed !== generated) {
    console.error(
      `check:psl: FAILED, packages/plugin_sdk/policy/public-suffix.json is ${committed === undefined ? 'missing' : 'not what the generator writes from the app snapshot'}.\n` +
        'Regenerate it (never edit by hand):\n  cd packages/plugin_sdk && node scripts/export-psl.mjs',
    );
    process.exit(1);
  }
  console.log('check:psl: policy/public-suffix.json matches the app snapshot.');
}
