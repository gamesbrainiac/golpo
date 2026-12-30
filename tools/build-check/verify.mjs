// What `make build-check` checks in a built artefact (bootstrap-foundation 7.4). Each function returns
// { problems: [text], notes: [text], bytes } and never throws for a bad artefact: a missing or unreadable one is a problem.
//
// Both: the application or bundle id and the label are the flavour's, the bundled plugins inside are byte for byte the
// committed ones of that flavour (and no others: a store build holds none that only the open edition has), no development certificate and no debug-only network trust, no test copy (`.e2e`),
// and no Flutter default icon. These are DEBUG builds: they carry the development-hosts code path by design (the
// release guard, `make guard-dev-trust`, is the check for that), so what is looked for here is the development
// CERTIFICATE and an ATS relaxation, not the code that is compiled out of releases.
import { createHash } from 'node:crypto';
import { existsSync, lstatSync, readFileSync, readdirSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { FLUTTER_DEFAULT_ICON_HASHES } from '../brand/default-icons.mjs';
import { MARKERS, caMarkers, scanArtefact } from '../guardrails/no-dev-trust.mjs';
import { DEVELOPMENT_DIR, neverShippedFile, openEditionOnly, pluginFilesFor, releaseFilesProblems } from '../release/first-party-packages.mjs';

/** Launcher labels by flavour (app/android/app/build.gradle.kts resValue app_name; CFBundleDisplayName on iOS is the store's). */
export const LABELS = Object.freeze({ store: 'Golpo', open: 'Golpo Open' });
const TEST_LABEL = 'Golpo test';
// Debug-safe markers: the development CA's subject name, and App Transport Security relaxations in an Info.plist.
const DEBUG_SAFE_MARKERS = new Set(['dev-ca-subject', 'ats-arbitrary', 'ats-insecure-http', 'ats-local']);

const sha = (buf) => createHash('sha256').update(buf).digest('hex');

/** Reads versions.env into an object (KEY=value lines). */
export function readVersions(root) {
  const out = {};
  for (const line of readFileSync(join(root, 'tools/versions.env'), 'utf8').split('\n')) {
    const m = /^([A-Z0-9_]+)=(.*)$/.exec(line.trim());
    if (m) out[m[1]] = m[2];
  }
  return out;
}

function devMarkers(root, every) {
  const markers = every ? [...MARKERS] : MARKERS.filter((m) => DEBUG_SAFE_MARKERS.has(m.id));
  const ca = join(root, 'tools/mock-store/pki/ca.pem');
  return existsSync(ca) ? markers.concat(caMarkers(readFileSync(ca, 'utf8'))) : markers;
}

/**
 * The findings of the development-trust scan that matter in a debug build (the debug kernel and the plugins of development
 * builds are expected). For a release build every finding of the guard counts. A profile build is optimised like a release
 * and holds none of the development code either, so everything counts but the plugins, which are those of a development build.
 */
function devFindings(artefact, root, mode = 'debug') {
  const expected = { debug: ['debug-kernel', 'never-shipped-plugin'], profile: ['never-shipped-plugin'], release: [] }[mode];
  const r = scanArtefact(artefact, { markers: devMarkers(root, mode !== 'debug') });
  return r.findings.filter((f) => !expected.includes(f.marker.id)).map((f) => `${f.file}: ${f.marker.what}`);
}

/** The plugins inside a debug or profile build are those of app/assets/plugins that its edition has. */
function comparePlugins(root, flavour, inside, read, problems, notes) {
  const want = Object.fromEntries(pluginFilesFor(root, DEVELOPMENT_DIR, flavour));
  const names = Object.keys(want);
  if (names.length === 0) problems.push('app/assets/plugins holds no committed plugins to compare with');
  const missing = names.filter((n) => !inside.has(n));
  const different = names.filter((n) => inside.has(n) && sha(read(n)) !== sha(want[n]));
  const only = flavour === 'store' ? openEditionOnly(root) : [];
  const openOnly = [...inside].filter((n) => neverShippedFile(n, only));
  const extra = [...inside].filter((n) => !(n in want) && !openOnly.includes(n));
  if (openOnly.length) problems.push(`the store build holds plugins that only the open edition has: ${openOnly.join(', ')}`);
  if (missing.length) problems.push(`bundled plugins missing from the build: ${missing.join(', ')}`);
  if (different.length) problems.push(`bundled plugins differ from the committed ones (run make bundle-plugins?): ${different.join(', ')}`);
  if (extra.length) problems.push(`bundled plugins in the build that are not committed: ${extra.join(', ')}`);
  if (!missing.length && !different.length && !extra.length && !openOnly.length && names.length) notes.push(`${names.length} bundled plugin files equal the committed ones`);
}

// ---------------------------------------------------------------------------------------------- Android

function findAapt(env) {
  const homes = [env.ANDROID_HOME, env.ANDROID_SDK_ROOT, join(homedir(), 'Library/Android/sdk'), join(homedir(), 'Android/Sdk')].filter(Boolean);
  for (const home of homes) {
    const dir = join(home, 'build-tools');
    if (!existsSync(dir)) continue;
    for (const tool of ['aapt2', 'aapt']) {
      const found = readdirSync(dir).sort().reverse().map((v) => join(dir, v, tool)).find((p) => existsSync(p));
      if (found) return found;
    }
  }
  return null;
}

/** SHA-256 of every legacy launcher picture of an edition's Android sources (main = store, open = open), from the source tree. */
function editionIconHashes(root, edition) {
  const res = join(root, 'app/android/app/src', edition === 'open' ? 'open' : 'main', 'res');
  const out = new Set();
  if (!existsSync(res)) return out;
  for (const dir of readdirSync(res).filter((d) => d.startsWith('mipmap-'))) {
    for (const f of readdirSync(join(res, dir)).filter((n) => /^ic_launcher.*\.png$/.test(n))) out.add(sha(readFileSync(join(res, dir, f))));
  }
  return out;
}

/**
 * Checks a debug APK of `flavour` ('store' or 'open'), a profile APK with `profile: true` (the full development-trust scan, and
 * the plugins of a development build), or a release APK with `release: true` (the full scan, and the plugins of a release).
 */
export function verifyAndroid({ apk, flavour, root, env = process.env, release = false, profile = false, defaultIcons = FLUTTER_DEFAULT_ICON_HASHES }) {
  const problems = [];
  const notes = [];
  if (!existsSync(apk)) return { problems: [`the build left no APK at ${apk}`], notes, bytes: 0 };
  const bytes = lstatSync(apk).size;
  const v = readVersions(root);
  const wantId = flavour === 'open' ? v.APP_ID_OPEN : v.APP_ID;
  const list = spawnSync('unzip', ['-Z1', apk], { encoding: 'utf8', maxBuffer: 1 << 28 });
  if (list.status !== 0) return { problems: [`${apk} is not a readable zip (unzip said: ${(list.stderr || list.error?.message || '').trim()})`], notes, bytes };
  const entries = new Set(list.stdout.split('\n').filter(Boolean));
  if (!entries.has('AndroidManifest.xml')) problems.push('the APK has no AndroidManifest.xml');
  const read = (name) => spawnSync('unzip', ['-p', apk, name], { maxBuffer: 1 << 29 }).stdout;

  // application id and label
  let badgingText = '';
  const aapt = findAapt(env);
  if (!aapt) {
    problems.push('cannot read the application id and label: no aapt2 in an Android build-tools folder (set ANDROID_HOME)');
  } else {
    const badging = spawnSync(aapt, ['dump', 'badging', apk], { encoding: 'utf8', maxBuffer: 1 << 26 });
    badgingText = badging.stdout ?? '';
    const id = /^package: name='([^']*)'/m.exec(badging.stdout ?? '')?.[1];
    const label = /^application-label:'([^']*)'/m.exec(badging.stdout ?? '')?.[1];
    if (!id) problems.push(`aapt could not read the application id of the APK (${(badging.stderr ?? '').trim() || 'no output'})`);
    else if (id !== wantId) problems.push(`application id is ${id}; the ${flavour} flavour's is ${wantId}`);
    if (id?.endsWith('.e2e')) problems.push(`the APK is the device-test copy (${id}), not an edition`);
    if (label === undefined && id) problems.push('the APK has no application label');
    else if (label === TEST_LABEL) problems.push(`the label is "${TEST_LABEL}": the device-test copy, not an edition`);
    else if (label !== undefined && label !== LABELS[flavour]) problems.push(`label is "${label}"; the ${flavour} flavour's is "${LABELS[flavour]}"`);
    if (id === wantId && label === LABELS[flavour]) notes.push(`id ${id}, label "${label}"`);
  }

  // bundled plugins
  const prefix = 'assets/flutter_assets/assets/plugins/';
  const inside = new Set([...entries].filter((e) => e.startsWith(prefix) && !e.endsWith('/')).map((e) => e.slice(prefix.length)));
  if (release) {
    const wrong = releaseFilesProblems(root, new Map([...inside].map((n) => [n, read(prefix + n)])), flavour);
    problems.push(...wrong);
    if (wrong.length === 0) notes.push(`the bundled plugin files are those of a release (${[...inside].sort().join(', ')})`);
  } else comparePlugins(root, flavour, inside, (n) => read(prefix + n), problems, notes);

  // development certificate and debug-only trust
  if (entries.has('res/raw/golpo_dev_ca.pem') && read('res/raw/golpo_dev_ca.pem').length > 0) problems.push('res/raw/golpo_dev_ca.pem holds a development certificate');
  try {
    problems.push(...devFindings(apk, root, release ? 'release' : profile ? 'profile' : 'debug').map((f) => `development trust: ${f}`));
  } catch (e) {
    problems.push(`the development-trust scan could not run: ${e.message}`);
  }

  // icons
  // A release build shortens resource paths (res/1a.png), so its icons are the ones the manifest names (aapt badging).
  const named = [...badgingText.matchAll(/^application-icon-\d+:'([^']*)'/gm)].map((m) => m[1]).filter((e) => entries.has(e));
  const icons = release && named.length ? [...new Set(named)] : [...entries].filter((e) => /^res\/mipmap-[^/]+\/ic_launcher[^/]*\.(png|xml)$/.test(e));
  if (icons.length === 0) problems.push('the APK has no launcher icon (res/mipmap-*/ic_launcher*, or none named by the manifest)');
  for (const icon of icons) if (icon.endsWith('.png') && defaultIcons.has(sha(read(icon)))) problems.push(`${icon} is the Flutter default icon`);
  // Each edition has its own icon (OPN-106): the open build must not carry the store picture, nor the store build the open one.
  const other = editionIconHashes(root, flavour === 'open' ? 'store' : 'open');
  for (const icon of icons) {
    if (icon.endsWith('.png') && other.has(sha(read(icon)))) problems.push(`${icon} is the ${flavour === 'open' ? 'store' : 'open'} edition's icon, not the ${flavour} edition's`);
  }

  return { problems, notes, bytes };
}

// ------------------------------------------------------------------------------------------------- iOS

function plist(path) {
  const r = spawnSync('plutil', ['-convert', 'json', '-o', '-', path], { encoding: 'utf8' });
  if (r.status !== 0) return null;
  try {
    return JSON.parse(r.stdout);
  } catch {
    return null;
  }
}

function walkFiles(dir, base = dir, out = []) {
  for (const name of readdirSync(dir).sort()) {
    const p = join(dir, name);
    const st = lstatSync(p);
    if (st.isSymbolicLink()) continue;
    if (st.isDirectory()) walkFiles(p, base, out);
    else out.push({ rel: p.slice(base.length + 1), path: p, size: st.size });
  }
  return out;
}

/** Checks an unsigned simulator `.app` of one flavour (store by default). The downloads extension (PlugIns/*.appex) may be absent. */
export function verifyIos({ app, root, flavour = 'store', defaultIcons = FLUTTER_DEFAULT_ICON_HASHES }) {
  const problems = [];
  const notes = [];
  if (!existsSync(app)) return { problems: [`the build left no app at ${app}`], notes, bytes: 0 };
  const files = walkFiles(app);
  const bytes = files.reduce((n, f) => n + f.size, 0);
  const v = readVersions(root);
  const info = plist(join(app, 'Info.plist'));
  if (!info) return { problems: ['Info.plist cannot be read (plutil failed)'], notes, bytes };
  const appId = flavour === 'open' ? v.APP_ID_OPEN : v.APP_ID;

  if (info.CFBundleIdentifier !== appId) problems.push(`bundle id is ${info.CFBundleIdentifier}; the ${flavour} flavour's is ${appId}`);
  if (String(info.CFBundleIdentifier ?? '').endsWith('.e2e')) problems.push('the app is the device-test copy (.e2e)');
  const label = info.CFBundleDisplayName ?? info.CFBundleName;
  if (label !== LABELS[flavour]) problems.push(`label is "${label}"; the ${flavour} flavour's is "${LABELS[flavour]}"`);
  if (label === TEST_LABEL) problems.push(`the label is "${TEST_LABEL}"`);
  if (info.MinimumOSVersion !== v.IOS_MIN_VERSION) problems.push(`MinimumOSVersion is ${info.MinimumOSVersion}; the pin is ${v.IOS_MIN_VERSION}`);
  if (info.CFBundleIdentifier === appId && label === LABELS[flavour] && info.MinimumOSVersion === v.IOS_MIN_VERSION) {
    notes.push(`bundle id ${info.CFBundleIdentifier}, label "${label}", minimum iOS ${info.MinimumOSVersion}`);
  }

  // bundled plugins
  const prefix = 'Frameworks/App.framework/flutter_assets/assets/plugins/';
  const inside = new Set(files.filter((f) => f.rel.startsWith(prefix)).map((f) => f.rel.slice(prefix.length)));
  comparePlugins(root, flavour, inside, (n) => readFileSync(join(app, prefix + n)), problems, notes);

  // development certificate and ATS relaxations
  try {
    problems.push(...devFindings(app, root).map((f) => `development trust: ${f}`));
  } catch (e) {
    problems.push(`the development-trust scan could not run: ${e.message}`);
  }

  // icons
  const icons = files.filter((f) => /^AppIcon[^/]*\.png$/.test(f.rel));
  if (icons.length === 0 || !files.some((f) => f.rel === 'Assets.car')) problems.push('the app has no launcher icon (AppIcon*.png and Assets.car)');
  for (const icon of icons) if (defaultIcons.has(sha(readFileSync(icon.path)))) problems.push(`${icon.rel} is the Flutter default icon`);

  // the downloads extension: accepted present or absent
  const plugIns = join(app, 'PlugIns');
  const appexes = existsSync(plugIns) ? readdirSync(plugIns).filter((n) => n.endsWith('.appex')).sort() : [];
  if (appexes.length === 0) notes.push('no PlugIns/*.appex (no extension built yet: accepted)');
  for (const name of appexes) {
    const ext = plist(join(plugIns, name, 'Info.plist'));
    if (!ext) {
      problems.push(`PlugIns/${name}: Info.plist cannot be read`);
      continue;
    }
    if (!String(ext.CFBundleIdentifier ?? '').startsWith(`${appId}.`)) problems.push(`PlugIns/${name}: bundle id ${ext.CFBundleIdentifier} is not inside ${appId}`);
    if (String(ext.CFBundleIdentifier ?? '').endsWith('.e2e')) problems.push(`PlugIns/${name}: a test copy (.e2e)`);
    if (ext.MinimumOSVersion !== v.IOS_MIN_VERSION) problems.push(`PlugIns/${name}: MinimumOSVersion is ${ext.MinimumOSVersion}; the pin is ${v.IOS_MIN_VERSION}`);
    notes.push(`extension ${name}: ${ext.CFBundleIdentifier}`);
  }
  return { problems, notes, bytes };
}
