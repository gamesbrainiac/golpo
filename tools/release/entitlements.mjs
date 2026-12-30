// Entitlement audit of the open iPhone edition (add-open-distribution task 3.8, spec open-distribution-ios
// "Entitlements that sideloading cannot grant degrade gracefully" and "Source content").
//
// The open IPA is unsigned and AltStore (or SideStore) re-signs it with the user's own Apple ID, usually a free one, so
// whatever the app declares must be something such an account can hold. This reads the REAL files under app/ios:
//   - every `*.entitlements` file (the app's and each extension's), and the CODE_SIGN_ENTITLEMENTS settings of
//     Runner.xcodeproj/project.pbxproj (a setting that names a missing file is a finding),
//   - the Info.plist of the app and of each extension folder (usage descriptions, background modes, local network keys),
//   - the capability switches the project file may carry (SystemCapabilities).
// and produces the `appPermissions` fragment of the AltStore source: { entitlements: [...], privacy: {...} }, the format
// `altstore.mjs add --permissions <file>` takes. AltStore's own words (https://faq.altstore.io/developers/make-a-source,
// read 2026-12-27): entitlements are "a list of all entitlements used by the app and its app extensions" (application-identifier
// and com.apple.developer.team-identifier need not be listed); privacy is a dictionary of the Info.plist
// `...UsageDescription` keys to their descriptions; AltStore refuses an app whose real permissions differ from the list.
//
// Failures (each names the file and the key):
//   - an entitlement a free Apple ID cannot grant (FREE_ACCOUNT_REFUSED) unless `allow` names it WITH a reason;
//   - a listed entitlement set that differs from the real one (`checkListed`);
//   - an Info.plist setting that needs such an entitlement (remote-notification, voip), or a search in the local network (Bonjour);
//   - a capability switched on in the project file, or an entitlements file the project names but that does not exist.
//
// CLI: node entitlements.mjs [--root <repo>] [--out <file>]   writes the fragment (stdout when no --out)
//      node entitlements.mjs --check <file> [--root <repo>]   fails when the file's list differs from the real one
//      node entitlements.mjs --report [--root <repo>]         one line per capability found (what and where)
//   Exit 0; exit 1 with `entitlements: <reason>` lines on stderr; exit 2 on bad usage.
import { existsSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parsePlist } from './ipa-formats.mjs';

export class EntitlementError extends Error {}

/** Listed in no source file because the signing step adds them to every app. */
export const IMPLICIT = Object.freeze(['application-identifier', 'com.apple.developer.team-identifier', 'com.apple.developer.team-identifer']);

/**
 * Entitlements a free (personal team) Apple ID cannot be given: they need a paid Developer Program membership or an
 * approval from Apple. Not exhaustive by nature: anything starting with a prefix of REFUSED_PREFIXES is refused too.
 * (Apple's "Supported capabilities (iOS)" table, which marks the capabilities a free account lacks.)
 */
export const FREE_ACCOUNT_REFUSED = Object.freeze({
  'aps-environment': 'push notifications need a paid account',
  'com.apple.developer.associated-domains': 'associated domains need a paid account',
  'com.apple.developer.applesignin': 'Sign in with Apple needs a paid account',
  'com.apple.developer.siri': 'Siri needs a paid account',
  'com.apple.developer.healthkit': 'HealthKit needs a paid account',
  'com.apple.developer.homekit': 'HomeKit needs a paid account',
  'com.apple.developer.in-app-payments': 'Apple Pay needs a paid account',
  'com.apple.developer.pass-type-identifiers': 'Wallet needs a paid account',
  'com.apple.developer.networking.vpn.api': 'VPN needs a paid account',
  'com.apple.developer.networking.networkextension': 'network extensions need a paid account',
  'com.apple.developer.networking.multicast': 'multicast networking needs an approval from Apple',
  'com.apple.developer.networking.wifi-info': 'Wi-Fi information needs a paid account',
  'com.apple.developer.nfc.readersession.formats': 'NFC needs a paid account',
  'com.apple.developer.carplay-audio': 'CarPlay needs an approval from Apple (spec: not part of the open build)',
  'com.apple.developer.usernotifications.time-sensitive': 'time-sensitive notifications need a paid account',
  'com.apple.developer.usernotifications.communication': 'communication notifications need a paid account',
  'com.apple.developer.ubiquity-kvstore-identifier': 'iCloud needs a paid account',
  'com.apple.developer.icloud-container-identifiers': 'iCloud needs a paid account',
  'com.apple.developer.icloud-services': 'iCloud needs a paid account',
  'com.apple.developer.game-center': 'Game Center needs a paid account',
  'com.apple.developer.authentication-services.autofill-credential-provider': 'credential providers need a paid account',
  'com.apple.developer.kernel.increased-memory-limit': 'the increased memory limit needs a paid account',
  'com.apple.developer.family-controls': 'Family Controls needs an approval from Apple',
  'com.apple.external-accessory.wireless-configuration': 'wireless accessory configuration needs a paid account',
  'inter-app-audio': 'Inter-App Audio needs a paid account',
  'com.apple.developer.device-information.user-assigned-device-name': 'it needs an approval from Apple',
});
export const REFUSED_PREFIXES = Object.freeze(['com.apple.developer.', 'com.apple.managed.']);
/** Under REFUSED_PREFIXES but fine for a personal team. */
export const FREE_ACCOUNT_GRANTED = Object.freeze(['com.apple.security.application-groups', 'keychain-access-groups', 'get-task-allow', 'com.apple.developer.team-identifier', 'com.apple.developer.team-identifer']);

/** Why a free Apple ID cannot hold `key`, or null when it can (or the key is unknown to the table and its prefixes). */
export function refusalReason(key) {
  if (FREE_ACCOUNT_GRANTED.includes(key)) return null;
  if (Object.hasOwn(FREE_ACCOUNT_REFUSED, key)) return FREE_ACCOUNT_REFUSED[key];
  if (REFUSED_PREFIXES.some((p) => key.startsWith(p))) return 'a capability under Apple\'s developer entitlements that this audit does not know to be open to a personal team';
  return null;
}

/** Info.plist background modes that need an entitlement of the refused kind. */
const MODE_NEEDS = Object.freeze({
  'remote-notification': 'aps-environment (remote push)',
  voip: 'aps-environment (VoIP push)',
  'push-to-talk': 'com.apple.developer.push-to-talk',
});
/**
 * Info.plist keys the owner decision of 2026-12-26 forbids: no Chromecast on iOS, so Golpo searches the local network for
 * nothing. NSLocalNetworkUsageDescription is allowed since add-book-summaries (SUM-202): iOS shows it when Golpo connects to
 * the address of the listener's own AI server. It needs no entitlement, so a free Apple ID can sign the app.
 */
export const FORBIDDEN_PLIST_KEYS = Object.freeze({
  NSBonjourServices: 'there is no search in the local network on iPhone (owner decision of 2026-12-26: no Chromecast on iOS)',
});
/** Info.plist background modes that need no entitlement, with what the app uses them for (shown by --report). */
const MODE_NOTES = Object.freeze({ audio: 'background playback and lock-screen controls', fetch: 'background fetch', processing: 'background processing tasks' });
const SKIPPED = new Set(['build', 'Pods', 'node_modules', '.symlinks', '.git', 'DerivedData', 'Flutter']);

function walk(dir, test, out = []) {
  if (!existsSync(dir)) return out;
  for (const e of readdirSync(dir, { withFileTypes: true })) {
    const full = join(dir, e.name);
    if (e.isDirectory()) {
      if (!SKIPPED.has(e.name)) walk(full, test, out);
    } else if (test(e.name)) out.push(full);
  }
  return out;
}

function readDict(file, root) {
  let value;
  try {
    value = parsePlist(readFileSync(file));
  } catch (error) {
    throw new EntitlementError(`${relative(root, file)} is not a readable property list: ${error.message}`);
  }
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new EntitlementError(`${relative(root, file)} is not a property list dictionary`);
  return value;
}

/** What the iOS sources declare: { entitlementFiles: [{file, keys: {key: value}}], plists: [{file, plist}], projectNotes: [...] , findings: [] } */
export function readSources(root) {
  const ios = join(root, 'app/ios');
  const rel = (f) => relative(root, f);
  const findings = [];
  const entitlementFiles = walk(ios, (n) => n.endsWith('.entitlements')).sort().map((file) => ({ file: rel(file), keys: readDict(file, root) }));
  const plists = walk(ios, (n) => n === 'Info.plist').sort().filter((f) => !f.includes('/RunnerTests/')).map((file) => ({ file: rel(file), plist: readDict(file, root) }));

  const pbx = join(ios, 'Runner.xcodeproj/project.pbxproj');
  if (existsSync(pbx)) {
    const text = readFileSync(pbx, 'utf8');
    for (const m of text.matchAll(/CODE_SIGN_ENTITLEMENTS\s*=\s*"?([^";\n]+?)"?\s*;/g)) {
      const path = m[1].trim();
      if (!existsSync(join(ios, path))) findings.push({ where: 'app/ios/Runner.xcodeproj/project.pbxproj', text: `CODE_SIGN_ENTITLEMENTS names ${path}, which does not exist` });
      else if (!entitlementFiles.some((e) => e.file === rel(join(ios, path)))) findings.push({ where: path, text: 'named by CODE_SIGN_ENTITLEMENTS but not read' });
    }
    // The capability switches of a target (Xcode's "Signing & Capabilities") live in TargetAttributes.SystemCapabilities.
    for (const m of text.matchAll(/(com\.apple\.[A-Za-z0-9.\-]+)\s*=\s*\{\s*enabled\s*=\s*1\s*;/g)) {
      findings.push({ where: 'app/ios/Runner.xcodeproj/project.pbxproj', text: `the capability ${m[1]} is switched on in SystemCapabilities: it needs an entitlement that this audit has to name; add the entitlements file or switch it off` });
    }
    // An entitlements file in the folder that no target names would be dead; fine, it is still audited.
  }
  return { entitlementFiles, plists, findings };
}

const usageKeys = (plist) => Object.keys(plist).filter((k) => /UsageDescription$/.test(k)).sort();

/**
 * The audit of `root`: { entitlements: [sorted keys], privacy: {key: text}, capabilities: [{what, where, entitlement|null,
 * freeAccount}], findings: [{where, text}] }. `allow` is { "<entitlement>": "<reason>" }: an entitlement a free Apple ID
 * cannot grant passes only when named here with a non-empty reason.
 */
export function audit(root, { allow = {} } = {}) {
  const { entitlementFiles, plists, findings: projectFindings } = readSources(root);
  const findings = [...projectFindings];
  const capabilities = [];
  const entitlements = new Set();
  const privacy = {};

  for (const { file, keys } of entitlementFiles) {
    for (const key of Object.keys(keys)) {
      if (!IMPLICIT.includes(key)) entitlements.add(key);
      const why = refusalReason(key);
      capabilities.push({ what: key, where: file, entitlement: key, freeAccount: why === null });
      if (why === null) continue;
      const reason = allow[key];
      if (typeof reason !== 'string' || reason.trim() === '') findings.push({ where: `${file} ${key}`, text: `a free Apple ID cannot grant this entitlement (${why}); remove it or name it in the allow list with a reason` });
    }
  }
  for (const { file, plist } of plists) {
    for (const key of usageKeys(plist)) {
      if (typeof plist[key] !== 'string' || plist[key].trim() === '') findings.push({ where: `${file} ${key}`, text: 'a usage description must be plain text, not empty' });
      else {
        privacy[key] = plist[key];
        capabilities.push({ what: key, where: file, entitlement: null, freeAccount: true });
      }
    }
    for (const [key, why] of Object.entries(FORBIDDEN_PLIST_KEYS)) if (key in plist) findings.push({ where: `${file} ${key}`, text: why });
    for (const mode of Array.isArray(plist.UIBackgroundModes) ? plist.UIBackgroundModes : []) {
      if (MODE_NEEDS[mode]) {
        const reason = allow[`UIBackgroundModes:${mode}`];
        if (typeof reason !== 'string' || reason.trim() === '') findings.push({ where: `${file} UIBackgroundModes`, text: `the background mode ${mode} needs ${MODE_NEEDS[mode]}, which a free Apple ID cannot grant (spec: no remote push dependency)` });
      } else capabilities.push({ what: `background mode ${mode}${MODE_NOTES[mode] ? ` (${MODE_NOTES[mode]})` : ''}`, where: file, entitlement: null, freeAccount: true });
    }
    if (plist.NSSupportsLiveActivities === true) capabilities.push({ what: 'Live Activities (NSSupportsLiveActivities)', where: file, entitlement: null, freeAccount: true });
    if (typeof plist.NSExtension === 'object' && plist.NSExtension) capabilities.push({ what: `app extension ${plist.NSExtension.NSExtensionPointIdentifier ?? ''}`.trim(), where: file, entitlement: null, freeAccount: true });
  }
  for (const key of Object.keys(allow)) {
    if (typeof allow[key] !== 'string' || allow[key].trim() === '') findings.push({ where: `allow ${key}`, text: 'an allowed entitlement needs a reason' });
  }
  return { entitlements: [...entitlements].sort(), privacy, capabilities, findings };
}

/** The `appPermissions` fragment, or throws an EntitlementError listing every finding. */
export function generate(root, options) {
  const result = audit(root, options);
  if (result.findings.length) throw new EntitlementError(result.findings.map((f) => `${f.where}: ${f.text}`).join('\n'));
  return { entitlements: result.entitlements, privacy: result.privacy };
}

/** Findings when `listed` ({entitlements, privacy}) differs from what the files declare. */
export function checkListed(listed, root, options) {
  const real = audit(root, options);
  const findings = real.findings.map((f) => `${f.where}: ${f.text}`);
  const have = new Set(Array.isArray(listed?.entitlements) ? listed.entitlements : []);
  const want = new Set(real.entitlements);
  for (const k of want) if (!have.has(k)) findings.push(`entitlement ${k} is declared in the files but missing from the list`);
  for (const k of have) if (!want.has(k)) findings.push(`entitlement ${k} is listed but declared in no entitlements file`);
  const listedPrivacy = listed?.privacy && typeof listed.privacy === 'object' ? listed.privacy : {};
  for (const k of Object.keys(real.privacy)) {
    if (!(k in listedPrivacy)) findings.push(`privacy key ${k} is in an Info.plist but missing from the list`);
    else if (listedPrivacy[k] !== real.privacy[k]) findings.push(`privacy key ${k} is described differently in the list and in the Info.plist`);
  }
  for (const k of Object.keys(listedPrivacy)) if (!(k in real.privacy)) findings.push(`privacy key ${k} is listed but in no Info.plist`);
  return findings;
}

// ------------------------------------------------------------------------------------------------------------- CLI
const here = dirname(fileURLToPath(import.meta.url));
function main(argv) {
  const opts = {};
  const flags = new Set(['--report']);
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (flags.has(a)) opts[a.slice(2)] = true;
    else if (['--root', '--out', '--check'].includes(a) && i + 1 < argv.length) opts[a.slice(2)] = argv[++i];
    else {
      process.stderr.write(`entitlements: bad usage: ${a}\n`);
      return 2;
    }
  }
  const root = opts.root ?? join(here, '../..');
  try {
    if (opts.report) {
      const r = audit(root);
      for (const c of r.capabilities) process.stdout.write(`${c.what}\t${c.where}\t${c.entitlement ?? 'no entitlement'}\t${c.freeAccount ? 'free Apple ID: yes' : 'free Apple ID: NO'}\n`);
      if (r.capabilities.length === 0) process.stdout.write('nothing declared\n');
      for (const f of r.findings) process.stderr.write(`entitlements: ${f.where}: ${f.text}\n`);
      return r.findings.length ? 1 : 0;
    }
    if (opts.check) {
      const problems = checkListed(JSON.parse(readFileSync(opts.check, 'utf8')), root);
      for (const p of problems) process.stderr.write(`entitlements: ${p}\n`);
      if (!problems.length) process.stdout.write(`entitlements: ${opts.check} matches the files\n`);
      return problems.length ? 1 : 0;
    }
    const text = `${JSON.stringify(generate(root), null, 2)}\n`;
    if (opts.out) writeFileSync(opts.out, text);
    else process.stdout.write(text);
    return 0;
  } catch (error) {
    process.stderr.write(`entitlements: ${error.message}\n`);
    return 1;
  }
}
if (process.argv[1] === fileURLToPath(import.meta.url)) process.exit(main(process.argv.slice(2)));
