// The artefact guard (add-open-distribution task 1.11, open-store-plugins task 3.4; spec build-flavours, "Guard test
// separates the flavours" and "Store flavour never references open channels"). It inspects FINISHED app files. Both
// editions install any plugin, so a build of EITHER edition must hold the install routes together with the unverified
// warning and its risk tick; and a store build must hold nothing of the open edition's distribution (its updater, its
// download channels, its name), an open build all of it. What it looks for is markers.json, one list.
//
//   node tools/release/guard/guard.mjs --flavour store FILE... [--flavour open FILE...]
//   make guard-flavours                                 builds both release APKs and runs this on them
//
// FILE is an APK, an AAB, an IPA or an unpacked .app folder of a RELEASE build. The flavour is the caller's claim: it is
// compared with the application id in the file, never guessed from it.
//
// What is checked:
//   both:  every inBoth text and no inNoBuild text in EVERY Dart snapshot (one per ABI);
//   store: no marker or address in any file of the package (nested zips and gzip files are opened), nor
//          in a file name; no package of a plugin that only the open edition has, by its file name or by the id in its
//          manifest, and no plugin list that names one (complete-book-details D8);
//   open:  every marker and address in EVERY Dart snapshot (one per ABI), and the `dex` ones in the Kotlin code.
// Text is looked for as UTF-8, as Latin-1 and as UTF-16LE: a Dart snapshot keeps a string in one of the last two (`strings`
// alone misses the last, which is why this reads the bytes). `nm` has nothing to add: a release snapshot exports only its
// _kDart... symbols, which are used here to tell that a file is a Dart snapshot at all.
//
// Exit: 0 every file is right; 1 a leak, something missing or the wrong edition; 2 a file could not be checked (not
// readable, damaged, unknown layout, no Dart snapshot, a debug build, a snapshot without the control text) or bad usage.
// 2 wins over 1, and neither is a pass.
import { closeSync, lstatSync, openSync, readFileSync, readSync, readdirSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { gunzipSync } from 'node:zlib';
import { readZipBytes } from '../../audit/zip.mjs';
import { readVersions } from '../../build-check/verify.mjs';
import { RELEASES_REPOSITORY } from '../altstore.mjs';
import { OPEN_ONLY_FILE, neverShippedFile, openEditionOnly } from '../first-party-packages.mjs';
import { collector, sharedSchemes } from './isolation.mjs';

const here = dirname(fileURLToPath(import.meta.url));
export const REPO_ROOT = resolve(here, '../../..');
export const LIST_FILE = join(here, 'markers.json');
export const FLAVOURS = Object.freeze(['store', 'open']);
const MAX_NESTING = 4;

/** The file cannot be checked: never a pass, never a finding. */
export class CannotCheck extends Error {}
const cannot = (message) => {
  throw new CannotCheck(message);
};

// ------------------------------------------------------------------------------------------------ the marker list

/** Checks the shape of a marker list and fills the releases address in. Throws Error on a list that could pass by being wrong. */
export function parseList(json) {
  const problems = [];
  const ids = new Set();
  const read = (kind, m) => {
    if (typeof m.id !== 'string' || m.id === '' || ids.has(m.id)) problems.push(`${kind}: id ${JSON.stringify(m.id)} is missing or used twice`);
    ids.add(m.id);
    for (const key of ['text', 'proves', 'source']) if (typeof m[key] !== 'string' || m[key] === '') problems.push(`${m.id}: no ${key}`);
    if (typeof m.text === 'string' && m.text.length < 8) problems.push(`${m.id}: the text ${JSON.stringify(m.text)} is too short to mean anything`);
    if (!['dart', 'dex'].includes(m.in ?? 'dart')) problems.push(`${m.id}: "in" must be dart or dex`);
    const platforms = m.platforms ?? ['android', 'ios'];
    if (!Array.isArray(platforms) || platforms.length === 0 || platforms.some((p) => !['android', 'ios'].includes(p))) problems.push(`${m.id}: platforms must name android or ios`);
    if (m.in === 'dex' && String(platforms) !== 'android') problems.push(`${m.id}: only Android has dex code`);
    const text = String(m.text).replaceAll('$RELEASES_REPOSITORY', RELEASES_REPOSITORY);
    return { ...m, kind, text, in: m.in ?? 'dart', platforms, anyCase: kind === 'address' };
  };
  const list = {
    controls: json.controls ?? [],
    inBoth: (json.inBoth ?? []).map((m) => read('inBoth', m)),
    markers: (json.markers ?? []).map((m) => read('marker', m)),
    addresses: (json.addresses ?? []).map((m) => read('address', m)),
    inNoBuild: (json.inNoBuild ?? []).map((m) => read('inNoBuild', m)),
  };
  for (const m of list.inBoth) if (m.in !== 'dart') problems.push(`${m.id}: an inBoth text is looked for in the Dart snapshots only`);
  for (const key of ['controls', 'inBoth', 'markers', 'addresses']) if (list[key].length === 0) problems.push(`the list has no ${key}`);
  if (problems.length) throw new Error(`markers.json: ${problems.join('; ')}`);
  return list;
}

export const readList = (file = LIST_FILE) => parseList(JSON.parse(readFileSync(file, 'utf8')));

// --------------------------------------------------------------------------------------------------- searching

/** The ways a text can be stored. */
export function encodings(text) {
  const out = [Buffer.from(text, 'utf8'), Buffer.from(text, 'utf16le')];
  // Dart keeps a string whose characters are all below U+0100 as Latin-1.
  if (/[\u0080-\u00ff]/.test(text) && !/[^\u0000-\u00ff]/.test(text)) out.push(Buffer.from(text, 'latin1'));
  return out;
}

const lower = (buf) => Buffer.from(buf.toString('latin1').toLowerCase(), 'latin1');

/** The first offset of `text` in the bytes, or -1. */
function offsetOf(buf, text) {
  for (const needle of encodings(text)) {
    const at = buf.indexOf(needle);
    if (at >= 0) return at;
  }
  return -1;
}

// ------------------------------------------------------------------------------------------- reading the package

const isZip = (b) => b.length > 3 && b.readUInt32LE(0) === 0x04034b50;
const isGzip = (b) => b.length > 2 && b[0] === 0x1f && b[1] === 0x8b && b[2] === 8;

function openZip(bytes, label) {
  try {
    const entries = readZipBytes(bytes, { strict: true });
    if (entries.size === 0) cannot(`${label} is an empty zip`);
    return entries;
  } catch (error) {
    return cannot(`${label} is not a readable zip: ${error.message}`);
  }
}

function* zipFiles(entries, prefix) {
  for (const [name, read] of entries) {
    if (name.endsWith('/')) continue;
    let bytes;
    try {
      bytes = read();
    } catch (error) {
      cannot(`${prefix}${name} cannot be read: ${error.message}`);
    }
    yield { name, bytes };
  }
}

function* folderFiles(dir, base = '') {
  for (const name of readdirSync(join(dir, base)).sort()) {
    const inner = base ? `${base}/${name}` : name;
    const st = lstatSync(join(dir, inner));
    if (st.isDirectory()) yield* folderFiles(dir, inner);
    else if (st.isFile()) yield { name: inner, bytes: readFileSync(join(dir, inner)) };
    else cannot(`${inner} is a link or a special file; an app folder holds none`);
  }
}

/** The file and everything packed in it: `visit(label, bytes)` for each piece. */
function unpack(label, bytes, visit, depth = 0) {
  if (!isZip(bytes) && !isGzip(bytes)) return visit(label, bytes);
  if (depth >= MAX_NESTING) return cannot(`${label} is packed more than ${MAX_NESTING} times`);
  if (isGzip(bytes)) {
    let inner;
    try {
      inner = gunzipSync(bytes);
    } catch (error) {
      cannot(`${label} is a damaged gzip file: ${error.message}`);
    }
    return unpack(`${label}!`, inner, visit, depth + 1);
  }
  for (const f of zipFiles(openZip(bytes, label), `${label}!`)) unpack(`${label}!${f.name}`, f.bytes, visit, depth + 1);
  return undefined;
}

/** Which of the plugins `ids` this piece is or lists: the package file, the manifest in it, or the app's list of plugins. */
function openOnlyPlugin(label, piece, ids) {
  const named = neverShippedFile(label.split('!').pop(), ids);
  if (named) return named;
  if (!/(^|[!/])(manifest|index)\.json$/.test(label)) return undefined;
  let json;
  try {
    json = JSON.parse(piece.toString('utf8'));
  } catch {
    return undefined;
  }
  return ids.find((id) => json?.id === id || (Array.isArray(json?.plugins) && json.plugins.some((p) => p?.id === id)));
}

// The layouts. `native`: a file of an ABI folder. `snapshot`: where the Dart snapshot is. `identity`: the file naming the application id.
const APK = {
  kind: 'APK', platform: 'android', native: /^lib\/([^/]+)\/([^/]+)$/, dex: /^classes\d*\.dex$/, identity: /^AndroidManifest\.xml$/,
};
const AAB = {
  kind: 'AAB', platform: 'android', native: /^[^/]+\/lib\/([^/]+)\/([^/]+)$/, dex: /^[^/]+\/dex\/classes\d*\.dex$/, identity: /^base\/manifest\/AndroidManifest\.xml$/,
};
const app = (kind, root) => ({
  kind, platform: 'ios', snapshot: new RegExp(`^${root}Frameworks/App\\.framework/App$`), identity: new RegExp(`^${root}Info\\.plist$`),
});

function layoutOf(names, folder) {
  const has = (n) => names.includes(n);
  if (folder) return has('Info.plist') ? app('.app', '') : cannot('unknown layout: a folder without an Info.plist is not an .app');
  if (has('BundleConfig.pb') && has('base/manifest/AndroidManifest.xml')) return AAB;
  if (has('AndroidManifest.xml')) return APK;
  const apps = new Set(names.map((n) => /^Payload\/([^/]+\.app)\//.exec(n)?.[1]).filter(Boolean));
  if (apps.size === 1) return app('IPA', `Payload/${[...apps][0].replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}/`);
  return cannot(apps.size > 1 ? 'unknown layout: more than one app in Payload/' : 'unknown layout: not an APK, an AAB or an IPA');
}

const ELF_ABI = { 183: 'arm64-v8a', 40: 'armeabi-v7a', 62: 'x86_64', 3: 'x86' };
const MACH_ABI = { 0x0100000c: 'arm64', 0x01000007: 'x86_64' };

/** The ABI one snapshot was compiled for; refuses anything that is not a Dart ahead-of-time snapshot. */
function snapshotAbi(bytes, label) {
  let abi;
  if (bytes.length > 64 && bytes.readUInt32BE(0) === 0x7f454c46) abi = ELF_ABI[bytes.readUInt16LE(18)];
  else if (bytes.length > 32 && bytes.readUInt32LE(0) === 0xfeedfacf) abi = MACH_ABI[bytes.readUInt32LE(4)];
  if (!abi) cannot(`${label} is not compiled code of a known ABI`);
  if (!/_kDart\w*Snapshot/.test(bytes.toString('latin1'))) cannot(`${label} is not a Dart snapshot (no _kDart...Snapshot symbol)`);
  return abi;
}

/** The snapshots in one file: itself, or every ABI of an Apple universal binary (what Xcode makes, also for one ABI). */
export function readSnapshots(bytes, label) {
  if (bytes.length < 8 || bytes.readUInt32BE(0) !== 0xcafebabe) return [{ abi: snapshotAbi(bytes, label), bytes }];
  const count = bytes.readUInt32BE(4);
  if (count === 0 || count > 8 || bytes.length < 8 + 20 * count) cannot(`${label} is a damaged universal binary`);
  return Array.from({ length: count }, (_, i) => {
    const start = bytes.readUInt32BE(8 + 20 * i + 8);
    const size = bytes.readUInt32BE(8 + 20 * i + 12);
    if (size === 0 || start + size > bytes.length) cannot(`${label} is a damaged universal binary`);
    const slice = bytes.subarray(start, start + size);
    return { abi: snapshotAbi(slice, label), bytes: slice };
  });
}

// ---------------------------------------------------------------------------------------------------- the check

function readTop(path) {
  let st;
  try {
    st = lstatSync(path);
  } catch {
    return cannot('no such file');
  }
  if (st.isDirectory()) return { folder: true, files: folderFiles(path) };
  if (!st.isFile()) return cannot('not a file');
  const head = Buffer.alloc(4);
  const fd = openSync(path, 'r');
  readSync(fd, head, 0, 4, 0);
  closeSync(fd);
  if (!isZip(head)) return cannot('not a zip, so not an APK, an AAB or an IPA');
  const entries = openZip(readFileSync(path), 'the file');
  return { names: [...entries.keys()], files: zipFiles(entries, '') };
}

/**
 * Checks one file. Returns { kind, platform, snapshots: [{ file, abi, found, both }], findings: [{ type, where, abi?, marker?, text }] }
 * with type 'leak', 'missing', 'edition' or 'list'; `found` holds the open-only texts, `both` those of both editions. Throws CannotCheck when the file cannot be judged.
 */
export function checkArtefact(path, flavour, { list = readList(), root = REPO_ROOT, isolation = true, env = process.env } = {}) {
  if (!FLAVOURS.includes(flavour)) throw new Error(`unknown flavour ${JSON.stringify(flavour)}`);
  const top = readTop(path);
  const files = top.folder ? [...top.files] : top.files;
  const names = top.names ?? files.map((f) => f.name);
  const layout = layoutOf(names, Boolean(top.folder));
  const iso = isolation ? collector(layout) : null; // the isolation check, isolation.mjs (task 1.17); `isolation: false` is for tests of the markers alone
  const onThisPlatform = (m) => m.platforms.includes(layout.platform);
  // Everything open-only counts as a leak, also a marker listed for the other platform.
  const openOnly = [...list.markers, ...list.addresses];
  const openPlugins = flavour === 'store' ? openEditionOnly(root) : [];
  const required = [...list.markers, ...list.addresses].filter(onThisPlatform);
  const requiredInBoth = list.inBoth.filter(onThisPlatform);

  const findings = [];
  const snapshots = [];
  const abiFolders = new Map();
  const dexFound = new Set();
  let dexCount = 0;
  let identity = null;
  let fileCount = 0;

  if (names.some((n) => /(^|\/)kernel_blob\.bin$/.test(n))) cannot('a debug build (kernel_blob.bin): the compiler has not dropped the unused code, so only release builds can be judged');

  for (const { name, bytes } of files) {
    fileCount += 1;
    const native = layout.native?.exec(name);
    if (native) abiFolders.set(native[1], abiFolders.get(native[1]) || native[2] === 'libapp.so');
    if (layout.identity.test(name)) identity = bytes;
    iso?.offer(name, bytes);

    if (native?.[2] === 'libapp.so' || layout.snapshot?.test(name)) {
      for (const { abi, bytes: code } of readSnapshots(bytes, name)) {
        if (native && native[1] !== abi) cannot(`${name} is compiled for ${abi}`);
        const unread = list.controls.filter((text) => offsetOf(code, text) < 0);
        if (unread.length) cannot(`${name} (${abi}): the control text ${JSON.stringify(unread[0])} of both editions is not in it, so its texts cannot be read this way`);
        const foundOf = (texts) => new Map(texts.map((m) => [m.id, offsetOf(code, m.text)]).filter(([, at]) => at >= 0));
        snapshots.push({ file: name, abi, found: foundOf(openOnly), both: foundOf(requiredInBoth), notBuilt: foundOf(list.inNoBuild) });
      }
    }
    if (layout.dex?.test(name)) {
      dexCount += 1;
      for (const m of required) if (m.in === 'dex' && offsetOf(bytes, m.text) >= 0) dexFound.add(m.id);
    }

    if (flavour === 'store') {
      const leak = (marker, where, at) => findings.push({ type: 'leak', marker, where, abi: native?.[1], text: at === null ? 'in the file name' : `at byte ${at}` });
      for (const m of openOnly) if (name.includes(m.text)) leak(m, name, null);
      const plugin = (label, piece) => {
        const id = openOnlyPlugin(label, piece, openPlugins);
        if (id) findings.push({ type: 'leak', where: label, text: `holds the plugin ${id}, which only the open edition has (${OPEN_ONLY_FILE})` });
      };
      if (isZip(bytes)) plugin(name, bytes); // (what is in it comes below)
      unpack(name, bytes, (label, piece) => {
        plugin(label, piece);
        const folded = lower(piece);
        for (const m of openOnly) {
          const at = m.anyCase ? offsetOf(folded, m.text.toLowerCase()) : offsetOf(piece, m.text);
          if (at >= 0) leak(m, label, at);
        }
      });
    }
  }

  if (snapshots.length === 0) cannot('no Dart snapshot in it (libapp.so or App.framework/App)');
  for (const [abi, ok] of abiFolders) if (!ok) cannot(`lib/${abi}/ holds native code but no Dart snapshot (libapp.so)`);
  if (layout.platform === 'android' && dexCount === 0) cannot('no Kotlin code (classes.dex) in it');

  // The edition the file says it is.
  const ids = readVersions(root);
  if (!ids.APP_ID || !ids.APP_ID_OPEN) cannot('tools/versions.env names no APP_ID and APP_ID_OPEN');
  if (!identity || offsetOf(identity, ids.APP_ID) < 0) cannot(`its manifest does not name ${ids.APP_ID}: not a Golpo app`);
  const says = offsetOf(identity, ids.APP_ID_OPEN) >= 0 ? 'open' : 'store';
  if (says !== flavour) findings.unshift({ type: 'edition', where: 'its manifest', text: `the application id is the ${says} edition's, but the caller says ${flavour}` });

  for (const s of snapshots) {
    for (const m of requiredInBoth) if (!s.both.has(m.id)) findings.push({ type: 'missing', marker: m, where: s.file, abi: s.abi, text: 'not in the snapshot, and a build of either edition must hold it' });
    for (const m of list.inNoBuild) if (s.notBuilt.has(m.id)) findings.push({ type: 'list', marker: m, where: s.file, abi: s.abi, text: `is in the ${flavour} build now: move it from inNoBuild to inBoth in markers.json` });
  }
  if (flavour === 'open') {
    for (const s of snapshots) {
      for (const m of required) if (m.in === 'dart' && !s.found.has(m.id)) findings.push({ type: 'missing', marker: m, where: s.file, abi: s.abi, text: 'not in the snapshot' });
    }
    for (const m of required) if (m.in === 'dex' && !dexFound.has(m.id)) findings.push({ type: 'missing', marker: m, where: 'classes*.dex', text: 'not in the Kotlin code' });
  }
  let isolated = { schemes: new Set(), notes: [] };
  if (iso) {
    try {
      isolated = iso.check({ path, edition: flavour, ids: { store: ids.APP_ID, open: ids.APP_ID_OPEN }, root, env });
    } catch (error) {
      cannot(`the isolation check cannot read it: ${error.message}`);
    }
    findings.push(...isolated.findings);
  }
  return { kind: layout.kind, platform: layout.platform, snapshots, findings, files: fileCount, required: required.length, requiredInBoth: requiredInBoth.length, isolation: isolated };
}

// ------------------------------------------------------------------------------------------------------- the CLI

const USAGE = 'usage: guard.mjs --flavour store|open FILE... [--flavour store|open FILE...]   (FILE: an APK, AAB, IPA or .app of a release build)';
const HEAD = { leak: 'LEAK', missing: 'MISSING', edition: 'WRONG EDITION', list: 'MARKER LIST', isolation: 'NOT ISOLATED' };

/** The CLI. Returns the exit code. */
export function main(argv, { out = (l) => process.stdout.write(`${l}\n`), err = (l) => process.stderr.write(`${l}\n`), ...options } = {}) {
  const jobs = [];
  let flavour = null;
  const usage = (why) => {
    err(`flavour-guard: ${why}`);
    err(USAGE);
    return 2;
  };
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === '--flavour') {
      flavour = argv[++i];
      if (!FLAVOURS.includes(flavour)) return usage(`--flavour needs store or open, not ${JSON.stringify(flavour ?? '')}`);
    } else if (argv[i].startsWith('-')) return usage(`unknown option ${argv[i]}`);
    else if (!flavour) return usage(`${argv[i]}: name its flavour first`);
    else jobs.push({ path: argv[i], flavour });
  }
  if (jobs.length === 0) return usage('no file given');

  let code = 0;
  const schemes = {}; // platform -> { store, open }: the custom URL schemes of each, to compare the editions in one run
  for (const { path, flavour: f } of jobs) {
    let r;
    try {
      r = checkArtefact(path, f, options);
    } catch (error) {
      err(`flavour-guard: CANNOT CHECK ${path} (${f}): ${error.message}`);
      code = 2;
      continue;
    }
    for (const note of r.isolation.notes) out(`flavour-guard: isolation ${path} (${r.kind}, ${f}): ${note}`);
    for (const x of r.isolation.schemes) ((schemes[r.platform] ??= {})[f] ??= { path, set: new Set() }).set.add(x);
    for (const s of r.snapshots) {
      const ids = [...s.found.keys()];
      out(`flavour-guard: ${path} (${r.kind}, ${f}) ${s.abi} ${s.file}: ${ids.length} open-only text${ids.length === 1 ? '' : 's'}${ids.length ? `: ${ids.join(', ')}` : ''}; ${s.both.size} of ${r.requiredInBoth} texts of both editions: ${[...s.both.keys()].join(', ') || 'none'}`);
    }
    if (r.findings.length === 0) {
      const abis = r.snapshots.map((s) => s.abi).join(', ');
      out(`flavour-guard: ok ${path}: ${f === 'store' ? `nothing of the open edition in ${r.files} files` : `all ${r.required} open-only markers`}, all ${r.requiredInBoth} texts of both editions (${abis})`);
      continue;
    }
    for (const x of r.findings) {
      const what = x.marker ? ` [${x.marker.id}] ${JSON.stringify(x.marker.text)}` : '';
      err(`flavour-guard: ${HEAD[x.type]} ${path}: ${x.where}${x.abi ? ` (${x.abi})` : ''}:${what} ${x.text}${x.marker ? `; it proves: ${x.marker.proves}` : ''}`);
    }
    err(`flavour-guard: FAIL ${path}: not a right ${f} build (${r.findings.length} finding${r.findings.length === 1 ? '' : 's'})`);
    code = Math.max(code, 1);
  }
  for (const both of Object.values(schemes)) {
    if (!both.store || !both.open) continue;
    for (const x of sharedSchemes(both.store.set, both.open.set)) {
      err(`flavour-guard: ${HEAD.isolation} ${both.store.path} and ${both.open.path}: ${x.where}: ${x.text}`);
      code = Math.max(code, 1);
    }
  }
  return code;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) process.exitCode = main(process.argv.slice(2));
