// What `make release-android-open` checks in the four APKs it built (add-open-distribution task 2.3).
//
// The command builds the open edition four times (universal, arm64-v8a, armeabi-v7a, x86_64), each with its own
// `--target-platform`, and calls checkAndroidOpen on the four files. The files are PLACEHOLDERS: signed with the
// debug key, named so that nobody can publish them by mistake (PLACEHOLDER_PREFIX). Task 2.5 brings the real signing.
//
// CHECKS is an ordered list of functions (ctx) => void. A check reads ctx.files (one facts object per APK, see
// readApkFacts) and reports with ctx.problem(text) and ctx.note(text). A problem fails the command and removes the APKs.
//
// Two modes (ctx.mode). `placeholder` (the default, what `make release-android-open` runs): the files are signed with
// the debug key, never publishable. `release` (task 2.5/2.6 use it on the real files): every APK must carry the
// certificate whose SHA-256 fingerprint is in tools/release/signing-fingerprint.txt. The owner creates that file with
// the signing key; while it is missing or empty the result says it is a placeholder and `publishable` stays false.
//
// CLI (used by tools/release/build-android-open.sh):
//   node android-open-check.mjs --dir DIR --name VERSION_NAME --code VERSION_CODE [--root REPO]
//   (the `release` mode is for the library call checkAndroidOpen({ mode: 'release' }); this command is the placeholder one)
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
/** The published certificate fingerprint (SHA-256), committed by the owner when the signing key exists; relative to the repository. */
export const FINGERPRINT_FILE = 'tools/release/signing-fingerprint.txt';
export const NOTE_NAME = 'README-NOT-PUBLISHABLE.txt';
/** What the placeholder build was made from, beside the files (tools/release/build-record.mjs, read by the signing step). */
export const RECORD_NAME = 'BUILD-RECORD.json';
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
      digests: [...new Set([...(signed.stdout ?? '').matchAll(/SHA-256 digest: ([0-9a-f]+)/gi)].map((m) => m[1].toLowerCase()))],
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
 * complete, and NOTHING of another ABI: a device that prefers another ABI would install the file and could not start it
 * (found by task 2.3: libdartjni.so and libdatastore_shared_counter.so used to come in all three; app/android/app/build.gradle.kts
 * now leaves them out of the per-ABI outputs).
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
      ctx.problem(`${label(f)}: holds lib/${abi}/ (${f.natives[abi].join(', ')}); a per-ABI APK must hold [${own.join(', ')}] only`);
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
  if (ctx.mode === 'release') {
    // a release is signed with the published certificate (certificateFingerprint); only alignment and validity are checked here
    for (const f of ctx.files) {
      if (f.aligned === false) ctx.problem(`${label(f)}: not zip-aligned (zipalign -c 4 failed)`);
      if (!f.signature) ctx.problem('apksigner was not found in the Android build-tools');
      else if (!f.signature.verified) ctx.problem(`${label(f)}: the signature does not verify (${f.signature.output.split('\n')[0]})`);
      else if (/CN=Android Debug/.test(f.signature.dn ?? '')) ctx.problem(`${label(f)}: signed with the Android debug key; a release is never signed with it`);
    }
    const prints = new Set(ctx.files.map((f) => f.signature?.sha256));
    if (prints.size > 1) ctx.problem('the APKs are not all signed by one certificate');
    return;
  }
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

/**
 * Reads the published fingerprint: the first line that is not blank or a `#` comment, 64 hex digits (colons and spaces
 * allowed, any case). { state: 'absent' | 'empty' | 'invalid' | 'ok', fingerprint, text }.
 */
export function readPublishedFingerprint(root) {
  const path = join(root, FINGERPRINT_FILE);
  if (!existsSync(path)) return { state: 'absent', fingerprint: null, path };
  const line = readFileSync(path, 'utf8').split('\n').map((l) => l.trim()).find((l) => l && !l.startsWith('#'));
  if (!line) return { state: 'empty', fingerprint: null, path };
  const hex = line.replace(/[:\s]/g, '').toLowerCase();
  if (!/^[0-9a-f]{64}$/.test(hex)) return { state: 'invalid', fingerprint: null, text: line, path };
  return { state: 'ok', fingerprint: hex, path };
}
const colons = (hex) => hex.match(/../g).join(':').toUpperCase();

/**
 * The signing certificate against the published fingerprint (tools/release/signing-fingerprint.txt).
 * - No file, or an empty one: the owner has not created the key. The result is a PLACEHOLDER and says so; `ctx.publishable`
 *   stays false. In `release` mode that is a problem (nothing can be called a release without a published fingerprint).
 * - A malformed one is always a problem.
 * - `release` mode: every APK must carry exactly that certificate.
 * - `placeholder` mode: the files carry the debug key, so they cannot match; that is reported, never published.
 */
function certificateFingerprint(ctx) {
  const published = readPublishedFingerprint(ctx.root);
  if (published.state === 'invalid') {
    ctx.problem(`${FINGERPRINT_FILE} does not hold a SHA-256 fingerprint (64 hex digits): "${published.text}"`);
    return;
  }
  if (published.state !== 'ok') {
    const what = published.state === 'absent' ? 'does not exist' : 'is empty';
    if (ctx.mode === 'release') ctx.problem(`${FINGERPRINT_FILE} ${what}: there is no published certificate fingerprint, so these files are not a release and cannot be published`);
    else ctx.note(`PLACEHOLDER: ${FINGERPRINT_FILE} ${what} (the owner has not created the release key yet); this build is not publishable`);
    return;
  }
  const mismatches = ctx.files.filter((f) => !f.signature?.digests?.length || f.signature.digests.some((d) => d !== published.fingerprint));
  if (ctx.mode === 'release') {
    for (const f of mismatches) {
      ctx.problem(`${label(f)}: signed with certificate ${f.signature?.digests?.length ? f.signature.digests.map(colons).join(', ') : '(none found)'}, not the published ${colons(published.fingerprint)} (${FINGERPRINT_FILE})`);
    }
    if (!mismatches.length) {
      ctx.publishable = true;
      ctx.note(`all ${ctx.files.length} APKs are signed with the published certificate ${colons(published.fingerprint)}`);
    }
  } else if (mismatches.length === ctx.files.length) {
    ctx.note(`PLACEHOLDER: the files carry the debug key, not the published certificate ${colons(published.fingerprint)}; not publishable`);
  } else {
    ctx.note(`PLACEHOLDER: ${ctx.files.length - mismatches.length} of ${ctx.files.length} APKs already carry the published certificate; this command still labels the build a placeholder`);
  }
}

/** The `library | feature` lines of tools/android/play-services-dependencies.txt, as `short name (feature)`. */
function playServicesList(root) {
  const path = join(root, 'tools/android/play-services-dependencies.txt');
  if (!existsSync(path)) return [];
  return readFileSync(path, 'utf8').split('\n').filter((l) => l.trim() && !l.trim().startsWith('#')).map((l) => {
    const [lib, ...feature] = l.split('|');
    return `${lib.trim().split(':').pop()} (${feature.join('|').trim().split(':')[0]})`;
  });
}

/**
 * Play services dependencies: tools/android/check-play-services.sh (task 2.11) on each APK. Every Play services library the
 * Gradle file declares is listed with its feature in tools/android/play-services-dependencies.txt (and the reverse), and the
 * manifest holds no required Google library and no Play services content provider. Its feature lines become notes.
 */
function playServices(ctx) {
  const script = join(ctx.root, 'tools/android/check-play-services.sh');
  if (!existsSync(script)) {
    ctx.problem('tools/android/check-play-services.sh is missing: the Play services dependencies cannot be checked');
    return;
  }
  let listed = false;
  for (const f of ctx.files) {
    const r = run('bash', [script, f.path], { env: ctx.env });
    const out = `${r.stdout ?? ''}${r.stderr ?? ''}`.split('\n').map((l) => l.trim()).filter(Boolean);
    if (r.status !== 0) {
      for (const line of out.filter((l) => /FAIL|not found|usage/.test(l))) ctx.problem(`${label(f)}: ${line.replace(/^check-play-services: (FAIL: )?/, '')}`);
      if (!out.some((l) => /FAIL|not found|usage/.test(l))) ctx.problem(`${label(f)}: check-play-services.sh failed (exit ${r.status})`);
    } else if (!listed) {
      listed = true;
      const entries = out.filter((l) => l.startsWith('optional Play services entry')).length;
      ctx.note(`Play services: nothing required, ${entries} optional manifest entries; declared and listed with their feature: ${playServicesList(ctx.root).join('; ') || 'none'}`);
    }
  }
}

/** The ordered checks. */
export const CHECKS = [fourFiles, editionAndTrust, identity, abis, minimumSdk, notDebuggable, placeholderSigning, certificateFingerprint, playServices, survivesShrinking];

/**
 * Checks the APKs. `apks` is [{ file, abi }] (abi is `universal` or an ABI name); `version` is { name, code }.
 * `mode` is `placeholder` (debug-signed, the default) or `release` (signed with the published certificate).
 * Returns { problems, notes, files, publishable }; `publishable` is true only in release mode with no problem and every
 * APK signed with the certificate of tools/release/signing-fingerprint.txt. Never throws for a bad file.
 */
export function checkAndroidOpen({ apks, version, root, env = process.env, checks = CHECKS, mode = 'placeholder' }) {
  const problems = [];
  const notes = [];
  const files = apks.map(({ file, abi }) => ({ abi, ...readApkFacts(file, { env }) }));
  for (const f of files) if (f.error) problems.push(`${f.file}: ${f.error}`);
  const readable = files.filter((f) => !f.error);
  const ctx = { files: readable, version, root, env, mode, publishable: false, problem: (t) => problems.push(t), note: (t) => notes.push(t) };
  if (readable.length === files.length) for (const check of checks) check(ctx);
  return { problems, notes, files, publishable: mode === 'release' && ctx.publishable && problems.length === 0 };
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
  const stray = existsSync(dir) ? readdirSync(dir).filter((n) => !apks.some((a) => basename(a.file) === n) && n !== NOTE_NAME && n !== RECORD_NAME) : [];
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
