// `npm run check:package`: the offline package check. It lists what `npm pack` would put in the SDK package
// (`npm pack --dry-run --json`; the `prepack` step builds docs-dist/ and docs-src/ first, offline) and fails when:
//   - the built docs entry (docs-dist/index.html), the Markdown sources (docs-src/README.md and a guide) or the CLI
//     are missing;
//   - a file looks like a secret (.env, key or certificate files, a `.npmrc`, an SDK signing key) or like a test
//     fixture or test (test/, test-types/, fixtures/, *.test.*, node_modules/, src/, scripts/);
//   - the package is larger than the bounds below.
// It needs no network. Run from this package (`npm run check:package`).
import { spawnSync } from 'node:child_process';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

/** Bounds, with room for growth: the package was about 1.2 MB packed and 4 MB unpacked when written. */
export const MAX_PACKED_BYTES = 4 * 1024 * 1024;
export const MAX_UNPACKED_BYTES = 12 * 1024 * 1024;
export const MAX_FILES = 500;

export const REQUIRED = [
  /^bin\/golpo-plugin\.js$/,
  /^dist\/cli\.js$/,
  /^docs-dist\/index\.html$/,
  /^docs-src\/README\.md$/,
  /^docs-src\/guides\/getting-started\.md$/,
  /^skills\/golpo-plugin\/SKILL\.md$/,
  /^engine\/golpo_qjs\.wasm$/,
];
export const FORBIDDEN = [
  [/(^|\/)\.env(\.|$)/, 'an environment file'],
  [/(^|\/)\.npmrc$/, 'an npm credentials file'],
  [/\.(pem|key|p12|pfx|jks|keystore)$/i, 'a key or certificate file'],
  [/(^|\/)id_(rsa|ed25519|ecdsa)/, 'an SSH key'],
  [/(^|\/)(secret|credentials?)[^/]*$/i, 'a file named like a secret'],
  [/(^|\/)(test|tests|test-types|fixtures|__tests__)\//, 'a test or test fixture'],
  [/\.(test|spec)\.[cm]?[jt]s$/, 'a test file'],
  [/(^|\/)node_modules\//, 'node_modules'],
  [/^(src|scripts|coverage)\//, 'a source or tooling folder that is not part of the package'],
];

/** Returns the problems found in a package listing ({ files: [{ path, size }], size, unpackedSize }). Empty when fine. */
export function checkListing(listing) {
  const problems = [];
  const paths = listing.files.map((f) => f.path);
  for (const wanted of REQUIRED) {
    if (!paths.some((p) => wanted.test(p))) problems.push(`missing from the package: a file matching ${wanted}`);
  }
  for (const path of paths.filter((p) => !p.startsWith('templates/'))) { // the project template ships its own fixtures and tests on purpose
    for (const [pattern, what] of FORBIDDEN) {
      if (pattern.test(path)) problems.push(`${path} is in the package but looks like ${what}`);
    }
  }
  if (listing.size > MAX_PACKED_BYTES) problems.push(`the package is ${listing.size} bytes, over the bound of ${MAX_PACKED_BYTES}`);
  if (listing.unpackedSize > MAX_UNPACKED_BYTES) problems.push(`the package unpacks to ${listing.unpackedSize} bytes, over the bound of ${MAX_UNPACKED_BYTES}`);
  if (paths.length > MAX_FILES) problems.push(`the package has ${paths.length} files, over the bound of ${MAX_FILES}`);
  return problems;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
  const env = { ...process.env, npm_config_offline: 'true', npm_config_audit: 'false', npm_config_fund: 'false', npm_config_update_notifier: 'false' };
  const packed = spawnSync('npm', ['pack', '--dry-run', '--json'], { cwd: root, env, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
  if (packed.status !== 0) {
    console.error(`check:package: FAILED, npm pack --dry-run exited ${packed.status}\n${packed.stdout}${packed.stderr}`);
    process.exit(1);
  }
  let listing;
  try {
    listing = JSON.parse(packed.stdout)[0];
  } catch {
    console.error(`check:package: FAILED, npm pack --json printed something else:\n${packed.stdout}`);
    process.exit(1);
  }
  const problems = checkListing(listing);
  if (problems.length > 0) {
    console.error(`check:package: FAILED\n${problems.map((p) => `  ${p}`).join('\n')}`);
    process.exit(1);
  }
  console.log(`check:package: ${listing.files.length} files, ${listing.size} bytes packed, ${listing.unpackedSize} unpacked; docs-dist and docs-src are in the package.`);
}
