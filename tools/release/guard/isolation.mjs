// The isolation check of the artefact guard (add-open-distribution task 1.17; spec build-flavours, "Data is not shared
// between flavours" and "No cross-reads"). The store edition (me.nafiulis.golpo) and the open edition
// (me.nafiulis.golpo.open) can be installed side by side; neither may share or look at the other's data. This reads what
// the BUILT package says, not the source:
//   Android (APK or AAB): the compiled manifest, through aapt2 (`dump xmltree`; an AAB's protobuf manifest is first
//     converted with `aapt2 convert`, a temporary file that is removed). Refused: a sharedUserId; a <queries> entry,
//     permission, provider authority, intent filter, task affinity or process name that names the OTHER edition; a provider
//     authority or custom permission that does not carry this edition's own id (the other edition could declare the same
//     name: a clash at install, or access); an exported provider without a permission.
//   iOS (IPA or .app): the Info.plist of the app and its extension (URL schemes, LSApplicationQueriesSchemes) and the
//     entitlements embedded in their Mach-O signatures (app groups, keychain access groups, associated domains). An
//     UNSIGNED package, which is what the open release is, embeds none (ipa-check.mjs enforces exactly that), so the package
//     cannot tell: the source `*.entitlements` files under app/ios are read as well. Both editions build from them, so a
//     value there must be built from $(PRODUCT_BUNDLE_IDENTIFIER) and never spell either edition's id.
//   Both editions given in one run: a custom URL scheme that both declare is refused too.
// "Names the other edition" compares WHOLE identifiers: me.nafiulis.golpo is a prefix of me.nafiulis.golpo.open, so the
// longer id wins where both fit (me.nafiulis.golpo.open.artwork is the open edition's, me.nafiulis.golpo.artwork the
// store's, me.nafiulis.golpo.opener the store's) and an id followed by a letter, digit, `_` or `-` is no id at all.
// Component CLASS names (me.nafiulis.golpo.MainActivity, the code's package) are not names of data and are not read.
import { existsSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { findBuildTool } from '../android-open-check.mjs';
import { parsePlist, looksLikeMachO, readMachO } from '../ipa-formats.mjs';
import { zipEntries } from '../ipa-zip.mjs';

export const TYPE = 'isolation';
/** Schemes every app may use; only the others are compared between the editions. */
export const STANDARD_SCHEMES = Object.freeze(['http', 'https', 'content', 'file', 'tel', 'mailto', 'sms', 'geo']);
const EDITIONS = ['store', 'open'];
const ANDROID_NS = /^[^\s=(]*:/;
const IDENT = /[A-Za-z0-9_]/;

// ------------------------------------------------------------------------------------- whole-identifier naming

/** Which editions a text names, by whole identifiers: a Set of 'store' and 'open'. `ids` is { store, open }. */
export function namedEditions(text, ids) {
  const found = new Set();
  const byLength = EDITIONS.map((e) => [e, ids[e]]).sort((a, b) => b[1].length - a[1].length);
  for (let at = 0; at < text.length; at++) {
    if (at > 0 && IDENT.test(text[at - 1])) continue;
    for (const [edition, id] of byLength) {
      if (!text.startsWith(id, at)) continue;
      const after = text[at + id.length];
      if (after !== undefined && (IDENT.test(after) || after === '-')) continue;
      found.add(edition);
      break; // the longest id that fits here is the one named
    }
  }
  return found;
}

const other = (edition) => (edition === 'store' ? 'open' : 'store');

/** A finding for the guard: `where` is the entry inside the package, `text` the whole reason. */
const found = (where, text) => ({ type: TYPE, where, text });

/** The checks every name in the package goes through. `what` says what the name is ("permission", "provider authority"). */
function namer({ edition, ids, push }) {
  return {
    /** The name must not name the other edition. */
    notOther(entry, what, value) {
      if (namedEditions(value, ids).has(other(edition))) push(entry, `the ${what} ${JSON.stringify(value)} names the ${other(edition)} edition (${ids[other(edition)]}); ${edition} and ${other(edition)} are installed side by side and must not name each other`);
    },
    /** The name must be this edition's own, or the other edition could declare the same one. */
    own(entry, what, value) {
      if (!namedEditions(value, ids).has(edition)) push(entry, `the ${what} ${JSON.stringify(value)} does not carry this edition's id (${ids[edition]}), so the ${other(edition)} edition could declare the same name (a clash when both are installed, or access to each other's data)`);
    },
  };
}

// ------------------------------------------------------------------------------------------------ Android

/** Reads the text of `aapt2 dump xmltree` into { tag, attrs: Map, children }. Throws an Error on text that is not a dump. */
export function parseXmlTree(text) {
  const root = { tag: '#root', attrs: new Map(), children: [], indent: -1 };
  const stack = [root];
  let current = null;
  for (const line of text.split('\n')) {
    const element = /^(\s*)E: (\S+)/.exec(line);
    if (element) {
      const node = { tag: element[2], attrs: new Map(), children: [], indent: element[1].length };
      while (stack[stack.length - 1].indent >= node.indent) stack.pop();
      stack[stack.length - 1].children.push(node);
      stack.push(node);
      current = node;
      continue;
    }
    const attr = /^\s*A: (?:[^\s=(]*:)?([\w.-]+)(?:\(0x[0-9a-fA-F]+\))?=(.*)$/.exec(line);
    if (attr && current) {
      const quoted = /^"((?:[^"\\]|\\.)*)"/.exec(attr[2]);
      current.attrs.set(attr[1], quoted ? quoted[1] : attr[2].replace(/ \(Raw: .*\)$/, ''));
    }
  }
  const manifest = root.children.find((c) => c.tag === 'manifest');
  if (!manifest) throw new Error('the dump has no <manifest> element');
  return manifest;
}

function* walk(node, ancestors = []) {
  yield { node, ancestors, path: ancestors.map((a) => a.tag) };
  for (const child of node.children) yield* walk(child, [...ancestors, node]);
}

const COMPONENTS = ['activity', 'activity-alias', 'service', 'receiver', 'provider'];
const isTrue = (v) => v === 'true' || v === '0xffffffff' || v === '-1';

/** The findings of one parsed manifest. `edition` is the edition the caller says the package is. */
export function checkManifest(manifest, { edition, ids }) {
  const findings = [];
  const push = (entry, text) => findings.push(found(entry, text));
  const name = namer({ edition, ids, push });
  const schemes = new Set();
  const label = (node) => `<${node.tag}${node.attrs.has('name') ? ` ${node.attrs.get('name')}` : ''}>`;

  if (manifest.attrs.has('sharedUserId')) push('<manifest sharedUserId>', `the manifest sets sharedUserId ${JSON.stringify(manifest.attrs.get('sharedUserId'))}: apps with one shared user id share their files and processes, which both editions must never do`);

  for (const { node, ancestors, path } of walk(manifest)) {
    const entry = label(node);
    const inQueries = path.includes('queries') || node.tag === 'queries';
    const inFilter = path.includes('intent-filter') || node.tag === 'intent-filter';
    if (inQueries) for (const [key, value] of node.attrs) name.notOther(`<queries> ${entry} ${key}`, '<queries> entry', value);
    if (inFilter && !inQueries) {
      const component = [...ancestors].reverse().find((n) => COMPONENTS.includes(n.tag));
      const where = `${component ? `${label(component)} ` : ''}intent filter ${entry}`;
      for (const [key, value] of node.attrs) name.notOther(`${where} ${key}`, 'intent filter value', value);
      if (node.tag === 'data' && node.attrs.has('scheme')) {
        const scheme = node.attrs.get('scheme').toLowerCase();
        if (!STANDARD_SCHEMES.includes(scheme)) schemes.add(scheme);
      }
    }
    if (['uses-permission', 'uses-permission-sdk-23', 'permission', 'permission-tree', 'permission-group'].includes(node.tag) && node.attrs.has('name')) {
      name.notOther(entry, 'permission', node.attrs.get('name'));
      if (node.tag !== 'uses-permission' && node.tag !== 'uses-permission-sdk-23') name.own(entry, 'custom permission', node.attrs.get('name'));
    }
    for (const key of ['permission', 'readPermission', 'writePermission']) {
      if (node.attrs.has(key)) name.notOther(`${entry} ${key}`, 'permission', node.attrs.get(key));
    }
    for (const key of ['taskAffinity', 'process']) {
      if (node.attrs.has(key)) name.notOther(`${entry} ${key}`, key === 'taskAffinity' ? 'task affinity' : 'process name', node.attrs.get(key));
    }
    if (node.tag === 'provider') {
      for (const authority of (node.attrs.get('authorities') ?? '').split(';').filter(Boolean)) {
        name.notOther(`${entry} authorities`, 'provider authority', authority);
        name.own(`${entry} authorities`, 'provider authority', authority);
      }
      const guarded = node.attrs.has('permission') || (node.attrs.has('readPermission') && node.attrs.has('writePermission'));
      if (isTrue(node.attrs.get('exported')) && !guarded) push(`${entry} exported`, `the provider ${node.attrs.get('name')} is exported and names no permission, so any app, the other edition included, can read it`);
    }
  }
  return { findings, schemes };
}

/** The compiled manifest of an APK or AAB as the text of `aapt2 dump xmltree`; throws an Error with the reason. */
export function dumpManifest({ kind, path, manifest, resources, env = process.env }) {
  const aapt = findBuildTool('aapt2', env);
  if (!aapt) throw new Error('no aapt2 in an Android build-tools folder (set ANDROID_HOME), so the manifest cannot be read');
  const run = (args) => spawnSync(aapt, args, { encoding: 'utf8', maxBuffer: 1 << 28 });
  const say = (r) => (r.stderr || r.error?.message || '').trim() || 'no output';
  if (kind === 'APK') {
    const r = run(['dump', 'xmltree', '--file', 'AndroidManifest.xml', path]);
    if (r.status !== 0 || !r.stdout) throw new Error(`aapt2 could not read the manifest: ${say(r)}`);
    return r.stdout;
  }
  // An AAB holds a protobuf manifest and resource table: they go into a temporary protobuf APK that aapt2 turns into a binary one.
  if (!manifest || !resources) throw new Error('the bundle has no base/manifest/AndroidManifest.xml and base/resources.pb');
  const dir = mkdtempSync(join(tmpdir(), 'golpo-isolation-'));
  try {
    const proto = join(dir, 'proto.apk');
    const binary = join(dir, 'binary.apk');
    const mode = 0o100644;
    writeFileSync(proto, zipEntries([{ path: 'AndroidManifest.xml', mode, data: manifest }, { path: 'resources.pb', mode, data: resources }]));
    const converted = run(['convert', '--output-format', 'binary', '-o', binary, proto]);
    if (converted.status !== 0) throw new Error(`aapt2 could not convert the bundle manifest: ${say(converted)}`);
    const r = run(['dump', 'xmltree', '--file', 'AndroidManifest.xml', binary]);
    if (r.status !== 0 || !r.stdout) throw new Error(`aapt2 could not read the bundle manifest: ${say(r)}`);
    return r.stdout;
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

// -------------------------------------------------------------------------------------------------- iOS

const ENTITLEMENT_KEYS = Object.freeze({
  'com.apple.security.application-groups': 'app group',
  'keychain-access-groups': 'keychain access group',
  'com.apple.developer.associated-domains': 'associated domain',
});

/** A property list that must be a dictionary; throws an Error otherwise (a string or array would be read as "holds nothing"). */
function dictionary(buf, what) {
  let value;
  try {
    value = parsePlist(buf);
  } catch (error) {
    throw new Error(`${what} is not a readable property list: ${error.message}`);
  }
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error(`${what} is not a property list dictionary`);
  return value;
}

const strings = (value) => (Array.isArray(value) ? value.filter((v) => typeof v === 'string') : []);

/** The findings of one Info.plist (a parsed object). `entry` names the file in the package. */
export function checkInfoPlist(info, { edition, ids, entry }) {
  const findings = [];
  const push = (where, text) => findings.push(found(where, text));
  const name = namer({ edition, ids, push });
  const schemes = new Set();
  for (const type of Array.isArray(info.CFBundleURLTypes) ? info.CFBundleURLTypes : []) {
    for (const scheme of strings(type?.CFBundleURLSchemes)) {
      name.notOther(`${entry} CFBundleURLSchemes`, 'URL scheme', scheme);
      if (!STANDARD_SCHEMES.includes(scheme.toLowerCase())) schemes.add(scheme.toLowerCase());
    }
  }
  for (const scheme of strings(info.LSApplicationQueriesSchemes)) name.notOther(`${entry} LSApplicationQueriesSchemes`, 'LSApplicationQueriesSchemes entry', scheme);
  return { findings, schemes };
}

/** The findings of one entitlements dictionary of a SIGNED binary: each group or domain names this edition, never the other. */
export function checkEntitlements(entitlements, { edition, ids, entry }) {
  const findings = [];
  const push = (where, text) => findings.push(found(where, text));
  const name = namer({ edition, ids, push });
  for (const [key, what] of Object.entries(ENTITLEMENT_KEYS)) {
    for (const value of strings(entitlements[key])) {
      name.notOther(`${entry} ${key}`, what, value);
      name.own(`${entry} ${key}`, what, value);
    }
  }
  return findings;
}

const SKIPPED_FOLDERS = new Set(['build', 'Pods', 'node_modules', '.symlinks', '.git', 'DerivedData']);

function entitlementFiles(dir) {
  const out = [];
  if (!existsSync(dir)) return out;
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const full = join(dir, entry.name);
    if (entry.isDirectory() && !SKIPPED_FOLDERS.has(entry.name)) out.push(...entitlementFiles(full));
    else if (entry.isFile() && entry.name.endsWith('.entitlements')) out.push(full);
  }
  return out;
}

/**
 * The entitlements files of the iOS sources (app/ios/**\/*.entitlements). Both editions are built from them, so a value is
 * right only when it is built from $(PRODUCT_BUNDLE_IDENTIFIER) (or the suffix variable the xcconfigs use): a value that
 * spells either edition's id, or any fixed value, would be the same in both editions.
 */
export function checkSourceEntitlements(root, ids) {
  const files = entitlementFiles(join(root, 'app/ios'));
  const findings = [];
  for (const file of files) {
    const entry = file.slice(root.length + 1);
    const plist = dictionary(readFileSync(file), entry);
    for (const [key, what] of Object.entries(ENTITLEMENT_KEYS)) {
      for (const value of strings(plist[key])) {
        const named = namedEditions(value, ids);
        if (named.size) findings.push(found(`${entry} ${key}`, `the ${what} ${JSON.stringify(value)} spells the ${[...named].join(' and ')} edition's id in a source file that both editions are built from; build it from $(PRODUCT_BUNDLE_IDENTIFIER) so each edition gets its own`));
        else if (!/\$\((PRODUCT_BUNDLE_IDENTIFIER|GOLPO_BUNDLE_ID_SUFFIX)\)/.test(value)) findings.push(found(`${entry} ${key}`, `the ${what} ${JSON.stringify(value)} is a fixed value in a source file that both editions are built from, so both would carry it and share what it opens; build it from $(PRODUCT_BUNDLE_IDENTIFIER)`));
      }
    }
  }
  return { findings, files: files.length };
}

// ------------------------------------------------------------------------------------ what the guard calls

const IOS_FILE = /^(?:Payload\/[^/]+\.app\/)?(?:PlugIns\/[^/]+\.appex\/)?[^/]+$/;
const IOS_PLIST = /(?:^|\/)Info\.plist$/;

/**
 * Collects, while the guard goes through the package, the few files this check reads, then judges them.
 *   const iso = collector(layout); iso.offer(name, bytes) for every file; iso.check({ ... }) at the end.
 * `layout` is the guard's own (kind, platform).
 */
export function collector(layout) {
  const kept = new Map();
  return {
    offer(name, bytes) {
      if (layout.platform === 'android') {
        if (name === 'AndroidManifest.xml' || name === 'base/manifest/AndroidManifest.xml' || name === 'base/resources.pb') kept.set(name, bytes);
      } else if (IOS_FILE.test(name) && (IOS_PLIST.test(name) || (looksLikeMachO(bytes) && !/\.(dylib|so)$/.test(name)))) {
        kept.set(name, bytes);
      }
    },
    /** Returns { findings, schemes: Set, notes: [text] }. Throws an Error when the package cannot be judged. */
    check({ path, edition, ids, root, env = process.env }) {
      if (layout.platform === 'android') {
        const tree = dumpManifest({
          kind: layout.kind, path, manifest: kept.get('base/manifest/AndroidManifest.xml'), resources: kept.get('base/resources.pb'), env,
        });
        const { findings, schemes } = checkManifest(parseXmlTree(tree), { edition, ids });
        return { findings, schemes, notes: [`the compiled manifest (${layout.kind}) names nothing of the ${other(edition)} edition`] };
      }
      const findings = [];
      const schemes = new Set();
      const notes = [];
      const plists = [...kept].filter(([n]) => IOS_PLIST.test(n));
      if (plists.length === 0) throw new Error('no Info.plist in the app');
      for (const [entry, bytes] of plists) {
        const info = dictionary(bytes, entry);
        const r = checkInfoPlist(info, { edition, ids, entry });
        findings.push(...r.findings);
        for (const s of r.schemes) schemes.add(s);
      }
      let signed = 0;
      for (const [entry, bytes] of kept) {
        if (IOS_PLIST.test(entry) || !looksLikeMachO(bytes)) continue;
        let slices;
        try {
          slices = readMachO(bytes);
        } catch (error) {
          throw new Error(`${entry} is not a readable Mach-O file: ${error.message}`);
        }
        for (const slice of slices) {
          const xml = slice.signature?.entitlementsPlist;
          if (!xml) continue;
          signed += 1;
          const entitlements = dictionary(xml, `the entitlements embedded in ${entry}`);
          findings.push(...checkEntitlements(entitlements, { edition, ids, entry }));
        }
      }
      const source = checkSourceEntitlements(root, ids);
      findings.push(...source.findings);
      notes.push(signed
        ? `entitlements of ${signed} signed binary slice${signed === 1 ? '' : 's'} and ${source.files} source entitlements file${source.files === 1 ? '' : 's'} read`
        : `no entitlements in the signature (an unsigned package embeds none), so the ${source.files} source entitlements file${source.files === 1 ? '' : 's'} under app/ios were read instead`);
      return { findings, schemes, notes };
    },
  };
}

/** Findings for a custom URL scheme that the store and the open package of one run both declare. */
export function sharedSchemes(store, open) {
  const both = [...store].filter((s) => open.has(s));
  return both.map((s) => found('URL schemes of both packages', `the URL scheme ${JSON.stringify(s)} is declared by both editions, so a link or sign-in callback meant for one could open the other`));
}
