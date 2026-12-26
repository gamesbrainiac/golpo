// What `make release-android-open` checks in the four APKs it built (add-open-distribution task 2.3).
//
// The command builds the open edition four times (universal, arm64-v8a, armeabi-v7a, x86_64), each with its own
// `--target-platform`, and calls checkAndroidOpen on the four files. The files are PLACEHOLDERS: signed with the
// debug key, named so that nobody can publish them by mistake (PLACEHOLDER_PREFIX). Task 2.5 brings the real signing.
//
// Structure for task 2.4: CHECKS is an ordered list of functions (ctx) => void. A check reads ctx.files (one facts
// object per APK, see readApkFacts) and reports with ctx.problem(text) and ctx.note(text). Task 2.4 appends its
// certificate comparison and its Play services listing to CHECKS (or passes its own list as `checks`); nothing
// else in this file has to change. A problem fails the command and removes the APKs.
//
// CLI (used by tools/release/build-android-open.sh):
//   node android-open-check.mjs --dir DIR --name VERSION_NAME --code VERSION_CODE [--root REPO]
//   Reads the four PLACEHOLDER files of DIR, prints one line per problem or note and the table of name, size and
//   SHA-256, writes README-NOT-PUBLISHABLE.txt beside the files when all is well. Exit 0 / 1 (problems) / 2 (usage).
import { createHash } from 'node:crypto';
import { existsSync, readFileSync, readdirSync, realpathSync, writeFileSync } from 'node:fs';
import { basename, dirname, join, resolve } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { homedir } from 'node:os';
import { verifyAndroid } from '../build-check/verify.mjs';

const here = dirname(fileURLToPath(import.meta.url));

/** The ABIs the app really ships (the Flutter default `android-arm`, `android-arm64`, `android-x64`). */
export const SHIPPED_ABIS = Object.freeze(['arm64-v8a', 'armeabi-v7a', 'x86_64']);
/** The `--target-platform` of each ABI. */
export const TARGET_PLATFORMS = Object.freeze({ 'arm64-v8a': 'android-arm64', 'armeabi-v7a': 'android-arm', x86_64: 'android-x64' });
export const UNIVERSAL = 'universal';
export const MIN_SDK = 26;
/** Every file of a placeholder build starts with this; task 2.6's real asset names (`golpo-open-<v>-<abi>.apk`) never do. */
export const PLACEHOLDER_PREFIX = 'PLACEHOLDER-DEBUG-SIGNED-';
export const NOTE_NAME = 'README-NOT-PUBLISHABLE.txt';
/** Native libraries every ABI directory must hold: the Dart snapshot, the engine, QuickJS (plugin sandbox) and SQLite. */
export const REQUIRED_NATIVE = Object.freeze(['libapp.so', 'libflutter.so', 'libquickjs.so', 'libsqlite3.so']);
/** Looked up by name at run time (reflection, WorkManager's stored worker name, manifest meta-data), so R8 must keep them. */
export const BY_NAME_CLASSES = Object.freeze([
  'io.flutter.plugins.GeneratedPluginRegistrant',
  'me.nafiulis.golpo.downloads.TransferWorker',
  'me.nafiulis.golpo.CastOptionsProvider',
  'me.nafiulis.golpo.MainActivity',
  'com.ryanheise.audioservice.AudioService',
  'androidx.work.impl.foreground.SystemForegroundService',
]);

export const fileName = (name, abi) => `${PLACEHOLDER_PREFIX}golpo-open-${name}-${abi}.apk`;
const sha256 = (buf) => createHash('sha256').update(buf).digest('hex');

// ------------------------------------------------------------------------------------------ Android tools

/** The newest Android build-tools folder holding `tool` (aapt2, zipalign, apksigner); null when none. */
export function findBuildTool(tool, env = process.env) {
  const homes = [env.ANDROID_HOME, env.ANDROID_SDK_ROOT, join(homedir(), 'Library/Android/sdk'), join(homedir(), 'Android/Sdk')].filter(Boolean);
  const numeric = (v) => v.split('.').map((n) => Number.parseInt(n, 10) || 0);
  const newest = (a, b) => {
    const [x, y] = [numeric(a), numeric(b)];
    for (let i = 0; i < 3; i++) if (x[i] !== y[i]) return (y[i] ?? 0) - (x[i] ?? 0);
    return 0;
  };
  for (const home of homes) {
    const dir = join(home, 'build-tools');
    if (!existsSync(dir)) continue;
    const found = readdirSync(dir).sort(newest).map((v) => join(dir, v, tool)).find((p) => existsSync(p));
    if (found) return found;
  }
  return null;
}

const run = (cmd, args, options = {}) => spawnSync(cmd, args, { encoding: 'utf8', maxBuffer: 1 << 28, ...options });

function manifestComponents(apk, aapt) {
  const dump = run(aapt, ['dump', 'xmltree', '--file', 'AndroidManifest.xml', apk]).stdout ?? '';
  const out = [];
  let element = null;
  for (const line of dump.split('\n')) {
    const e = /^\s*E: (\S+)/.exec(line);
    if (e) {
      element = e[1];
      continue;
    }
    const a = /:name\([^)]*\)="([^"]*)"/.exec(line);
    if (a && ['activity', 'activity-alias', 'service', 'receiver', 'provider'].includes(element)) out.push(a[1]);
    if (a) element = null; // only the first android:name of an element is the component's own
  }
  return [...new Set(out)];
}

/** Facts about one APK, read with aapt2, zipalign, apksigner and unzip. Never throws for a bad file: `error` says why. */
export function readApkFacts(apk, { env = process.env } = {}) {
  const facts = { file: basename(apk), path: apk, error: null };
  if (!existsSync(apk)) return { ...facts, error: 'the file does not exist' };
  const bytes = readFileSync(apk);
  Object.assign(facts, { size: bytes.length, sha256: sha256(bytes) });
  const list = run('unzip', ['-Z1', apk]);
  if (list.status !== 0) return { ...facts, error: 'not a readable zip' };
  const entries = list.stdout.split('\n').filter(Boolean);
  const natives = {};
  for (const e of entries) {
    const m = /^lib\/([^/]+)\/([^/]+)$/.exec(e);
    if (m) (natives[m[1]] ??= []).push(m[2]);
  }
  Object.assign(facts, { entries, natives, abis: Object.keys(natives).sort() });
  const aapt = findBuildTool('aapt2', env);
  if (!aapt) return { ...facts, error: 'no aapt2 in an Android build-tools folder (set ANDROID_HOME)' };
  const badging = run(aapt, ['dump', 'badging', apk]).stdout ?? '';
  const pkg = /^package: name='([^']*)' versionCode='([^']*)' versionName='([^']*)'/m.exec(badging);
  Object.assign(facts, {
    appId: pkg?.[1] ?? null,
    versionCode: pkg?.[2] ?? null,
    versionName: pkg?.[3] ?? null,
    minSdk: /^sdkVersion:'(\d+)'|^minSdkVersion:'(\d+)'/m.exec(badging)?.slice(1).find(Boolean) ?? null,
    label: /^application-label:'([^']*)'/m.exec(badging)?.[1] ?? null,
    debuggable: /^application-debuggable/m.test(badging),
    components: manifestComponents(apk, aapt),
  });
  const zipalign = findBuildTool('zipalign', env);
  facts.aligned = zipalign ? run(zipalign, ['-c', '4', apk]).status === 0 : null;
  const apksigner = findBuildTool('apksigner', env);
  if (apksigner) {
    const signed = run(apksigner, ['verify', '--print-certs', apk]);
    facts.signature = {
      verified: signed.status === 0,
      dn: /certificate DN: (.*)/.exec(signed.stdout ?? '')?.[1]?.trim() ?? null,
      sha256: /SHA-256 digest: ([0-9a-f]+)/i.exec(signed.stdout ?? '')?.[1]?.toLowerCase() ?? null,
      output: `${signed.stdout ?? ''}${signed.stderr ?? ''}`.trim(),
    };
  } else {
    facts.signature = null;
  }
  return facts;
}

/** The text of every classes*.dex of an APK, as one buffer (class descriptors and string literals stay readable). */
function dexBytes(apk, entries) {
  const dexes = entries.filter((e) => /^classes\d*\.dex$/.test(e));
  return Buffer.concat(dexes.map((d) => spawnSync('unzip', ['-p', apk, d], { maxBuffer: 1 << 29 }).stdout ?? Buffer.alloc(0)));
}

/** The platform-channel names of the Kotlin sources (`"me.nafiulis.golpo/<name>"` literals). */
export function channelNames(root) {
  const dir = join(root, 'app/android/app/src/main/kotlin');
  const names = new Set();
  const walk = (d) => {
    if (!existsSync(d)) return;
    for (const entry of readdirSync(d, { withFileTypes: true })) {
      const p = join(d, entry.name);
      if (entry.isDirectory()) walk(p);
      else if (entry.name.endsWith('.kt')) for (const m of readFileSync(p, 'utf8').matchAll(/"(me\.nafiulis\.golpo\/[A-Za-z0-9_./]+)"/g)) names.add(m[1]);
    }
  };
  walk(dir);
  return [...names].sort();
}

// ---------------------------------------------------------------------------------------------- the checks

const abiOf = (f) => f.abi;
const label = (f) => f.file;

/** Exactly the four files: one universal and one per shipped ABI. */
function fourFiles(ctx) {
  for (const want of [UNIVERSAL, ...SHIPPED_ABIS]) if (!ctx.files.some((f) => abiOf(f) === want)) ctx.problem(`the ${want} APK is missing`);
  const extra = ctx.files.filter((f) => ![UNIVERSAL, ...SHIPPED_ABIS].includes(abiOf(f)));
  for (const f of extra) ctx.problem(`${label(f)}: not one of universal, ${SHIPPED_ABIS.join(', ')}`);
  if (ctx.files.length === 4 && !extra.length) ctx.note('four APKs: universal and one per ABI');
}

/** Application id, label, plugins, development trust (the build check's reading of an APK, in release mode: nothing is let through). */
function editionAndTrust(ctx) {
  for (const f of ctx.files) {
    const r = verifyAndroid({ apk: f.path, flavour: 'open', root: ctx.root, env: ctx.env, release: true });
    for (const p of r.problems) ctx.problem(`${label(f)}: ${p}`);
    if (!r.problems.length) ctx.note(`${label(f)}: ${r.notes.join('; ')}`);
  }
}

/** One application id, version name and version code in all four, equal to the computed ones. */
function identity(ctx) {
  for (const f of ctx.files) {
    if (f.versionName !== ctx.version.name) ctx.problem(`${label(f)}: version name is ${f.versionName}; the computed one is ${ctx.version.name}`);
    if (String(f.versionCode) !== String(ctx.version.code)) ctx.problem(`${label(f)}: version code is ${f.versionCode}; the computed one is ${ctx.version.code}`);
  }
  for (const key of ['appId', 'versionName', 'versionCode']) {
    const values = new Set(ctx.files.map((f) => f[key]));
    if (values.size > 1) ctx.problem(`the APKs disagree on ${key}: ${ctx.files.map((f) => `${abiOf(f)}=${f[key]}`).join(', ')}`);
  }
  if (ctx.files.length && ctx.files.every((f) => String(f.versionCode) === String(ctx.version.code) && f.versionName === ctx.version.name)) {
    ctx.note(`all ${ctx.files.length} APKs: ${ctx.files[0].appId}, version ${ctx.version.name}, code ${ctx.version.code}`);
  }
}

/**
 * The ABIs inside each file. The universal file holds the three shipped ABIs, complete. A per-ABI file holds its own ABI,
 * complete, and no other ABI's Flutter libraries: small libraries of third-party packages (libdartjni.so and the like)
 * come in every ABI whatever `--target-platform` says, and are reported, not refused.
 */
function abis(ctx) {
  for (const f of ctx.files) {
    const own = abiOf(f) === UNIVERSAL ? [...SHIPPED_ABIS] : [abiOf(f)];
    for (const abi of own) {
      if (!f.abis.includes(abi)) ctx.problem(`${label(f)}: holds no lib/${abi}/ (it holds [${f.abis.join(', ')}])`);
      const missing = REQUIRED_NATIVE.filter((n) => !(f.natives[abi] ?? []).includes(n));
      if (f.abis.includes(abi) && missing.length) ctx.problem(`${label(f)}: lib/${abi}/ lacks ${missing.join(', ')}`);
    }
    for (const abi of f.abis.filter((a) => !own.includes(a))) {
      const flutterLibs = REQUIRED_NATIVE.filter((n) => f.natives[abi].includes(n));
      if (flutterLibs.length) ctx.problem(`${label(f)}: holds ${flutterLibs.join(', ')} of ${abi}; it should hold [${own.join(', ')}] only`);
      else ctx.note(`${label(f)}: lib/${abi}/ holds only third-party stray libraries (${f.natives[abi].join(', ')}); no Flutter library of that ABI`);
    }
  }
}

function minimumSdk(ctx) {
  for (const f of ctx.files) if (String(f.minSdk) !== String(MIN_SDK)) ctx.problem(`${label(f)}: minimum SDK is ${f.minSdk}; it should be ${MIN_SDK}`);
}

function notDebuggable(ctx) {
  for (const f of ctx.files) if (f.debuggable) ctx.problem(`${label(f)}: the application is debuggable`);
}

/** Zip-aligned, and signed with the debug key (the placeholder): anything else is a surprise worth stopping for. */
function placeholderSigning(ctx) {
  for (const f of ctx.files) {
    if (f.aligned === false) ctx.problem(`${label(f)}: not zip-aligned (zipalign -c 4 failed)`);
    else if (f.aligned === null) ctx.problem('zipalign was not found in the Android build-tools');
    if (!f.signature) ctx.problem('apksigner was not found in the Android build-tools');
    else if (!f.signature.verified) ctx.problem(`${label(f)}: the signature does not verify (${f.signature.output.split('\n')[0]})`);
    else if (!/CN=Android Debug/.test(f.signature.dn ?? '')) ctx.problem(`${label(f)}: signed by ${f.signature.dn}, not by the debug key (this command never signs with anything else)`);
  }
  const prints = new Set(ctx.files.map((f) => f.signature?.sha256));
  if (prints.size === 1 && [...prints][0]) ctx.note(`all signed with the DEBUG key (placeholder, SHA-256 ${[...prints][0]}); not a release certificate`);
  else if (prints.size > 1) ctx.problem('the APKs are not all signed by one certificate');
}

/** R8 renames and removes: everything looked up by name must still be there, under its own name. */
function survivesShrinking(ctx) {
  const channels = channelNames(ctx.root);
  for (const f of ctx.files) {
    const dex = dexBytes(f.path, f.entries);
    if (dex.length === 0) {
      ctx.problem(`${label(f)}: no classes.dex`);
      continue;
    }
    const classes = [...new Set([...BY_NAME_CLASSES, ...f.components])];
    const lost = classes.filter((c) => !dex.includes(Buffer.from(`L${c.replaceAll('.', '/')};`, 'utf8')));
    if (lost.length) ctx.problem(`${label(f)}: classes looked up by name are gone or renamed: ${lost.join(', ')}`);
    const lostChannels = channels.filter((c) => !dex.includes(Buffer.from(c, 'utf8')));
    if (lostChannels.length) ctx.problem(`${label(f)}: platform channel names are gone from the code: ${lostChannels.join(', ')}`);
    if (!lost.length && !lostChannels.length) ctx.note(`${label(f)}: ${classes.length} classes looked up by name and ${channels.length} platform channels survive shrinking`);
  }
}

/** The ordered checks. Task 2.4 appends here (the signing certificate against tools/release/signing-fingerprint.txt, the Play services listing). */
export const CHECKS = [fourFiles, editionAndTrust, identity, abis, minimumSdk, notDebuggable, placeholderSigning, survivesShrinking];

/**
 * Checks the APKs. `apks` is [{ file, abi }] (abi is `universal` or an ABI name); `version` is { name, code }.
 * Returns { problems, notes, files }; never throws for a bad file.
 */
export function checkAndroidOpen({ apks, version, root, env = process.env, checks = CHECKS }) {
  const problems = [];
  const notes = [];
  const files = apks.map(({ file, abi }) => ({ abi, ...readApkFacts(file, { env }) }));
  for (const f of files) if (f.error) problems.push(`${f.file}: ${f.error}`);
  const readable = files.filter((f) => !f.error);
  const ctx = { files: readable, version, root, env, problem: (t) => problems.push(t), note: (t) => notes.push(t) };
  if (readable.length === files.length) for (const check of checks) check(ctx);
  return { problems, notes, files };
}

/** The text beside the files. */
export function noteText({ name, code, files }) {
  const rows = files.map((f) => `  ${f.file}\n    ${(f.size / 1048576).toFixed(1)} MiB  versionCode ${code}  SHA-256 ${f.sha256}`).join('\n');
  return `THESE FILES ARE NOT FOR PUBLISHING.

They are the PLACEHOLDER build of the Golpo open edition ${name} (version code ${code}), made by \`make release-android-open\`:
  - signed with the Android DEBUG key (CN=Android Debug), which every developer machine has and nobody should trust;
  - not signed with the release key, which only the owner holds (task 2.5 signs the real files, on the owner's machine);
  - named ${PLACEHOLDER_PREFIX}golpo-open-<version>-<abi>.apk so that they can never match a release asset name.
Install one on a test device or tablet to look at the release build; never attach one to a release, never share it as the app.
An app installed from these cannot be updated by the real release (a different signing certificate): uninstall it first.

${rows}
`;
}

// ------------------------------------------------------------------------------------------------------ CLI

function main(argv) {
  const opts = {};
  for (let i = 0; i < argv.length; i += 2) {
    const k = argv[i];
    if (!['--dir', '--name', '--code', '--root'].includes(k) || argv[i + 1] === undefined) {
      process.stderr.write(`android-open-check: bad argument ${k}\nusage: android-open-check.mjs --dir DIR --name VERSION_NAME --code VERSION_CODE [--root REPO]\n`);
      return 2;
    }
    opts[k.slice(2)] = argv[i + 1];
  }
  if (!opts.dir || !opts.name || !opts.code) {
    process.stderr.write('usage: android-open-check.mjs --dir DIR --name VERSION_NAME --code VERSION_CODE [--root REPO]\n');
    return 2;
  }
  const root = resolve(opts.root ?? join(here, '../..'));
  const dir = resolve(opts.dir);
  const apks = [UNIVERSAL, ...SHIPPED_ABIS].map((abi) => ({ abi, file: join(dir, fileName(opts.name, abi)) }));
  const stray = existsSync(dir) ? readdirSync(dir).filter((n) => !apks.some((a) => basename(a.file) === n) && n !== NOTE_NAME) : [];
  const { problems, notes, files } = checkAndroidOpen({ apks, version: { name: opts.name, code: opts.code }, root });
  for (const s of stray) problems.push(`${s}: an unexpected file in ${dir}`);
  for (const n of notes) process.stdout.write(`  ok    ${n}\n`);
  for (const p of problems) process.stdout.write(`  FAIL  ${p}\n`);
  if (problems.length) {
    process.stdout.write(`android-open-check: ${problems.length} problem(s); these APKs are not a result\n`);
    return 1;
  }
  process.stdout.write('\nPLACEHOLDER build (debug key, not publishable):\n');
  for (const f of files) process.stdout.write(`  ${f.file}\n    ${f.size} bytes  ${f.abi}  SHA-256 ${f.sha256}\n`);
  writeFileSync(join(dir, NOTE_NAME), noteText({ name: opts.name, code: opts.code, files }));
  process.stdout.write(`\nandroid-open-check: PASS (${NOTE_NAME} written beside the files)\n`);
  return 0;
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) process.exit(main(process.argv.slice(2)));
