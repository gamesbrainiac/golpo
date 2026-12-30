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
//     release, task 2.13) a plugin that is not signed yet, or changed after it was signed, passes too, and one line on
//     standard output names it. A plugin of the fixed rule is refused in `signed`; in `fresh` it is left out.
//   node first-party-packages.mjs develop --root REPO --fresh DIR --signed DIR
//     turns the unsigned plugins in `fresh` into a development bundle, in their place: a plugin that is in `signed` as the
//     sources give it now keeps the owner's signature, the others are signed with the TEST ONLY key and marked placeholder.
//   node first-party-packages.mjs release-ready --root REPO
//     exit 0 when a release build may be made with the plugins of RELEASE_DIR as they are: with the owner's key in the app,
//     every plugin of a finished version is there and signed with it; with the TEST ONLY key the list there is empty.
//   node first-party-packages.mjs release-artefact --root REPO --flavour store|open ARTEFACT... [--flavour ...]
//     exit 0 when each finished APK, AAB, IPA or .app holds exactly the plugin files of RELEASE_DIR that its edition has, byte
//     for byte: a store build none of the open edition's own (OPEN_ONLY_FILE), and the list of STORE_LISTS_DIR
//   node first-party-packages.mjs store-lists --root REPO [--check]
//     writes the lists of STORE_LISTS_DIR from the lists of the two plugin folders; with --check it only compares
//
// tools/bundle-plugins.sh starts them; sign-first-party.mjs uses the functions.
import { existsSync, mkdirSync, readFileSync, readdirSync, realpathSync, statSync, writeFileSync } from 'node:fs';
import { basename, join, relative } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { readZipBytes } from '../audit/zip.mjs';

/** The public key (or keys) the app trusts as first-party; relative to the repository. */
export const APP_KEYS_FILE = 'packages/golpo_plugin_host/assets/trust/first_party_keys.json';
/** The TEST ONLY keys, private halves included: public on purpose. */
export const TEST_KEYS_FILE = 'packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json';
export const TEST_KEY_LABEL = 'golpo TEST ONLY first-party key';
/** The one list of plugins that no finished version has; the app is built from the same file. */
export const NEVER_RELEASED_FILE = 'packages/golpo_plugin_host/lib/src/install/never_released.dart';
/** The one list of plugins that only the open edition has; the app is built from the same file. */
export const OPEN_ONLY_FILE = 'packages/golpo_plugin_host/lib/src/install/open_edition_only.dart';
/** The plugins of development builds: all of them. Always what the sources give, so it needs no key to make. */
export const DEVELOPMENT_DIR = 'app/assets/plugins';
/**
 * The plugins of release builds: the signed packages and their list, or an empty list while the app holds the TEST ONLY key.
 * app/android/app/build.gradle.kts and app/ios/release_plugins.sh put this folder in the place of DEVELOPMENT_DIR in every
 * release build.
 */
export const RELEASE_DIR = 'app/release_plugins';
/**
 * The index.json of a store build, for each of the two folders: the same list without the plugins of OPEN_ONLY_FILE. The build
 * puts it in the place of the folder's own list and takes only the packages that it names, so a store build holds no other.
 */
export const STORE_LISTS_DIR = 'app/store_plugins';
export const STORE_LISTS = Object.freeze({ [DEVELOPMENT_DIR]: `${STORE_LISTS_DIR}/development.json`, [RELEASE_DIR]: `${STORE_LISTS_DIR}/release.json` });
export const EDITIONS = Object.freeze(['store', 'open']);
/** The development-only store plugin: in no bundle at all, it is installed by link from the mock store. */
export const MOCK_STORE = 'org.golpo.mockstore';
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

/** The ids of the constant `name` in the Dart file `file`. An unreadable list is an error, never "none". */
function idsOfDart(root, file, name, what) {
  let source = '';
  try {
    source = readFileSync(join(root, file), 'utf8');
  } catch {
    // reported below
  }
  const list = new RegExp(`^const ${name} = <String>\\{([^}]*)\\};$`, 'm').exec(source)?.[1];
  const items = (list ?? '').split(',').map((s) => s.trim()).filter(Boolean);
  if (items.length === 0 || !items.every((s) => /^'[a-z0-9.-]+'$/.test(s))) {
    throw new PackagesError(`${file} is missing or does not hold the list of plugins that ${what}`);
  }
  return items.map((s) => s.slice(1, -1));
}

/** The ids of the plugins that no finished version has (NEVER_RELEASED_FILE). */
export const neverReleased = (root) => idsOfDart(root, NEVER_RELEASED_FILE, 'neverReleasedPluginIds', 'are never released');
/** The ids of the plugins that only the open edition has (OPEN_ONLY_FILE). */
export const openEditionOnly = (root) => idsOfDart(root, OPEN_ONLY_FILE, 'openEditionOnlyPluginIds', 'only the open edition has');

/** The list of a store build, as text, from the index.json of `dir`. */
function storeListText(root, dir) {
  const own = readIndex(join(root, dir));
  if (!own) throw new PackagesError(`${dir} holds no list of plugins (index.json)`);
  const only = openEditionOnly(root);
  const index = JSON.parse(readFileSync(join(root, dir, 'index.json'), 'utf8'));
  return `${JSON.stringify({ ...index, plugins: own.filter((e) => !only.includes(e.id)) }, null, 2)}\n`;
}

/** Which of the lists for store builds is not the one that the folder of `dirs` gives, one sentence each. */
export function storeListProblems(root, dirs = Object.keys(STORE_LISTS)) {
  return dirs.filter((dir) => {
    const file = join(root, STORE_LISTS[dir]);
    return !existsSync(file) || readFileSync(file, 'utf8') !== storeListText(root, dir);
  }).map((dir) => `${STORE_LISTS[dir]} is stale or missing; run 'make bundle-plugins'`);
}

/** Writes the lists for store builds. */
export function writeStoreLists(root) {
  mkdirSync(join(root, STORE_LISTS_DIR), { recursive: true });
  for (const [dir, file] of Object.entries(STORE_LISTS)) writeFileSync(join(root, file), storeListText(root, dir));
}

/**
 * The plugin files that a build of `edition` made from the folder `dir` has to hold: a map of name to bytes; empty when the
 * folder has no list. A store build has the list for it and none of the packages that only the open edition has, also when
 * the committed list is wrong.
 */
export function pluginFilesFor(root, dir, edition) {
  if (!EDITIONS.includes(edition)) throw new Error(`unknown edition ${JSON.stringify(edition)}`);
  const from = join(root, dir);
  const names = existsSync(from) ? readdirSync(from).filter((name) => name === 'index.json' || name.endsWith('.golpo')).sort() : [];
  if (!names.includes('index.json')) return new Map();
  const files = new Map(names.map((name) => [name, readFileSync(join(from, name))]));
  if (edition === 'open') return files;
  for (const id of openEditionOnly(root)) files.delete(`${id}.golpo`);
  return files.set('index.json', Buffer.from(storeListText(root, dir)));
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
function entryOfPackage(sdk, bytes, placeholder) {
  const { id, version, name, description } = sdk.parseStrictJson(sdk.readArchive(bytes).files.manifest);
  return { id, version, name, description, file: `${id}.golpo`, placeholder };
}

/**
 * What is wrong with the packages in `signedDir`, one sentence each; none: they may be used. Every package has to be signed
 * with a key the app holds, to have the line in the index that its own manifest gives (with this `placeholder`), and to hold
 * what `freshDir`, the plugins just built from the sources, holds.
 *
 * Without `freshDir` nothing is compared with the sources, and `expected` names the plugins that have to be there. With the
 * array `waiting` (between releases) a plugin that is not signed yet, or changed after it was signed, is put into it instead.
 */
export function signedProblems({ sdk, root, freshDir = null, signedDir, part = false, placeholder = false, waiting = null, expected = null }) {
  const never = neverReleased(root);
  const signed = readIndex(signedDir);
  const ids = (expected ?? (readIndex(freshDir) ?? []).map((e) => e.id)).filter((id) => !never.includes(id));
  if (ids.length === 0) return ['no plugin was built'];
  if (!signed) return [`${signedDir} holds no list of signed plugins (index.json)`];
  const keys = appKeyIds(root);
  const problems = [];
  // the fixed rule, whatever was built, signed or listed
  for (const id of never) if (existsSync(join(signedDir, `${id}.golpo`)) || signed.some((e) => e.id === id)) problems.push(`${id} is never part of a finished version of Golpo (${NEVER_RELEASED_FILE})`);
  if (!part) {
    for (const { id } of signed) if (!ids.includes(id) && !never.includes(id)) problems.push(`${id} is in the signed list but may not be released`);
    if (new Set(signed.map((e) => e.id)).size !== signed.length) problems.push('a plugin is in the signed list (index.json) twice');
    const files = ['index.json', ...[...ids, ...never].map((id) => `${id}.golpo`)];
    for (const name of readdirSync(signedDir)) if (!name.startsWith('.') && !files.includes(name)) problems.push(`${name} does not belong in ${signedDir}`);
  }
  for (const id of ids) {
    const file = join(signedDir, `${id}.golpo`);
    const line = signed.find((e) => e.id === id);
    if (!existsSync(file)) {
      if (waiting && !line) waiting.push(id);
      else problems.push(`${id} is not signed yet`);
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
    if (!keys.includes(verdict.trust.keyId)) {
      problems.push(`${id}: signed with ${verdict.trust.keyId}, which is not the key in the app`);
      continue;
    }
    const entry = entryOfPackage(sdk, bytes, placeholder);
    if (entry.id !== id) problems.push(`${id}: the package is that of ${entry.id}`);
    else if (JSON.stringify(line) !== JSON.stringify(entry)) problems.push(`${id}: its line in the signed list (index.json) is not the one of its package`);
    else if (freshDir && contents(sdk, bytes) !== contents(sdk, readFileSync(join(freshDir, `${id}.golpo`)))) {
      if (waiting) waiting.push(id);
      else problems.push(`${id}: the signed package is not what the sources give now (they changed after it was signed)`);
    }
  }
  return problems;
}

/** What is wrong with RELEASE_DIR for a release build made now, whatever the sources say (`release-ready` above). */
export async function releaseFolderProblems(root) {
  const dir = join(root, RELEASE_DIR);
  if (appHoldsTestKey(root)) {
    const listed = readIndex(dir);
    if (listed?.length === 0 && !readdirSync(dir).some((name) => name.endsWith('.golpo'))) return storeListProblems(root, [RELEASE_DIR]);
    return [`${RELEASE_DIR} has to hold an empty list and no plugin while the app holds the TEST ONLY key`];
  }
  const expected = (readIndex(join(root, DEVELOPMENT_DIR)) ?? []).map((e) => e.id);
  const problems = signedProblems({ sdk: await loadSdk(root), root, signedDir: dir, expected });
  return problems.length ? problems : storeListProblems(root, [RELEASE_DIR]);
}

/** The plugin files inside a finished APK, AAB, IPA or .app: a map of name to bytes. */
function pluginFilesOf(artefact) {
  const found = new Map();
  const take = (path, read) => {
    const name = /(?:^|\/)flutter_assets\/assets\/plugins\/(.+)$/.exec(path)?.[1];
    if (name && !name.endsWith('/')) found.set(name, read());
  };
  if (statSync(artefact).isDirectory()) {
    for (const e of readdirSync(artefact, { recursive: true, withFileTypes: true })) {
      const path = join(e.parentPath, e.name);
      if (e.isFile()) take(relative(artefact, path), () => readFileSync(path));
    }
  } else for (const [name, read] of readZipBytes(readFileSync(artefact), { strict: true })) take(name, read);
  return found;
}

/** What is wrong with the plugin files `inside` a release build of `edition`: they have to be exactly those of RELEASE_DIR that it has. */
export function releaseFilesProblems(root, inside, edition) {
  const files = pluginFilesFor(root, RELEASE_DIR, edition);
  const want = [...files.keys()];
  if (want.length === 0) return [`${RELEASE_DIR} holds no list of plugins (index.json) to compare with`];
  const only = edition === 'store' ? openEditionOnly(root) : [];
  return [
    ...want.filter((name) => !inside.has(name)).map((name) => `${name} of ${RELEASE_DIR} is missing from the release build`),
    ...want.filter((name) => inside.has(name) && !files.get(name).equals(inside.get(name))).map((name) => `${name} in the release build is not the one of ${name === 'index.json' && edition === 'store' ? STORE_LISTS[RELEASE_DIR] : RELEASE_DIR}`),
    ...[...inside.keys()].filter((name) => !want.includes(name)).map((name) => (neverShippedFile(name, only) ? `${name} is in the store build, and only the open edition has it (${OPEN_ONLY_FILE})` : `${name} is in the release build but not in ${RELEASE_DIR}`)),
  ];
}

/** The one of the plugins `ids` whose package file `path` names, else undefined. */
export function neverShippedFile(path, ids) {
  const name = basename(path).toLowerCase();
  return ids.find((id) => name === `${id}.golpo`);
}

/** The one line that names the plugins of `waiting` (signedProblems), or null when there is none. */
export const signatureNotice = (waiting) => (waiting.length === 0 ? null : `NOTICE: the owner has to sign before the next release: ${waiting.join(', ')}`);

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
  const artefacts = [];
  for (let i = 0; i < rest.length; i++) {
    if (!rest[i].startsWith('--')) artefacts.push({ path: rest[i], edition: opts.flavour });
    else opts[rest[i].slice(2)] = ['--part', '--development', '--check'].includes(rest[i]) ? true : rest[++i];
  }
  const report = (problems) => {
    for (const p of problems) process.stderr.write(`first-party-packages: ${p}\n`);
    return problems.length ? 1 : 0;
  };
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
      const waiting = opts.development ? [] : null;
      const code = report(signedProblems({ sdk: await loadSdk(opts.root), root: opts.root, freshDir: opts.fresh, signedDir: opts.signed, part: opts.part, waiting }));
      const notice = signatureNotice(waiting ?? []);
      if (code === 0 && notice) process.stdout.write(`${notice}\n`);
      return code;
    }
    if (command === 'develop' && opts.root && opts.fresh && opts.signed) {
      makeDevelopmentBundle({ sdk: await loadSdk(opts.root), root: opts.root, freshDir: opts.fresh, signedDir: opts.signed });
      return 0;
    }
    if (command === 'release-ready' && opts.root) {
      const code = report(await releaseFolderProblems(opts.root));
      if (code) process.stderr.write(`first-party-packages: ${RELEASE_DIR} is not ready for a release build (docs/first-party-key.md)\n`);
      else process.stdout.write(appHoldsTestKey(opts.root) ? 'release plugins: none, because the app holds the TEST ONLY key\n' : `release plugins: ${readIndex(join(opts.root, RELEASE_DIR)).map((e) => `${e.id} ${e.version}`).join(', ')}\n`);
      return code;
    }
    if (command === 'store-lists' && opts.root) {
      if (opts.check) return report(storeListProblems(opts.root));
      writeStoreLists(opts.root);
      return 0;
    }
    if (command === 'release-artefact' && opts.root && artefacts.length && artefacts.every((a) => EDITIONS.includes(a.edition))) {
      let code = 0;
      for (const { path: artefact, edition } of artefacts) {
        const inside = pluginFilesOf(artefact);
        const wrong = report(releaseFilesProblems(opts.root, inside, edition).map((p) => `${artefact}: ${p}`));
        if (!wrong) process.stdout.write(`release plugins: ok ${artefact} (${edition}: ${[...inside.keys()].sort().join(', ')})\n`);
        code ||= wrong;
      }
      return code;
    }
  } catch (e) {
    if (!(e instanceof PackagesError)) throw e;
    process.stderr.write(`first-party-packages: ${e.message}\n`);
    return 1;
  }
  process.stderr.write('usage: first-party-packages.mjs app-key | never-released | compare --fresh DIR --signed DIR [--part] [--development] | develop --fresh DIR --signed DIR | release-ready | release-artefact --flavour store|open ARTEFACT... | store-lists [--check], each with --root REPO\n');
  return 2;
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) process.exitCode = await main(process.argv.slice(2));
