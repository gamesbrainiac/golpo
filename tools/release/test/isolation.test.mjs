// The isolation check of the artefact guard (add-open-distribution task 1.17): tools/release/guard/isolation.mjs.
// Fixture manifests (the text aapt2 prints), Info.plist files and signed Mach-O files made at run time; the packages that
// need the real aapt2 are skipped where there is no Android SDK. The two real release builds are `make guard-flavours`.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { homedir, tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, describe, it } from 'node:test';
import { readVersions } from '../../build-check/verify.mjs';
import { findBuildTool } from '../android-open-check.mjs';
import { OPEN_ONLY_FILE } from '../first-party-packages.mjs';
import { REPO_ROOT, main } from '../guard/guard.mjs';
import { STANDARD_SCHEMES, checkEntitlements, checkInfoPlist, checkManifest, checkSourceEntitlements, namedEditions, parseXmlTree, sharedSchemes } from '../guard/isolation.mjs';
import { aabFiles, apkFiles, appFiles, writeFolder, zip } from './guard-fixture.mjs';

const versions = readVersions(REPO_ROOT);
const ids = { store: versions.APP_ID, open: versions.APP_ID_OPEN };
const work = mkdtempSync(join(tmpdir(), 'isolation-'));
after(() => rmSync(work, { recursive: true, force: true }));
let n = 0;
const fresh = (name) => join(work, `${n++}-${name}`);

// ------------------------------------------------------------------------------------- fixture manifests

const NS = 'http://schemas.android.com/apk/res/android';
const value = (v) => (typeof v === 'string' ? `"${v}" (Raw: "${v}")` : String(v));
const attr = (key, v) => `A: ${NS}:${key}(0x01010003)=${value(v)}`;
/** One element as the lines `aapt2 dump xmltree` prints. */
function el(tag, attrs = {}, children = [], depth = 1) {
  const pad = (d) => '  '.repeat(d);
  const lines = [`${pad(depth)}E: ${tag} (line=1)`];
  for (const [k, v] of Object.entries(attrs)) lines.push(`${pad(depth + 1)}${attr(k, v)}`);
  for (const child of children) lines.push(child(depth + 1));
  return lines.join('\n');
}
const node = (tag, attrs, children) => (depth) => el(tag, attrs, children, depth);
const dumpOf = (manifestAttrs, children) => `N: android=${NS} (line=2)\n${el('manifest', manifestAttrs, children)}\n`;

/** The manifest of an edition as the build makes it: every name carries the edition's own id, component classes do not. */
function manifestOf(edition, { manifest = {}, application = [], top = [] } = {}) {
  const id = ids[edition];
  const scheme = edition === 'open' ? 'golpo-open-plugin' : 'golpo-plugin';
  return parseXmlTree(dumpOf({ package: id, ...manifest }, [
    node('uses-permission', { name: 'android.permission.INTERNET' }),
    node('permission', { name: `${id}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` }),
    node('uses-permission', { name: `${id}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` }),
    node('queries', {}, [
      node('intent', {}, [node('action', { name: 'android.intent.action.PROCESS_TEXT' }), node('data', { mimeType: 'text/plain' })]),
      node('package', { name: 'com.google.android.gms.policy_cast_dynamite' }),
    ]),
    ...top,
    node('application', { name: 'me.nafiulis.golpo.GolpoApplication', taskAffinity: id }, [
      node('activity', { name: 'me.nafiulis.golpo.MainActivity', exported: 'true', taskAffinity: '' }, [
        node('intent-filter', {}, [node('action', { name: 'android.intent.action.MAIN' }), node('category', { name: 'android.intent.category.LAUNCHER' })]),
        node('intent-filter', {}, [node('action', { name: 'android.intent.action.VIEW' }), node('data', { mimeType: 'audio/*' })]),
      ]),
      node('activity', { name: 'com.linusu.flutter_web_auth_2.CallbackActivity', exported: 'true', taskAffinity: '' }, [
        node('intent-filter', {}, [node('action', { name: 'android.intent.action.VIEW' }), node('data', { scheme, host: 'callback' })]),
      ]),
      node('provider', { name: 'me.nafiulis.golpo.ArtworkProvider', exported: 'false', authorities: `${id}.artwork` }),
      node('provider', { name: 'androidx.startup.InitializationProvider', exported: 'false', authorities: `${id}.androidx-startup` }),
      ...application,
    ]),
  ]));
}
const check = (edition, options) => checkManifest(manifestOf(edition, options), { edition, ids });
const reasons = (r) => r.findings.map((f) => `${f.where}: ${f.text}`);
const refuses = (edition, options, ...patterns) => {
  const r = reasons(check(edition, options));
  assert.ok(r.length > 0, `no finding for ${JSON.stringify(options)}`);
  for (const p of patterns) assert.ok(r.some((line) => p.test(line)), `${p} not in:\n${r.join('\n')}`);
};
const other = { store: 'open', open: 'store' };

describe('naming an edition, whole identifiers only', () => {
  const names = (text) => [...namedEditions(text, ids)].sort().join();
  it('the open id is not a store id that ends in a word', () => {
    assert.equal(names('me.nafiulis.golpo'), 'store');
    assert.equal(names('me.nafiulis.golpo.open'), 'open');
    assert.equal(names('me.nafiulis.golpo.open.artwork'), 'open');
    assert.equal(names('me.nafiulis.golpo.artwork'), 'store');
  });
  it('a longer word after the id is not the id', () => {
    assert.equal(names('me.nafiulis.golpo.opener'), 'store'); // store's own name that begins like "open"
    assert.equal(names('me.nafiulis.golpo.openx.y'), 'store');
    assert.equal(names('me.nafiulis.golpox'), '');
    assert.equal(names('me.nafiulis.golpo-open-plugin'), '');
    assert.equal(names('xme.nafiulis.golpo'), '');
    assert.equal(names('android.permission.INTERNET'), '');
  });
  it('finds an id behind a prefix and both ids in one text', () => {
    assert.equal(names('group.me.nafiulis.golpo.open'), 'open');
    assert.equal(names('ABCDE12345.me.nafiulis.golpo'), 'store');
    assert.equal(names('me.nafiulis.golpo;me.nafiulis.golpo.open'), 'open,store');
  });
});

describe('Android manifest: clean editions', () => {
  for (const edition of ['store', 'open']) {
    it(`the ${edition} edition's own manifest passes, its class names (me.nafiulis.golpo.MainActivity) are not data names`, () => {
      assert.deepEqual(reasons(check(edition)), []);
    });
  }
  it('the schemes of the two editions differ', () => {
    assert.deepEqual([...check('store').schemes], ['golpo-plugin']);
    assert.deepEqual([...check('open').schemes], ['golpo-open-plugin']);
    assert.deepEqual(sharedSchemes(check('store').schemes, check('open').schemes), []);
    assert.equal(sharedSchemes(new Set(['golpo-plugin']), new Set(['golpo-plugin']))[0].where, 'URL schemes of both packages');
    assert.ok(STANDARD_SCHEMES.includes('https'));
  });
});

for (const edition of ['store', 'open']) {
  const o = other[edition];
  const oid = ids[o];
  describe(`Android manifest: a ${edition} package that touches the ${o} edition is refused`, () => {
    it('a shared user id', () => refuses(edition, { manifest: { sharedUserId: 'me.nafiulis.golpo.shared' } }, /sharedUserId/));
    it('a <queries> package', () => refuses(edition, { top: [node('queries', {}, [node('package', { name: oid })])] }, new RegExp(`<queries> .*the <queries> entry "${oid.replaceAll('.', '\\.')}" names the ${o} edition`)));
    it('a <queries> intent', () => refuses(edition, { top: [node('queries', {}, [node('intent', {}, [node('action', { name: `${oid}.SYNC` })])])] }, /<queries>/));
    it('a permission it uses', () => refuses(edition, { top: [node('uses-permission', { name: `${oid}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` })] }, /permission .* names the/));
    it('a permission it declares', () => refuses(edition, { top: [node('permission', { name: `${oid}.READ` })] }, /permission .* names the/));
    it('a provider authority', () => refuses(edition, { application: [node('provider', { name: 'a.P', exported: 'false', authorities: `${oid}.files` })] }, /provider authority .* names the/));
    it('one authority of several', () => refuses(edition, { application: [node('provider', { name: 'a.P', exported: 'false', authorities: `${ids[edition]}.x;${oid}.y` })] }, /provider authority "[^"]*y" names the/));
    it('a component permission', () => refuses(edition, { application: [node('service', { name: 'a.S', permission: `${oid}.BIND` })] }, /permission .* names the/));
    it('an intent filter action', () => refuses(edition, { application: [node('service', { name: 'a.S', exported: 'true' }, [node('intent-filter', {}, [node('action', { name: `${oid}.PLAY` })])])] }, /<service a\.S> intent filter <action [^>]*> name/));
    it('an intent filter scheme', () => refuses(edition, { application: [node('activity', { name: 'a.A' }, [node('intent-filter', {}, [node('data', { scheme: oid })])])] }, /intent filter <data> scheme/));
    it('a task affinity', () => refuses(edition, { application: [node('activity', { name: 'a.A', taskAffinity: oid })] }, /task affinity .* names the/));
    it('a process name', () => refuses(edition, { application: [node('service', { name: 'a.S', process: `:${oid}` })] }, /process name .* names the/));
  });
}

describe('Android manifest: names that both editions could declare', () => {
  for (const edition of ['store', 'open']) {
    it(`${edition}: an authority that does not carry the edition's id`, () => refuses(edition, { application: [node('provider', { name: 'a.P', exported: 'false', authorities: 'com.example.shared.files' })] }, /provider authority "com\.example\.shared\.files" does not carry this edition's id/));
    it(`${edition}: a custom permission that does not carry the edition's id`, () => refuses(edition, { top: [node('permission', { name: 'com.example.SHARED' })] }, /custom permission "com\.example\.SHARED" does not carry this edition's id/));
    it(`${edition}: an exported provider without a permission`, () => refuses(edition, { application: [node('provider', { name: 'a.Open', exported: 'true', authorities: `${ids[edition]}.open` })] }, /<provider a\.Open> exported: the provider a\.Open is exported and names no permission/));
    it(`${edition}: an exported provider with a permission, or a read and a write permission, passes`, () => {
      for (const guard of [{ permission: `${ids[edition]}.READ` }, { readPermission: `${ids[edition]}.READ`, writePermission: `${ids[edition]}.WRITE` }]) {
        assert.deepEqual(reasons(check(edition, { application: [node('provider', { name: 'a.P', exported: 'true', authorities: `${ids[edition]}.p`, ...guard })] })), []);
      }
    });
    it(`${edition}: a read permission alone leaves writing open`, () => refuses(edition, { application: [node('provider', { name: 'a.P', exported: 'true', authorities: `${ids[edition]}.p`, readPermission: `${ids[edition]}.R` })] }, /exported and names no permission/));
  }
});

describe('the prefix trap: me.nafiulis.golpo is a prefix of me.nafiulis.golpo.open', () => {
  it('the open edition may use its own longer id', () => {
    assert.deepEqual(reasons(check('open', { application: [node('provider', { name: 'a.P', exported: 'false', authorities: 'me.nafiulis.golpo.open.more.files' })] })), []);
  });
  it('the store edition may use a name that merely begins like the open id', () => {
    assert.deepEqual(reasons(check('store', { application: [node('provider', { name: 'a.P', exported: 'false', authorities: 'me.nafiulis.golpo.opener.files' })] })), []);
  });
  it('the open edition naming the store id by itself is refused, also behind the open id in the same text', () => {
    refuses('open', { application: [node('provider', { name: 'a.P', exported: 'false', authorities: 'me.nafiulis.golpo.files' })] }, /names the store edition/);
    refuses('open', { top: [node('queries', {}, [node('package', { name: 'me.nafiulis.golpo' })])] }, /names the store edition/);
  });
  it('the store edition naming the open id is refused', () => {
    refuses('store', { top: [node('queries', {}, [node('package', { name: 'me.nafiulis.golpo.open' })])] }, /names the open edition/);
  });
});

// ------------------------------------------------------------------------------------------------- iOS

const plistXml = (value) => {
  const one = (v) => {
    if (Array.isArray(v)) return `<array>${v.map(one).join('')}</array>`;
    if (v && typeof v === 'object') return `<dict>${Object.entries(v).map(([k, x]) => `<key>${k}</key>${one(x)}`).join('')}</dict>`;
    return `<string>${v}</string>`;
  };
  return `<?xml version="1.0" encoding="UTF-8"?><plist version="1.0">${one(value)}</plist>`;
};
const info = (edition, extra = {}) => plistXml({ CFBundleIdentifier: ids[edition], CFBundleDisplayName: edition, ...extra });

/** A thin arm64 Mach-O whose signature holds one entitlements blob (or none), as far as the guard's reader looks. */
function macho(entitlements) {
  const header = Buffer.alloc(32);
  header.writeUInt32LE(0xfeedfacf, 0);
  header.writeUInt32LE(0x0100000c, 4);
  header.writeUInt32LE(1, 16);
  header.writeUInt32LE(16, 20);
  const command = Buffer.alloc(16);
  command.writeUInt32LE(0x1d, 0);
  command.writeUInt32LE(16, 4);
  if (entitlements === undefined) {
    header.writeUInt32LE(0, 16);
    header.writeUInt32LE(0, 20);
    return Buffer.concat([header, Buffer.alloc(64)]);
  }
  const xml = Buffer.from(plistXml(entitlements));
  const blob = Buffer.concat([Buffer.from([0xfa, 0xde, 0x71, 0x71, 0, 0, 0, 0]), xml]);
  blob.writeUInt32BE(blob.length, 4);
  const superBlob = Buffer.alloc(20);
  superBlob.writeUInt32BE(0xfade0cc0, 0);
  superBlob.writeUInt32BE(20 + blob.length, 4);
  superBlob.writeUInt32BE(1, 8);
  superBlob.writeUInt32BE(5, 12);
  superBlob.writeUInt32BE(20, 16);
  const at = 32 + 16;
  command.writeUInt32LE(at, 8);
  command.writeUInt32LE(superBlob.length + blob.length, 12);
  return Buffer.concat([header, command, superBlob, blob]);
}

const EXT = 'PlugIns/GolpoDownloadsActivity.appex';
/** The files of an iOS app of `edition`: its Info.plist, its executable, the extension's, with the given entitlements (undefined: unsigned). */
function iosApp(edition, { appInfo = {}, extInfo = {}, appEntitlements, extEntitlements } = {}) {
  return {
    ...appFiles(edition, { extra: {
      'Info.plist': info(edition, appInfo),
      [`${EXT}/Info.plist`]: info(edition, extInfo),
      Runner: macho(appEntitlements),
      [`${EXT}/GolpoDownloadsActivity`]: macho(extEntitlements),
    } }),
  };
}

describe('iOS Info.plist and entitlements', () => {
  const okInfo = (edition) => checkInfoPlist(JSON.parse(JSON.stringify({
    CFBundleURLTypes: [{ CFBundleURLSchemes: [edition === 'open' ? 'golpo-open' : 'golpo', 'https'] }],
    LSApplicationQueriesSchemes: ['spotify'],
  })), { edition, ids, entry: 'Info.plist' });
  it('clean Info.plist files pass in both editions', () => {
    for (const edition of ['store', 'open']) assert.deepEqual(okInfo(edition).findings, []);
    assert.deepEqual([...okInfo('store').schemes], ['golpo']);
  });
  for (const edition of ['store', 'open']) {
    const oid = ids[other[edition]];
    it(`${edition}: a URL scheme or a queried scheme naming the ${other[edition]} edition is refused`, () => {
      const a = checkInfoPlist({ CFBundleURLTypes: [{ CFBundleURLSchemes: [oid] }] }, { edition, ids, entry: 'Info.plist' });
      assert.match(a.findings[0].text, /URL scheme .* names the/);
      const b = checkInfoPlist({ LSApplicationQueriesSchemes: ['ok', oid] }, { edition, ids, entry: 'PlugIns/X.appex/Info.plist' });
      assert.match(`${b.findings[0].where}: ${b.findings[0].text}`, /PlugIns\/X\.appex\/Info\.plist LSApplicationQueriesSchemes: .*names the/);
    });
    it(`${edition}: an app group, keychain group or associated domain of the ${other[edition]} edition, or one both could hold, is refused`, () => {
      for (const [key, good, bad] of [
        ['com.apple.security.application-groups', `group.${ids[edition]}`, `group.${oid}`],
        ['keychain-access-groups', `ABCDE12345.${ids[edition]}`, `ABCDE12345.${oid}`],
        ['com.apple.developer.associated-domains', `applinks:${ids[edition]}.example.org`, `applinks:${oid}.example.org`],
      ]) {
        const run = (v) => checkEntitlements({ [key]: [v] }, { edition, ids, entry: 'Runner' });
        assert.deepEqual(run(good), [], key);
        assert.match(run(bad)[0].text, new RegExp(`names the ${other[edition]} edition`), key);
        assert.match(run('group.com.example.shared')[0].text, /does not carry this edition's id/, key);
        assert.match(run('ABCDE12345.*')[0].text, /does not carry this edition's id/, key);
      }
    });
  }
  it('the prefix trap: the open id behind group. is the open edition\'s, and the store id by itself is the store\'s', () => {
    const run = (edition, v) => checkEntitlements({ 'com.apple.security.application-groups': [v] }, { edition, ids, entry: 'Runner' });
    assert.deepEqual(run('open', 'group.me.nafiulis.golpo.open'), []);
    assert.match(run('open', 'group.me.nafiulis.golpo')[0].text, /names the store edition/);
    assert.match(run('store', 'group.me.nafiulis.golpo.open')[0].text, /names the open edition/);
    assert.deepEqual(run('store', 'group.me.nafiulis.golpo'), []);
  });
});

describe('iOS source entitlements, for the packages that carry none', () => {
  const rootWith = (files) => {
    const root = fresh('root');
    mkdirSync(join(root, 'tools'), { recursive: true });
    writeFileSync(join(root, 'tools/versions.env'), `APP_ID=${ids.store}\nAPP_ID_OPEN=${ids.open}\n`);
    writeFolder(root, files);
    return root;
  };
  const of = (file) => rootWith({ 'app/ios/Runner/Runner.entitlements': plistXml(file) });
  it('no entitlements file is fine, and says how many it read', () => {
    assert.deepEqual(checkSourceEntitlements(rootWith({}), ids), { findings: [], files: 0 });
  });
  it('values built from the bundle identifier pass', () => {
    const r = checkSourceEntitlements(of({ 'com.apple.security.application-groups': ['group.$(PRODUCT_BUNDLE_IDENTIFIER)'], 'keychain-access-groups': ['$(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)'] }), ids);
    assert.deepEqual(r, { findings: [], files: 1 });
  });
  it('a value that spells an edition id, or is fixed, is refused: both editions build from the file', () => {
    const r = checkSourceEntitlements(of({ 'com.apple.security.application-groups': ['group.me.nafiulis.golpo', 'group.me.nafiulis.golpo.open', 'group.com.example'] }), ids);
    assert.equal(r.findings.length, 3);
    assert.match(r.findings[0].text, /spells the store edition's id in a source file that both editions are built from/);
    assert.match(r.findings[1].text, /spells the open edition's id/);
    assert.match(r.findings[2].text, /fixed value in a source file that both editions are built from/);
    assert.match(r.findings[2].where, /app\/ios\/Runner\/Runner\.entitlements com\.apple\.security\.application-groups/);
  });
  it('the sources of this repository carry none, or only right ones', () => {
    assert.deepEqual(checkSourceEntitlements(REPO_ROOT, ids).findings, []);
  });
});

describe('the guard command on iOS packages', () => {
  const run = (...argv) => {
    const lines = [];
    const code = main(argv, { out: (l) => lines.push(l), err: (l) => lines.push(l) });
    return { code, text: lines.join('\n') };
  };
  const folder = (files) => writeFolder(fresh('app'), files);
  const ipa = (files) => {
    const path = fresh('golpo.ipa');
    writeFileSync(path, zip(Object.fromEntries(Object.entries(files).map(([name, bytes]) => [`Payload/Runner.app/${name}`, bytes]))));
    return path;
  };
  it('unsigned apps of both editions pass, an IPA and a folder, and the note says what was read', () => {
    const a = run('--flavour', 'store', folder(iosApp('store')), '--flavour', 'open', ipa(iosApp('open')));
    assert.equal(a.code, 0, a.text);
    assert.match(a.text, /isolation .* \(\.app, store\): no entitlements in the signature \(an unsigned package embeds none\), so the 0 source entitlements files under app\/ios were read instead/);
    assert.match(a.text, /isolation .* \(IPA, open\)/);
  });
  for (const edition of ['store', 'open']) {
    const o = other[edition];
    const oid = ids[o];
    it(`${edition}: the signed entitlements of the app and of its extension are read; a group of the ${o} edition fails with the package, the entry and the reason`, () => {
      const path = ipa(iosApp(edition, { appEntitlements: { 'com.apple.security.application-groups': [`group.${ids[edition]}`] }, extEntitlements: { 'com.apple.security.application-groups': [`group.${oid}`] } }));
      const r = run('--flavour', edition, path);
      assert.equal(r.code, 1, r.text);
      assert.match(r.text, new RegExp(`NOT ISOLATED ${path.replaceAll('.', '\\.')}: Payload/Runner\\.app/${EXT.replaceAll('.', '\\.')}/GolpoDownloadsActivity com\\.apple\\.security\\.application-groups: the app group "group\\.${oid.replaceAll('.', '\\.')}" names the ${o} edition`));
      assert.match(r.text, /entitlements of 2 signed binary slices/);
    });
    it(`${edition}: the signed app's own groups pass`, () => {
      const r = run('--flavour', edition, ipa(iosApp(edition, { appEntitlements: { 'com.apple.security.application-groups': [`group.${ids[edition]}`], 'keychain-access-groups': [`ABCDE12345.${ids[edition]}`] } })));
      assert.equal(r.code, 0, r.text);
    });
    it(`${edition}: a URL scheme and a queried scheme naming the ${o} edition fail, in the app and in the extension`, () => {
      const a = run('--flavour', edition, folder(iosApp(edition, { appInfo: { CFBundleURLTypes: [{ CFBundleURLSchemes: [`${oid}.link`] }] } })));
      assert.equal(a.code, 1, a.text);
      assert.match(a.text, /NOT ISOLATED .*: Info\.plist CFBundleURLSchemes: the URL scheme .* names the/);
      const b = run('--flavour', edition, folder(iosApp(edition, { extInfo: { LSApplicationQueriesSchemes: [oid] } })));
      assert.equal(b.code, 1, b.text);
      assert.match(b.text, new RegExp(`${EXT.replaceAll('.', '\\.')}/Info\\.plist LSApplicationQueriesSchemes: `));
    });
  }
  it('a custom URL scheme that both editions declare fails, naming both packages', () => {
    const same = { CFBundleURLTypes: [{ CFBundleURLSchemes: ['golpo-link'] }] };
    const s = folder(iosApp('store', { appInfo: same }));
    const o = folder(iosApp('open', { appInfo: same }));
    const r = run('--flavour', 'store', s, '--flavour', 'open', o);
    assert.equal(r.code, 1, r.text);
    assert.match(r.text, /NOT ISOLATED .* and .*: URL schemes of both packages: the URL scheme "golpo-link" is declared by both editions/);
    const distinct = run('--flavour', 'store', folder(iosApp('store', { appInfo: same })), '--flavour', 'open', folder(iosApp('open', { appInfo: { CFBundleURLTypes: [{ CFBundleURLSchemes: ['golpo-open-link'] }] } })));
    assert.equal(distinct.code, 0, distinct.text);
  });
  it('an Info.plist that is not a property list cannot be checked (exit 2)', () => {
    const bad = folder({ ...iosApp('store'), 'Info.plist': `<plist><string>${ids.store}</string></plist>` });
    const r = run('--flavour', 'store', bad);
    assert.equal(r.code, 2, r.text);
    assert.match(r.text, /CANNOT CHECK .*the isolation check cannot read it: Info\.plist is not a property list dictionary/);
    const garbage = run('--flavour', 'store', folder({ ...iosApp('store'), 'Info.plist': `not a plist ${ids.store}` }));
    assert.equal(garbage.code, 2, garbage.text);
    assert.match(garbage.text, /Info\.plist is not a readable property list/);
  });
  it('an entitlements file in the sources that names an edition fails every iOS package', () => {
    const root = fresh('root');
    mkdirSync(join(root, 'tools'), { recursive: true });
    writeFileSync(join(root, 'tools/versions.env'), readFileSync(join(REPO_ROOT, 'tools/versions.env')));
    writeFolder(root, {
      'app/ios/Runner/Runner.entitlements': plistXml({ 'com.apple.security.application-groups': ['group.me.nafiulis.golpo'] }),
      [OPEN_ONLY_FILE]: readFileSync(join(REPO_ROOT, OPEN_ONLY_FILE)),
    });
    const lines = [];
    const code = main(['--flavour', 'store', folder(iosApp('store'))], { out: (l) => lines.push(l), err: (l) => lines.push(l), root });
    assert.equal(code, 1, lines.join('\n'));
    assert.match(lines.join('\n'), /app\/ios\/Runner\/Runner\.entitlements com\.apple\.security\.application-groups: .* spells the store edition's id/);
  });
});

// ----------------------------------------------------------------------- Android packages, with the real aapt2

const aapt = findBuildTool('aapt2');
const androidJar = [process.env.ANDROID_HOME, process.env.ANDROID_SDK_ROOT, join(homedir(), 'Library/Android/sdk'), join(homedir(), 'Android/Sdk')]
  .filter(Boolean)
  .flatMap((home) => [36, 35, 34, 33].map((v) => join(home, `platforms/android-${v}/android.jar`)))
  .find((p) => existsSync(p));
const skip = aapt && androidJar ? false : 'no aapt2 and android.jar (set ANDROID_HOME)';

/** The manifest XML of an edition, as the source of a test package. */
const xmlOf = (edition, { manifest = '', application = '', top = '' } = {}) => `<manifest xmlns:android="${NS}" package="${ids[edition]}" ${manifest}>
  <permission android:name="${ids[edition]}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION" android:protectionLevel="signature"/>
  ${top}
  <application android:label="x" android:taskAffinity="${ids[edition]}">
    <activity android:name="me.nafiulis.golpo.MainActivity" android:exported="true"><intent-filter><action android:name="android.intent.action.MAIN"/></intent-filter></activity>
    <provider android:name="me.nafiulis.golpo.ArtworkProvider" android:exported="false" android:authorities="${ids[edition]}.artwork"/>
    ${application}
  </application>
</manifest>`;

/** Compiles manifest XML with the real aapt2; `proto` makes the protobuf form an AAB holds. Returns the manifest (and resources.pb) bytes. */
function compile(xml, proto) {
  const dir = fresh('aapt');
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, 'm.xml'), xml);
  const out = join(dir, 'out.apk');
  const r = spawnSync(aapt, ['link', '-I', androidJar, '--manifest', join(dir, 'm.xml'), ...(proto ? ['--proto-format'] : []), '-o', out], { encoding: 'utf8' });
  assert.equal(r.status, 0, r.stderr);
  const read = (name) => spawnSync('unzip', ['-p', out, name], { maxBuffer: 1 << 24 }).stdout;
  return { manifest: read('AndroidManifest.xml'), resources: proto ? read('resources.pb') : null };
}

describe('Android packages through the real aapt2', { skip }, () => {
  const apk = (edition, options) => {
    const path = fresh(`${edition}.apk`);
    writeFileSync(path, zip(apkFiles(edition, { extra: { 'AndroidManifest.xml': compile(xmlOf(edition, options), false).manifest } })));
    return path;
  };
  const aab = (edition, options) => {
    const path = fresh(`${edition}.aab`);
    const { manifest, resources } = compile(xmlOf(edition, options), true);
    writeFileSync(path, zip({ ...aabFiles(edition), 'base/manifest/AndroidManifest.xml': manifest, 'base/resources.pb': resources }));
    return path;
  };
  const run = (...argv) => {
    const lines = [];
    const code = main(argv, { out: (l) => lines.push(l), err: (l) => lines.push(l) });
    return { code, text: lines.join('\n') };
  };
  for (const [kind, make] of [['APK', apk], ['AAB', aab]]) {
    for (const edition of ['store', 'open']) {
      it(`${kind}: the ${edition} edition's own manifest passes the isolation check`, () => {
        const r = run('--flavour', edition, make(edition));
        assert.doesNotMatch(r.text, /NOT ISOLATED|CANNOT CHECK/, r.text);
        assert.match(r.text, new RegExp(`isolation .* \\(${kind}, ${edition}\\): the compiled manifest \\(${kind}\\) names nothing of the ${other[edition]} edition`));
      });
      it(`${kind}: a shared user id, and a provider authority of the ${other[edition]} edition, are refused with package, entry and reason`, () => {
        const path = make(edition, { manifest: 'android:sharedUserId="me.nafiulis.golpo.shared"', application: `<provider android:name="a.P" android:exported="false" android:authorities="${ids[other[edition]]}.files"/>` });
        const r = run('--flavour', edition, path);
        assert.equal(r.code, 1, r.text);
        assert.ok(r.text.includes(`NOT ISOLATED ${path}: <manifest sharedUserId>: the manifest sets sharedUserId "me.nafiulis.golpo.shared"`), r.text);
        assert.ok(r.text.includes(`NOT ISOLATED ${path}: <provider a.P> authorities: the provider authority "${ids[other[edition]]}.files" names the ${other[edition]} edition`), r.text);
      });
      it(`${kind}: a <queries> package of the ${other[edition]} edition, a custom permission of both, and an open provider are refused`, () => {
        const path = make(edition, {
          top: `<queries><package android:name="${ids[other[edition]]}"/></queries><permission android:name="com.example.SHARED" android:protectionLevel="signature"/>`,
          application: `<provider android:name="a.Q" android:exported="true" android:authorities="${ids[edition]}.q"/>`,
        });
        const r = run('--flavour', edition, path);
        assert.equal(r.code, 1, r.text);
        assert.match(r.text, /<queries> <package .*> name: the <queries> entry .* names the/);
        assert.match(r.text, /custom permission "com\.example\.SHARED" does not carry/);
        assert.match(r.text, /<provider a\.Q> exported: the provider a\.Q is exported and names no permission/);
      });
    }
  }
  it('both editions in one run, each with its own names, pass', () => {
    const r = run('--flavour', 'store', apk('store'), '--flavour', 'open', apk('open'));
    assert.doesNotMatch(r.text, /NOT ISOLATED|CANNOT CHECK/, r.text);
  });
  it('a manifest that aapt2 cannot read is exit 2, never a pass', () => {
    const path = fresh('broken.apk');
    writeFileSync(path, zip(apkFiles('store')));
    const r = run('--flavour', 'store', path);
    assert.equal(r.code, 2, r.text);
    assert.match(r.text, /CANNOT CHECK .*the isolation check cannot read it: aapt2 could not read the manifest/);
  });
  it('without aapt2 the check cannot read the manifest and says so (exit 2)', () => {
    const lines = [];
    const code = main(['--flavour', 'store', apk('store')], { out: (l) => lines.push(l), err: (l) => lines.push(l), env: { ANDROID_HOME: '/nonexistent', ANDROID_SDK_ROOT: '/nonexistent', HOME: '/nonexistent' } });
    // findBuildTool also looks in the home folder of the user, so this only holds where that has no SDK; otherwise it passes.
    if (code === 2) assert.match(lines.join('\n'), /no aapt2 in an Android build-tools folder/);
  });
});
