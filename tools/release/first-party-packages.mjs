// The signed first-party plugin packages and the public key the app holds (add-reference-plugins task 2.11). No secret is
// ever here: sign-first-party.mjs makes the signatures, and this file says whether a set of packages may go into a release.
//
//   node first-party-packages.mjs app-key --root REPO
//     prints "test-only" while the app holds a TEST ONLY key (its private half is public), otherwise "real"
//   node first-party-packages.mjs never-released --root REPO
//     prints the ids of the plugins that no finished version has (the fixed rule, NEVER_RELEASED_FILE), on one line
//   node first-party-packages.mjs compare --root REPO --fresh DIR --signed DIR [--part] [--development]
//     exit 0 when every package of the folder `signed` passes the SDK's own check, is signed with a key the app holds, and
//     holds exactly what `fresh` (the same plugins just built from the sources, without a signature) holds. With --part
//     `fresh` is only some of the plugins and the others are not looked at. With --development (the owner signs only before a
//     release, task 2.13) a plugin that changed after it was signed passes too, in one of two forms: the package that the owner
//     signed, or one with the TEST ONLY key that holds what the sources give now. One line on standard output names them. A plugin of the fixed
//     rule is refused in any case.
//   node first-party-packages.mjs develop --root REPO --fresh DIR --signed DIR
//     turns the unsigned plugins in `fresh` into a development bundle, in their place: a plugin that is in `signed` as the
//     sources give it now keeps the owner's signature, the others are signed with the TEST ONLY key and marked placeholder.
//
// tools/bundle-plugins.sh starts them; sign-first-party.mjs uses the functions.
import { existsSync, readFileSync, readdirSync, realpathSync, statSync, writeFileSync } from 'node:fs';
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

/** The line of the index for a package, from its own manifest. */
function entryOfPackage(sdk, bytes) {
  const { id, version, name, description } = sdk.parseStrictJson(sdk.readArchive(bytes).files.manifest);
  return { id, version, name, description, file: `${id}.golpo`, placeholder: false };
}

/**
 * What is wrong with the packages in `signedDir`, one sentence each; none: they may be used. `entryOf` turns the index entry
 * of a freshly built plugin into the one that is expected in the signed index.
 *
 * Without `unsigned` every package has to be signed with a key the app holds and to hold what the sources give: the rule for
 * a release. With the array `unsigned` (development only) a plugin that changed after it was signed is put into it as
 * { id, stale } instead: `stale` when the package is still the one that was signed, not stale when it is the changed plugin
 * with a TEST ONLY signature, which only a development build accepts (FirstPartyKeys.ofApp).
 */
export function signedProblems({ sdk, root, freshDir, signedDir, part = false, entryOf = (e) => e, unsigned = null }) {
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
    if (new Set(signed.map((e) => e.id)).size !== signed.length) problems.push('a plugin is in the signed list (index.json) twice');
    const files = ['index.json', ...expected.map((id) => `${id}.golpo`)];
    for (const name of readdirSync(signedDir)) if (!name.startsWith('.') && !files.includes(name)) problems.push(`${name} does not belong in ${signedDir}`);
  }
  const testKeyId = unsigned && testKeys(root).find((k) => k.label === TEST_KEY_LABEL).keyId;
  for (const entry of fresh) {
    const { id } = entry;
    const file = join(signedDir, `${id}.golpo`);
    if (!existsSync(file)) {
      problems.push(`${id} is not signed yet`);
      continue;
    }
    const bytes = readFileSync(file);
    const verdict = sdk.verifyArchiveBytes(bytes);
    if (!verdict.ok) {
      problems.push(`${id}: the package does not verify (${verdict.errors.map((e) => e.code).join(', ')})`);
      continue;
    }
    if (verdict.trust.kind !== 'signed') {
      problems.push(`${id}: the package has no signature`);
      continue;
    }
    const { keyId } = verdict.trust;
    const byOwner = keys.includes(keyId);
    if (!byOwner && keyId !== testKeyId) {
      problems.push(`${id}: signed with ${keyId}, which is not the key in the app`);
      continue;
    }
    const current = contents(sdk, bytes) === contents(sdk, readFileSync(join(freshDir, `${id}.golpo`)));
    let expected = entryOf(entry);
    if (!byOwner) {
      if (!current) {
        problems.push(`${id}: neither signed with the key in the app nor what the sources give now: run make bundle-plugins`);
        continue;
      }
      expected = { ...entry, placeholder: true };
    } else if (!current) {
      if (!unsigned) {
        problems.push(`${id}: the signed package is not what the sources give now (they changed after it was signed)`);
        continue;
      }
      expected = entryOfPackage(sdk, bytes);
    }
    if (expected.id !== id) problems.push(`${id}: the package is that of ${expected.id}`);
    else if (JSON.stringify(signed.find((e) => e.id === id)) !== JSON.stringify(expected)) problems.push(`${id}: its line in the signed list (index.json) is not the one ${byOwner && !current ? 'of its package' : 'the sources give now'}`);
    else if (!byOwner || !current) unsigned.push({ id, stale: byOwner });
  }
  return problems;
}

/** The one line that names the plugins of `unsigned` (signedProblems), or null when there is none. */
export function signatureNotice(unsigned) {
  if (unsigned.length === 0) return null;
  const stale = unsigned.filter((u) => u.stale).map((u) => u.id);
  const hint = stale.length ? `; development builds run ${stale.join(', ')} as last signed until make bundle-plugins` : '';
  return `NOTICE: the owner has to sign before the next release: ${unsigned.map((u) => u.id).join(', ')}${hint}`;
}

/** Makes the freshly built plugins in `freshDir` a development bundle (the command `develop` above). Reads no owner's key. */
export function makeDevelopmentBundle({ sdk, root, freshDir, signedDir }) {
  const keys = appKeyIds(root);
  const key = sdk.signingKeyFromBytes(Buffer.from(testKeys(root).find((k) => k.label === TEST_KEY_LABEL).seedHex));
  const plugins = readIndex(freshDir).map((entry) => {
    const target = join(freshDir, `${entry.id}.golpo`);
    const committed = join(signedDir, `${entry.id}.golpo`);
    if (existsSync(committed)) {
      const bytes = readFileSync(committed);
      const verdict = sdk.verifyArchiveBytes(bytes);
      if (verdict.ok && verdict.trust.kind === 'signed' && keys.includes(verdict.trust.keyId) && contents(sdk, bytes) === contents(sdk, readFileSync(target))) {
        writeFileSync(target, bytes);
        return entry;
      }
    }
    sdk.signArchive({ target, key });
    return { ...entry, placeholder: true };
  });
  const file = join(freshDir, 'index.json');
  writeFileSync(file, `${JSON.stringify({ ...JSON.parse(readFileSync(file, 'utf8')), plugins }, null, 2)}\n`);
}

async function main(argv) {
  const [command, ...rest] = argv;
  const opts = {};
  for (let i = 0; i < rest.length; i++) opts[rest[i].slice(2)] = ['--part', '--development'].includes(rest[i]) ? true : rest[++i];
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
      const unsigned = opts.development ? [] : null;
      const problems = signedProblems({ sdk: await loadSdk(opts.root), root: opts.root, freshDir: opts.fresh, signedDir: opts.signed, part: opts.part, unsigned });
      for (const p of problems) process.stderr.write(`first-party-packages: ${p}\n`);
      if (problems.length) return 1;
      const notice = signatureNotice(unsigned ?? []);
      if (notice) process.stdout.write(`${notice}\n`);
      return 0;
    }
    if (command === 'develop' && opts.root && opts.fresh && opts.signed) {
      makeDevelopmentBundle({ sdk: await loadSdk(opts.root), root: opts.root, freshDir: opts.fresh, signedDir: opts.signed });
      return 0;
    }
  } catch (e) {
    if (!(e instanceof PackagesError)) throw e;
    process.stderr.write(`first-party-packages: ${e.message}\n`);
    return 1;
  }
  process.stderr.write('usage: first-party-packages.mjs app-key --root REPO | never-released --root REPO | compare --root REPO --fresh DIR --signed DIR [--part] [--development] | develop --root REPO --fresh DIR --signed DIR\n');
  return 2;
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) process.exitCode = await main(process.argv.slice(2));
