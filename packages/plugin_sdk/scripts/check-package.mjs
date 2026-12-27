// `npm run check:package`: the offline package check. It lists what `npm pack` would put in the SDK package
// (`npm pack --dry-run --json`; the `prepack` step builds docs-dist/ and docs-src/ first, offline) and fails when:
//   - the built docs entry (docs-dist/index.html), the Markdown sources (docs-src/README.md and a guide) or the CLI
//     are missing;
//   - a file looks like a secret (.env, key or certificate files, a `.npmrc`, an SDK signing key) or like a test
//     fixture or test (test/, test-types/, fixtures/, *.test.*, node_modules/, src/, scripts/);
//   - a file is outside the ALLOWLIST below (every shipped file must match one pattern: no source maps, which point
//     at a src/ folder that is not shipped; no internal docs);
//   - the package is larger than the bounds below.
// `checkContents` also looks inside the files for private-key blocks and for internal text (public-text.mjs). `npm run sdk-pack-check` (make sdk-pack-check)
// runs both on a real tarball and then installs it into an empty project (scripts/sdk-pack-check.mjs).
// It needs no network. Run from this package (`npm run check:package`).
import { spawnSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { scanFiles } from './public-text.mjs';

/** Bounds, with room for growth: the package was about 1.2 MB packed and 4 MB unpacked when written. */
export const MAX_PACKED_BYTES = 4 * 1024 * 1024;
export const MAX_UNPACKED_BYTES = 12 * 1024 * 1024;
export const MAX_FILES = 500;

export const REQUIRED = [
  /^bin\/golpo-plugin\.js$/,
  /^dist\/cli\.js$/,
  /^CHANGELOG\.md$/,
  /^docs-dist\/index\.html$/,
  /^docs-src\/README\.md$/,
  /^docs-src\/guides\/getting-started\.md$/,
  /^skills\/golpo-plugin\/SKILL\.md$/,
  /^engine\/golpo_qjs\.wasm$/,
];
/** @type {[RegExp, string][]} */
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

/** The only files the package may hold. Anything else is reported as an offender. */
export const ALLOWLIST = [
  /^package\.json$/,
  /^(LICENSE|README\.md|CHANGELOG\.md|THIRD_PARTY_NOTICES\.md|WALKTHROUGH\.md)$/,
  /^bin\/golpo-plugin\.js$/,
  /^dist\/(.+\/)?[^/]+\.(js|d\.ts)$/, // compiled code and its declarations; no .map files
  /^types\/[^/]+\.d\.ts$/,
  /^engine\/(golpo_qjs\.wasm|provenance\.json)$/,
  /^policy\/[^/]+\.json$/,
  /^schema\/[^/]+\.json$/,
  /^skills\/golpo-plugin\/[^/]+\.md$/,
  /^templates\/default\/(.+\/)?[^/]+$/, // the `init` project template
  /^docs-dist\/(.+\/)?[^/]+\.html$/, // the built documentation
  /^docs-src\/(.+\/)?[^/]+\.md$/, // its Markdown sources, served by `golpo-plugin docs`
];

/** A private-key block with a body (the SDK's own code spells the header out as a string literal, without a body). */
const PRIVATE_KEY_BLOCK = /-----BEGIN [A-Z ]*PRIVATE KEY-----\s*[A-Za-z0-9+/=]{40,}/;

/**
 * Looks inside the listed files under `dir` for private-key blocks and internal text. Returns problems.
 * @param {string} dir
 * @param {string[]} paths
 * @returns {string[]}
 */
export function checkContents(dir, paths) {
  /** @type {string[]} */
  const problems = [];
  for (const path of paths) {
    let text;
    try {
      text = readFileSync(join(dir, path), 'latin1');
    } catch {
      continue;
    }
    if (PRIVATE_KEY_BLOCK.test(text)) problems.push(`${path} holds a private key block`);
  }
  problems.push(...scanFiles(dir, paths.filter((path) => existsSync(join(dir, path)))));
  return problems;
}

/**
 * Returns the problems found in a package listing ({ files: [{ path, size }], size, unpackedSize }). Empty when fine.
 * @param {{ files: { path: string, size: number }[], size: number, unpackedSize: number }} listing
 * @returns {string[]}
 */
export function checkListing(listing) {
  /** @type {string[]} */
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
  for (const path of paths) {
    if (!ALLOWLIST.some((pattern) => pattern.test(path)) && !problems.some((p) => p.startsWith(`${path} `))) {
      problems.push(`${path} is in the package but not on the allowlist`);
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
  const problems = [...checkListing(listing), ...checkContents(root, listing.files.map((/** @type {{ path: string }} */ f) => f.path))];
  if (problems.length > 0) {
    console.error(`check:package: FAILED\n${problems.map((p) => `  ${p}`).join('\n')}`);
    process.exit(1);
  }
  console.log(`check:package: ${listing.files.length} files, ${listing.size} bytes packed, ${listing.unpackedSize} unpacked; docs-dist and docs-src are in the package, no internal text.`);
}
