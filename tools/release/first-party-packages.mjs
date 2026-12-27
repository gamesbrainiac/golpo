// The signed first-party plugin packages and the public key the app holds (add-reference-plugins task 2.11). No secret is
// ever here: sign-first-party.mjs makes the signatures, and this file says whether a set of packages may go into a release.
//
//   node first-party-packages.mjs app-key --root REPO
//     prints "test-only" while the app holds a TEST ONLY key (its private half is public), otherwise "real"
//   node first-party-packages.mjs never-released --root REPO
//     prints the ids of the plugins that no finished version has (the fixed rule, NEVER_RELEASED_FILE), on one line
//   node first-party-packages.mjs compare --root REPO --fresh DIR --signed DIR [--part]
//     exit 0 when every package of the folder `signed` passes the SDK's own check, is signed with a key the app holds, and
//     holds exactly what `fresh` (the same plugins just built from the sources, without a signature) holds. With --part
//     `fresh` is only some of the plugins and the others are not looked at. A plugin of the fixed rule is refused in any case.
//
// tools/bundle-plugins.sh starts all three; sign-first-party.mjs uses the functions.
import { existsSync, readFileSync, readdirSync, realpathSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

/** The public key (or keys) the app trusts as first-party; relative to the repository. */
export const APP_KEYS_FILE = 'packages/golpo_plugin_host/assets/trust/first_party_keys.json';
/** The TEST ONLY keys, private halves included: public on purpose. */
export const TEST_KEYS_FILE = 'packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json';
export const TEST_KEY_LABEL = 'golpo TEST ONLY first-party key';
/** The one list of plugins that no finished version has; the app is built from the same file. */
export const NEVER_RELEASED_FILE = 'packages/golpo_plugin_host/lib/src/install/never_released.dart';
const SDK = 'packages/plugin_sdk';
const SDK_HINT = `run npm --prefix ${SDK} run build`;

/** Something that is wrong with the repository's files; the text is safe to print. */
export class PackagesError extends Error {}

const newest = (dir) => readdirSync(dir, { recursive: true, withFileTypes: true }).filter((e) => e.isFile()).reduce((t, e) => Math.max(t, statSync(join(e.parentPath, e.name)).mtimeMs), 0);

/** The built SDK of the repository: its package reader, verifier, signer and canonical JSON. */
export async function loadSdk(root) {
  const dir = join(root, SDK);
  const built = join(dir, 'dist/cli.js');
  if (!existsSync(built)) throw new PackagesError(`the plugin SDK is not built: ${SDK_HINT}`);
  if (newest(join(dir, 'src')) > statSync(built).mtimeMs) throw new PackagesError(`the built plugin SDK is older than its sources: ${SDK_HINT}`);
  const load = (file) => import(pathToFileURL(realpathSync(join(dir, 'dist', file))).href);
  return { ...(await load('sign/index.js')), ...(await load('package/index.js')) };
}

/** The key ids the app trusts as first-party. */
export function appKeyIds(root) {
  let json;
  try {
    json = JSON.parse(readFileSync(join(root, APP_KEYS_FILE), 'utf8'));
  } catch {
    json = null;
  }
  const keys = json?.keys;
  if (json?.format !== 'golpo-first-party-keys' || json.version !== 1 || !Array.isArray(keys) || keys.length === 0 || !keys.every((k) => /^ed25519:[A-Za-z0-9_-]{43}$/.test(k))) {
    throw new PackagesError(`${APP_KEYS_FILE} is missing or does not hold a public key in the form the app reads`);
  }
  return keys;
}

/** The ids of the plugins that no finished version has (NEVER_RELEASED_FILE). An unreadable list is an error, never "none". */
export function neverReleased(root) {
  let source = '';
  try {
    source = readFileSync(join(root, NEVER_RELEASED_FILE), 'utf8');
  } catch {
    // reported below
  }
  const list = /^const neverReleasedPluginIds = <String>\{([^}]*)\};$/m.exec(source)?.[1];
  const items = (list ?? '').split(',').map((s) => s.trim()).filter(Boolean);
  if (items.length === 0 || !items.every((s) => /^'[a-z0-9.-]+'$/.test(s))) {
    throw new PackagesError(`${NEVER_RELEASED_FILE} is missing or does not hold the list of plugins that are never released`);
  }
  return items.map((s) => s.slice(1, -1));
}

/** The text of APP_KEYS_FILE for one key. */
export const appKeysText = (keyId) => `{\n  "format": "golpo-first-party-keys",\n  "version": 1,\n  "keys": ["${keyId}"]\n}\n`;

export const testKeys = (root) => JSON.parse(readFileSync(join(root, TEST_KEYS_FILE), 'utf8')).keys;
export const isTestKeyId = (root, keyId) => testKeys(root).some((k) => k.keyId === keyId);
/** Does the app hold a key whose private half is public? */
export const appHoldsTestKey = (root) => appKeyIds(root).some((id) => isTestKeyId(root, id));

const readIndex = (dir) => {
  try {
    const { plugins } = JSON.parse(readFileSync(join(dir, 'index.json'), 'utf8'));
    return Array.isArray(plugins) ? plugins : null;
  } catch {
    return null;
  }
};

/** What a package holds apart from who signed it, as one comparable text. */
function contents(sdk, bytes) {
  const read = sdk.readArchive(bytes);
  if (!read.ok) return null;
  const { manifest, bundleName, bundle, iconName, icon } = read.files;
  const { keyId, ...unsigned } = sdk.parseStrictJson(manifest);
  const base64 = (data) => data && Buffer.from(data).toString('base64');
  return JSON.stringify([sdk.canonicalJsonString(unsigned), bundleName, base64(bundle), iconName, base64(icon)]);
}

/**
 * What is wrong with the packages in `signedDir`, one sentence each; none: they may be used. `entryOf` turns the index entry
 * of a freshly built plugin into the one that is expected in the signed index.
 */
export function signedProblems({ sdk, root, freshDir, signedDir, part = false, entryOf = (e) => e }) {
  const fresh = readIndex(freshDir);
  const signed = readIndex(signedDir);
  if (!fresh?.length) return ['no plugin was built'];
  if (!signed) return [`${signedDir} holds no list of signed plugins (index.json)`];
  const keys = appKeyIds(root);
  const problems = [];
  // the fixed rule, whatever was built, signed or listed
  for (const id of neverReleased(root)) {
    if (existsSync(join(signedDir, `${id}.golpo`)) || [...fresh, ...signed].some((e) => e.id === id)) problems.push(`${id} is never part of a finished version of Golpo (${NEVER_RELEASED_FILE})`);
  }
  if (!part) {
    const expected = fresh.map((e) => e.id);
    for (const { id } of signed) if (!expected.includes(id)) problems.push(`${id} is in the signed list but may not be released`);
    const files = ['index.json', ...expected.map((id) => `${id}.golpo`)];
    for (const name of readdirSync(signedDir)) if (!name.startsWith('.') && !files.includes(name)) problems.push(`${name} does not belong in ${signedDir}`);
  }
  for (const entry of fresh) {
    const { id } = entry;
    const file = join(signedDir, `${id}.golpo`);
    if (!existsSync(file)) {
      problems.push(`${id} is not signed yet`);
      continue;
    }
    const bytes = readFileSync(file);
    const verdict = sdk.verifyArchiveBytes(bytes);
    if (!verdict.ok) problems.push(`${id}: the package does not verify (${verdict.errors.map((e) => e.code).join(', ')})`);
    else if (verdict.trust.kind !== 'signed') problems.push(`${id}: the package has no signature`);
    else if (!keys.includes(verdict.trust.keyId)) problems.push(`${id}: signed with ${verdict.trust.keyId}, which is not the key in the app`);
    else if (contents(sdk, bytes) !== contents(sdk, readFileSync(join(freshDir, `${id}.golpo`)))) problems.push(`${id}: the signed package is not what the sources give now (they changed after it was signed)`);
    else if (JSON.stringify(signed.find((e) => e.id === id)) !== JSON.stringify(entryOf(entry))) problems.push(`${id}: its line in the signed list (index.json) is not the one the sources give now`);
  }
  return problems;
}

async function main(argv) {
  const [command, ...rest] = argv;
  const opts = {};
  for (let i = 0; i < rest.length; i++) opts[rest[i].slice(2)] = rest[i] === '--part' ? true : rest[++i];
  try {
    if (command === 'app-key' && opts.root) {
      process.stdout.write(`${appHoldsTestKey(opts.root) ? 'test-only' : 'real'}\n`);
      return 0;
    }
    if (command === 'never-released' && opts.root) {
      process.stdout.write(`${neverReleased(opts.root).join(' ')}\n`);
      return 0;
    }
    if (command === 'compare' && opts.root && opts.fresh && opts.signed) {
      const problems = signedProblems({ sdk: await loadSdk(opts.root), root: opts.root, freshDir: opts.fresh, signedDir: opts.signed, part: opts.part });
      for (const p of problems) process.stderr.write(`first-party-packages: ${p}\n`);
      return problems.length ? 1 : 0;
    }
  } catch (e) {
    if (!(e instanceof PackagesError)) throw e;
    process.stderr.write(`first-party-packages: ${e.message}\n`);
    return 1;
  }
  process.stderr.write('usage: first-party-packages.mjs app-key --root REPO | never-released --root REPO | compare --root REPO --fresh DIR --signed DIR [--part]\n');
  return 2;
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) process.exitCode = await main(process.argv.slice(2));
