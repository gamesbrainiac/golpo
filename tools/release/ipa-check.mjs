// What `make release-ios-open` checks in the unsigned IPA it made (add-open-distribution task 3.2).
//
// The checks read the IPA FILE (its zip, the property lists and Mach-O binaries inside), never the build folder, so they
// say what a user's signing tool will get. CHECKS is an ordered list of functions (ctx) => void; a check reads ctx.facts
// (readIpaFacts) and reports with ctx.problem(text) and ctx.note(text). One problem fails the command and removes the IPA.
//
// WHAT "UNSIGNED" MEANS HERE. Nothing in the IPA may carry a signature of an identity:
//   - no `_CodeSignature` folder, no `embedded.mobileprovision` or other provisioning profile, no certificate file;
//   - no Apple certificate name (`Apple Development`, `iPhone Distribution`, ...) anywhere in any file;
//   - in a Mach-O, only these are accepted: NO signature at all, or the LINKER-SIGNED ad hoc signature (code directory flags
//     ad hoc + linker-signed, no team id, no CMS signature, no entitlements). That is the signature the linker puts on every
//     arm64 binary it writes (arm64 code must carry some signature to run at all); it names no identity and no developer, it
//     is hashes only, and AltStore and SideStore replace it when they sign. Any other signature (ad hoc without the linker
//     mark, a team id, a CMS signature, embedded entitlements) is a problem: the build step removes them, so one left is
//     something the step could not remove.
//
// WHAT IS NOT IN THE IPA FROM THIS MAC. Every `/Users/` in any file is reported with the file it is in and what it is.
// The only one accepted is the one in the Dart snapshot (`Frameworks/App.framework/App`): the script address of the
// generated plugin registrant (`file:///.../.dart_tool/flutter_build/dart_plugin_registrant.dart`), which is part of the
// compiled snapshot and cannot be stripped. It is reported as a note, never silently.
//
// CLI (used by tools/release/make-ipa.sh):
//   node ipa-check.mjs --ipa FILE --name VERSION_NAME --code VERSION_CODE [--root REPO]
//   Exit 0 / 1 (problems printed) / 2 (usage).
import { existsSync, readFileSync, realpathSync } from 'node:fs';
import { homedir } from 'node:os';
import { basename, dirname, join, posix, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { FIXED_DOS_DATE, FIXED_DOS_TIME, isDir, isLink, readZip, sha256 } from './ipa-zip.mjs';
import { CPU_ARM64, PLATFORM_IOS, looksLikeMachO, parsePlist, platformName, readMachO } from './ipa-formats.mjs';

const here = dirname(fileURLToPath(import.meta.url));

export const APP_NAME = 'Runner.app';
export const APP_PATH = `Payload/${APP_NAME}`;
/** The display name of the open edition (tools/lib/flavour.sh, flavour_ios_display_name). */
export const DISPLAY_NAME = 'Golpo Open';
/** The Live Activity extension: folder name inside PlugIns, and the id suffix after the app's id. */
export const EXTENSION_DIR = 'GolpoDownloadsActivity.appex';
export const EXTENSION_SUFFIX = '.LiveActivity';
export const EXTENSION_POINT = 'com.apple.widgetkit-extension';

/** What Flutter writes as CFBundleShortVersionString: iOS wants dots and digits, so `1.5.0-rc.2` becomes `1.5.0.2`. */
export const iosShortVersion = (name) => name.replace('-rc.', '.');

/** Files that exist only in a debug build of Flutter (JIT kernel and snapshots) or of Xcode (the debug dylib). */
const DEBUG_FILES = ['kernel_blob.bin', 'vm_snapshot_data', 'isolate_snapshot_data', 'isolate_snapshot_instr', 'vm_snapshot_instr'];
const DEBUG_PATTERNS = [/\.debug\.dylib$/, /__preview\.dylib$/];
/** Names of signing material. */
const SIGNING_PATTERNS = [/(^|\/)_CodeSignature(\/|$)/, /\.mobileprovision$/, /\.provisionprofile$/, /(^|\/)CodeResources$/, /\.(p12|pfx|cer|crt|pem|key)$/i];
/** Certificate names that only an embedded certificate or profile contains. */
const CERTIFICATE_STRINGS = ['Apple Development', 'iPhone Developer', 'Apple Distribution', 'iPhone Distribution', 'Developer ID Application'];
const UNSTRIPPABLE_URI = /^file:\/\/\/.*\/\.dart_tool\/flutter_build\/dart_plugin_registrant\.dart$/;
const UNSTRIPPABLE_FILE = 'Frameworks/App.framework/App';

export function readVersionsEnv(root) {
  const path = join(root, 'tools/versions.env');
  const out = {};
  if (!existsSync(path)) return out;
  for (const line of readFileSync(path, 'utf8').split('\n')) {
    const m = /^([A-Z0-9_]+)=(.*)$/.exec(line.trim());
    if (m) out[m[1]] = m[2].replace(/^["']|["']$/g, '');
  }
  return out;
}

const printable = (byte) => byte >= 0x20 && byte < 0x7f;

/** Every `/Users/` in a buffer: the whole printable string around it (at most 800 bytes), distinct. */
function userPaths(data) {
  const found = new Set();
  let at = data.indexOf('/Users/');
  while (at >= 0) {
    let start = at;
    while (start > 0 && at - start < 400 && printable(data[start - 1])) start -= 1;
    let end = at;
    while (end < data.length && end - at < 400 && printable(data[end])) end += 1;
    found.add(data.toString('latin1', start, end));
    at = data.indexOf('/Users/', end);
  }
  return [...found];
}

const isPlist = (name) => /(^|\/)Info\.plist$/.test(name);

/** Reads the IPA once: everything the checks need. `problems` are things that make the file unreadable. */
export function readIpaFacts(path) {
  const buf = readFileSync(path);
  const facts = {
    path, size: buf.length, sha256: sha256(buf), unreadable: null, entries: [], symlinks: [], plists: {}, machos: [], userHits: [], certificateHits: [], unreadableFiles: [],
  };
  let zip;
  try {
    zip = readZip(buf);
  } catch (error) {
    facts.unreadable = error.message;
    return facts;
  }
  facts.entries = zip.entries;
  for (const entry of zip.entries) {
    if (isDir(entry.mode)) continue;
    let data;
    try {
      data = zip.read(entry);
    } catch (error) {
      facts.unreadableFiles.push(error.message);
      continue;
    }
    if (isLink(entry.mode)) {
      facts.symlinks.push({ name: entry.name, target: data.toString('utf8') });
      continue;
    }
    if (isPlist(entry.name)) {
      try {
        facts.plists[entry.name] = parsePlist(data);
      } catch (error) {
        facts.plists[entry.name] = { __unreadable: error.message };
      }
    }
    if (looksLikeMachO(data)) {
      try {
        facts.machos.push({ name: entry.name, slices: readMachO(data) });
      } catch (error) {
        facts.machos.push({ name: entry.name, slices: [], unreadable: error.message });
      }
    }
    const paths = userPaths(data);
    if (paths.length) facts.userHits.push({ name: entry.name, paths });
    for (const needle of CERTIFICATE_STRINGS) if (data.includes(needle)) facts.certificateHits.push({ name: entry.name, needle });
  }
  return facts;
}

const rel = (name) => (name.startsWith(`${APP_PATH}/`) ? name.slice(APP_PATH.length + 1) : name);

/** What a `/Users/` string is, in words. */
export function describePath(text) {
  if (text.startsWith('file:///')) return 'a script address inside the Dart snapshot';
  if (text.includes('/DerivedData/')) return "Xcode's build folder of this Mac (debug map of the linker)";
  if (text.includes('/.pub-cache/') || text.includes('/fvm/')) return 'a package or SDK source folder of this Mac (debug map of the linker)';
  if (/\/(Code|Documents|Developer|Projects|src)\//.test(text)) return 'a source folder of this Mac (debug map of the linker)';
  return 'a path of this Mac';
}

// ----------------------------------------------------------------------------------------------------- checks

function readable(ctx) {
  const { facts } = ctx;
  if (facts.unreadable) ctx.problem(`${basename(facts.path)} is not a readable zip: ${facts.unreadable}`);
  for (const p of facts.unreadableFiles) ctx.problem(p);
  return !facts.unreadable;
}

function layout(ctx) {
  const { facts } = ctx;
  const names = facts.entries.map((e) => e.name);
  const seen = new Set();
  for (const name of names) {
    if (seen.has(name)) ctx.problem(`${name}: listed twice in the zip`);
    seen.add(name);
    if (name.startsWith('/') || name.split('/').includes('..') || name.includes('\\')) ctx.problem(`${name}: an unsafe path (absolute, with .. or with a backslash)`);
    if (!name.startsWith('Payload/')) ctx.problem(`${name}: outside Payload/ (an IPA holds only Payload/${APP_NAME})`);
    if (/(^|\/)(__MACOSX|\.DS_Store|\._[^/]*)(\/|$)/.test(name)) ctx.problem(`${name}: a macOS leftover (never part of an app)`);
  }
  const inPayload = names.filter((n) => n.startsWith('Payload/') && n !== 'Payload/');
  if (!inPayload.every((n) => n === `${APP_PATH}/` || n.startsWith(`${APP_PATH}/`))) {
    const other = [...new Set(inPayload.filter((n) => !n.startsWith(`${APP_PATH}/`) && n !== `${APP_PATH}/`).map((n) => n.split('/')[1]))];
    ctx.problem(`Payload/ holds ${other.join(', ')} besides ${APP_NAME}; it must hold exactly ${APP_NAME}`);
  }
  if (!names.includes(`${APP_PATH}/Info.plist`)) ctx.problem(`${APP_PATH}/Info.plist is missing (no app inside)`);
  for (const link of facts.symlinks) {
    const target = posix.normalize(posix.join(posix.dirname(link.name), link.target));
    if (link.target.startsWith('/') || !target.startsWith(`${APP_PATH}/`)) ctx.problem(`${link.name}: a symbolic link to ${JSON.stringify(link.target)}, which leaves the app (an absolute target would name this Mac)`);
  }
  const odd = facts.entries.filter((e) => e.dosDate !== FIXED_DOS_DATE || e.dosTime !== FIXED_DOS_TIME);
  if (odd.length) ctx.problem(`${odd.length} zip entries (first: ${odd[0].name}) do not carry the fixed time 1980-01-01 00:00:00: the IPA would not be reproducible`);
  const modes = facts.entries.filter((e) => !isLink(e.mode) && ![0o755, 0o644].includes(e.mode & 0o7777));
  if (modes.length) ctx.problem(`${modes.length} zip entries (first: ${modes[0].name}) have a mode other than 0755 or 0644`);
  ctx.note(`${facts.entries.length} zip entries under Payload/${APP_NAME}, fixed time, modes 0755/0644, ${facts.symlinks.length} symbolic link(s) (kept as links)`);
}

const plistOf = (facts, name) => facts.plists[`${APP_PATH}/${name}`];

function identity(ctx) {
  const { facts, version, env } = ctx;
  const app = plistOf(facts, 'Info.plist');
  if (!app || app.__unreadable) {
    ctx.problem(app ? `${APP_PATH}/Info.plist is not a readable property list: ${app.__unreadable}` : `${APP_PATH}/Info.plist is missing`);
    return;
  }
  const appId = env.APP_ID_OPEN;
  const want = [
    ['CFBundleIdentifier', appId],
    ['CFBundleShortVersionString', iosShortVersion(version.name)],
    ['CFBundleVersion', String(version.code)],
    ['MinimumOSVersion', env.IOS_MIN_VERSION],
    ['CFBundleDisplayName', DISPLAY_NAME],
    ['DTPlatformName', 'iphoneos'],
  ];
  for (const [key, expected] of want) {
    if (String(app[key]) !== expected) ctx.problem(`app ${key} is ${JSON.stringify(app[key])}, wanted ${JSON.stringify(expected)}`);
  }
  if (typeof app.CFBundleIdentifier === 'string' && !app.CFBundleIdentifier.endsWith('.open')) ctx.problem(`app bundle id ${app.CFBundleIdentifier} does not end in .open (the store edition's id would clash)`);
  if (app.CFBundleExecutable && !facts.machos.some((m) => m.name === `${APP_PATH}/${app.CFBundleExecutable}`)) ctx.problem(`app executable ${app.CFBundleExecutable} is missing or is not a Mach-O binary`);
  ctx.note(`app ${app.CFBundleIdentifier}, "${app.CFBundleDisplayName}", version ${app.CFBundleShortVersionString} (${version.name}), build ${app.CFBundleVersion}, minimum iOS ${app.MinimumOSVersion}`);

  const appexNames = [...new Set(facts.entries.map((e) => /^Payload\/Runner\.app\/PlugIns\/([^/]+\.appex)\//.exec(e.name)?.[1]).filter(Boolean))];
  if (appexNames.join() !== EXTENSION_DIR) ctx.problem(`the app extensions are [${appexNames.join(', ')}], wanted exactly [${EXTENSION_DIR}] (the Live Activity extension)`);
  const ext = plistOf(facts, `PlugIns/${EXTENSION_DIR}/Info.plist`);
  if (!ext || ext.__unreadable) {
    ctx.problem(`the Live Activity extension's Info.plist (PlugIns/${EXTENSION_DIR}/Info.plist) is ${ext ? 'not readable' : 'missing'}`);
    return;
  }
  const extWant = [
    ['CFBundleIdentifier', `${appId}${EXTENSION_SUFFIX}`],
    ['CFBundleShortVersionString', iosShortVersion(version.name)],
    ['CFBundleVersion', String(version.code)],
    ['MinimumOSVersion', env.IOS_MIN_VERSION],
    ['CFBundleDisplayName', DISPLAY_NAME],
    ['DTPlatformName', 'iphoneos'],
  ];
  for (const [key, expected] of extWant) {
    if (String(ext[key]) !== expected) ctx.problem(`Live Activity extension ${key} is ${JSON.stringify(ext[key])}, wanted ${JSON.stringify(expected)}`);
  }
  if (ext.NSExtension?.NSExtensionPointIdentifier !== EXTENSION_POINT) ctx.problem(`Live Activity extension point is ${JSON.stringify(ext.NSExtension?.NSExtensionPointIdentifier)}, wanted ${EXTENSION_POINT}`);
  ctx.note(`extension ${ext.CFBundleIdentifier}, version ${ext.CFBundleShortVersionString}, build ${ext.CFBundleVersion}, minimum iOS ${ext.MinimumOSVersion}`);
}

const versionNumber = (text) => text.split('.').map(Number).reduce((n, part, i) => n + part / 1000 ** i, 0);

function binaries(ctx) {
  const { facts, env } = ctx;
  if (facts.machos.length === 0) ctx.problem('no Mach-O binary in the IPA');
  let signed = 0;
  for (const macho of facts.machos) {
    const name = rel(macho.name);
    if (macho.unreadable) {
      ctx.problem(`${name}: a Mach-O file that cannot be read (${macho.unreadable})`);
      continue;
    }
    for (const slice of macho.slices) {
      if (slice.cputype !== CPU_ARM64) ctx.problem(`${name}: a ${slice.arch} slice (only arm64 belongs in a device IPA)`);
      if (slice.platform !== PLATFORM_IOS) ctx.problem(`${name}: built for ${slice.platform === null ? 'no platform' : platformName(slice.platform)}, not for an iPhone (iOS)`);
      if (slice.minos && versionNumber(slice.minos) > versionNumber(env.IOS_MIN_VERSION)) ctx.problem(`${name}: needs iOS ${slice.minos}, above the minimum ${env.IOS_MIN_VERSION}`);
      const sig = slice.signature;
      if (!sig) continue;
      signed += 1;
      if (sig.problem) ctx.problem(`${name}: ${sig.problem}`);
      else if (sig.cms) ctx.problem(`${name}: carries a CMS signature (an identity signed it)`);
      else if (sig.teamId) ctx.problem(`${name}: carries the team id ${sig.teamId}`);
      else if (sig.entitlements) ctx.problem(`${name}: has entitlements embedded in its signature (an unsigned build embeds none)`);
      else if (!sig.adhoc || !sig.linkerSigned) ctx.problem(`${name}: has a signature that is not the linker's ad hoc one (code directory flags 0x${(sig.flags ?? 0).toString(16)}; accepted: none, or ad hoc + linker-signed 0x20002)`);
    }
  }
  const archs = new Set(facts.machos.flatMap((m) => m.slices.map((s) => s.arch)));
  ctx.note(`${facts.machos.length} Mach-O binaries, all ${[...archs].join('/')} for iOS devices, none above iOS ${env.IOS_MIN_VERSION}; ${signed} slice(s) carry the linker's ad hoc signature, the rest none`);
}

function noSigningArtefacts(ctx) {
  const { facts } = ctx;
  for (const e of facts.entries) {
    if (SIGNING_PATTERNS.some((p) => p.test(e.name))) ctx.problem(`${rel(e.name)}: a signing artefact (the IPA must be unsigned)`);
  }
  for (const hit of facts.certificateHits) ctx.problem(`${rel(hit.name)}: contains "${hit.needle}", the name of a developer or distribution certificate`);
  ctx.note('no _CodeSignature, no provisioning profile, no certificate file, no certificate name in any file');
}

function releaseBuild(ctx) {
  const { facts } = ctx;
  for (const e of facts.entries) {
    const file = basename(e.name);
    if (DEBUG_FILES.includes(file) || DEBUG_PATTERNS.some((p) => p.test(file))) ctx.problem(`${rel(e.name)}: a file of a debug build (a release build has none)`);
  }
  const app = plistOf(facts, 'Info.plist');
  const bonjour = JSON.stringify(app?.NSBonjourServices ?? []);
  if (/_dart(Vm|observatory)/i.test(bonjour)) ctx.problem(`Info.plist lists the Dart VM service in NSBonjourServices: that is what a debug build adds`);
  const dart = facts.machos.find((m) => m.name === `${APP_PATH}/${UNSTRIPPABLE_FILE}`);
  if (!dart) ctx.problem(`${UNSTRIPPABLE_FILE} (the compiled Dart code) is missing`);
  ctx.note('no JIT kernel or snapshot file, no debug dylib, no Dart VM service advertisement');
}

function hostPaths(ctx) {
  const { facts } = ctx;
  const home = homedir();
  if (facts.userHits.length === 0) {
    ctx.note('no "/Users/" in any file');
    return;
  }
  for (const hit of facts.userHits) {
    const name = rel(hit.name);
    for (const text of hit.paths) {
      const mine = text.includes(home) ? ' (this Mac\'s home folder)' : '';
      const kind = describePath(text);
      if (name === UNSTRIPPABLE_FILE && UNSTRIPPABLE_URI.test(text)) {
        ctx.note(`CANNOT BE STRIPPED: ${name} holds ${text} (${kind}): the compiled Dart snapshot names the generated plugin registrant by the path of the build folder${mine}`);
      } else {
        ctx.problem(`${name}: holds ${text}, ${kind}${mine}`);
      }
    }
  }
  ctx.hits = facts.userHits;
}

export const CHECKS = [readable, layout, identity, binaries, noSigningArtefacts, releaseBuild, hostPaths];

/** Runs the checks on one IPA. Returns { problems, notes, hits, size, sha256 }. */
export function checkIpa({ ipa, version, root, checks = CHECKS }) {
  const env = readVersionsEnv(root);
  const problems = [];
  const notes = [];
  for (const key of ['APP_ID_OPEN', 'IOS_MIN_VERSION']) if (!env[key]) problems.push(`${key} is missing from tools/versions.env`);
  if (!existsSync(ipa)) return { problems: [...problems, `${ipa} does not exist`], notes, hits: [], size: 0, sha256: null };
  const facts = readIpaFacts(ipa);
  const ctx = { facts, version, env, problem: (t) => problems.push(t), note: (t) => notes.push(t), hits: [] };
  if (problems.length === 0) {
    for (const check of checks) {
      check(ctx);
      if (facts.unreadable) break;
    }
  }
  return { problems, notes, hits: ctx.hits, size: facts.size, sha256: facts.sha256 };
}

function main(argv) {
  const opts = {};
  for (let i = 0; i < argv.length; i += 2) opts[argv[i].replace(/^--/, '')] = argv[i + 1];
  if (!opts.ipa || !opts.name || !opts.code) {
    process.stderr.write('usage: ipa-check.mjs --ipa FILE --name VERSION_NAME --code VERSION_CODE [--root REPO]\n');
    return 2;
  }
  const root = resolve(opts.root ?? join(here, '../..'));
  const { problems, notes, size, sha256: hash } = checkIpa({ ipa: resolve(opts.ipa), version: { name: opts.name, code: opts.code }, root });
  for (const n of notes) process.stdout.write(`${n.startsWith('CANNOT BE STRIPPED') ? '  KEPT  ' : '  ok    '}${n}\n`);
  for (const p of problems) process.stdout.write(`  FAIL  ${p}\n`);
  if (problems.length) {
    process.stdout.write(`ipa-check: ${problems.length} problem(s); this IPA is not a result\n`);
    return 1;
  }
  process.stdout.write(`\n${opts.ipa}\n  ${size} bytes  SHA-256 ${hash}\n\nipa-check: PASS\n`);
  return 0;
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) process.exit(main(process.argv.slice(2)));
