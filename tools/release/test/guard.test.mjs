// The artefact guard (add-open-distribution task 1.11): tools/release/guard/. Fixture files only (guard-fixture.mjs); the
// real builds are checked by `make guard-flavours`.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, describe, it } from 'node:test';
import { gzipSync } from 'node:zlib';
import { LIST_FILE, REPO_ROOT, main, parseList } from '../guard/guard.mjs';
import { RELEASES_REPOSITORY } from '../altstore.mjs';
import { ABIS, aabFiles, apkFiles, appFiles, elf, ipaFiles, list, macho, openTexts, writeFolder, zip } from './guard-fixture.mjs';

const work = mkdtempSync(join(tmpdir(), 'flavour-guard-'));
after(() => rmSync(work, { recursive: true, force: true }));
let n = 0;
const file = (bytes, ext = 'apk') => {
  const path = join(work, `${n++}.${ext}`);
  writeFileSync(path, bytes);
  return path;
};
const folder = (files) => writeFolder(join(work, `${n++}.app`), files);
const run = (...argv) => {
  const lines = [];
  const code = main(argv, { out: (l) => lines.push(l), err: (l) => lines.push(l), isolation: false }); // the markers alone: isolation.test.mjs runs the isolation check
  return { code, text: lines.join('\n') };
};
const store = (path) => run('--flavour', 'store', path);
const open = (path) => run('--flavour', 'open', path);
const only = (abi, texts) => (a) => (a === abi ? texts : []);

describe('right builds', () => {
  const make = {
    APK: (f) => file(zip(apkFiles(f))),
    AAB: (f) => file(zip(aabFiles(f)), 'aab'),
    IPA: (f) => file(zip(ipaFiles(f)), 'ipa'),
    '.app': (f) => folder(appFiles(f)),
  };
  for (const [kind, build] of Object.entries(make)) {
    it(`a clean store ${kind} passes`, () => {
      const r = store(build('store'));
      assert.equal(r.code, 0, r.text);
      assert.match(r.text, new RegExp(`ok .*nothing of the open edition.*, all ${list.inBoth.length} texts of both editions`));
    });
    it(`a complete open ${kind} passes`, () => {
      const r = open(build('open'));
      assert.equal(r.code, 0, r.text);
      assert.match(r.text, new RegExp(`ok .*all \\d+ open-only markers, all ${list.inBoth.length} texts of both editions`));
    });
  }
  it('an open iOS build without the Android-only update markers passes', () => {
    const androidOnly = list.markers.filter((m) => !m.platforms.includes('ios')).map((m) => m.text);
    assert.ok(androidOnly.length >= 2, 'the updater has Android-only markers');
    assert.ok(androidOnly.includes('SecureReleasesTransport'));
    const texts = openTexts('ios');
    for (const t of androidOnly) assert.ok(!texts.includes(t));
    for (const build of [folder(appFiles('open')), file(zip(ipaFiles('open')), 'ipa')]) {
      const r = open(build);
      assert.equal(r.code, 0, r.text);
    }
  });
  it('an open Android build without an Android-only update marker fails and names it', () => {
    const r = open(file(zip(apkFiles('open', { texts: (abi) => openTexts().filter((t) => t !== 'SecureReleasesTransport') }))));
    assert.equal(r.code, 1, r.text);
    assert.match(r.text, /MISSING .*\[update-transport-code\]/);
  });
  it('a store build that holds an updater marker fails and names it', () => {
    for (const id of ['update-checker-code', 'update-banner-code', 'update-download-name', 'update-transport-code', 'update-settings-ui']) {
      const m = list.markers.find((x) => x.id === id);
      for (const build of [file(zip(apkFiles('store', { texts: () => [m.text] }))), file(zip(ipaFiles('store', { texts: [m.text] })), 'ipa')]) {
        const r = store(build);
        assert.equal(r.code, 1, r.text);
        assert.ok(r.text.includes(`[${id}] ${JSON.stringify(m.text)}`), r.text);
      }
    }
  });
  it('prints one line for every ABI', () => {
    const r = open(file(zip(apkFiles('open'))));
    for (const abi of ABIS) assert.match(r.text, new RegExp(`${abi} lib/${abi}/libapp\\.so: \\d+ open-only texts`));
  });
});

// open-store-plugins design D7: no edition can install a plugin without the warning, so the guard wants the routes and the
// warning in both, and says which build lacks what.
describe('a build of either edition without a text of both', () => {
  for (const flavour of ['store', 'open']) {
    for (const m of list.inBoth) {
      it(`${flavour}: fails without ${m.id} in one ABI, and names it`, () => {
        const r = run('--flavour', flavour, file(zip(apkFiles(flavour, { without: only('armeabi-v7a', [m.text]) }))));
        assert.equal(r.code, 1, r.text);
        assert.ok(r.text.includes(`: lib/armeabi-v7a/libapp.so (armeabi-v7a): [${m.id}] ${JSON.stringify(m.text)} not in the snapshot`), r.text);
        assert.match(r.text, /MISSING/);
        assert.match(r.text, /\(1 finding\)/);
      });
    }
    it(`${flavour}: the install routes without the warning and the risk tick fail on iOS too`, () => {
      const lost = ['unverified-warning', 'unverified-risk-tick'];
      const without = list.inBoth.filter((m) => lost.includes(m.id)).map((m) => m.text);
      assert.equal(without.length, 2);
      const r = run('--flavour', flavour, file(zip(ipaFiles(flavour, { without })), 'ipa'));
      assert.equal(r.code, 1, r.text);
      for (const id of lost) assert.match(r.text, new RegExp(`MISSING .*\\[${id}\\]`));
      assert.match(r.text, /\(2 findings\)/);
    });
    it(`${flavour}: a text listed as built nowhere asks to be moved`, () => {
      const base = flavour === 'open' ? openTexts() : [];
      const r = run('--flavour', flavour, file(zip(apkFiles(flavour, { texts: () => [...base, list.inNoBuild[0].text] }))));
      assert.equal(r.code, 1, r.text);
      assert.match(r.text, new RegExp(`MARKER LIST .*is in the ${flavour} build now: move it from inNoBuild to inBoth`));
    });
  }
  it("the plugins' own update check is no leak of the app's updater", () => {
    // LinkUpdateChecker is in both editions; the app's UpdateChecker is open-only.
    const r = store(file(zip(apkFiles('store', { texts: () => ['LinkUpdateChecker'] }))));
    assert.equal(r.code, 0, r.text);
  });
});

describe('a leaking store build', () => {
  for (const m of [...list.markers, ...list.addresses]) {
    it(`${m.id} is found, in one ABI only, and named`, () => {
      const leaking = m.in === 'dex' ? { dex: m.text } : { texts: only('armeabi-v7a', [m.text]) };
      const r = store(file(zip(apkFiles('store', leaking))));
      assert.equal(r.code, 1, r.text);
      const where = m.in === 'dex' ? 'classes.dex' : 'lib/armeabi-v7a/libapp.so (armeabi-v7a)';
      assert.ok(r.text.includes(`: ${where}: [${m.id}] ${JSON.stringify(m.text)} at byte `), r.text);
      assert.doesNotMatch(r.text, /LEAK .*arm64-v8a/);
    });
  }
  it('is found in the iOS snapshot', () => {
    const r = store(file(zip(ipaFiles('store', { texts: ['AltStore source address: '] })), 'ipa'));
    assert.equal(r.code, 1);
    assert.match(r.text, /LEAK .*Payload\/Runner\.app\/Frameworks\/App\.framework\/App: \[about-altstore\]/);
  });
  it('an address is found in any file, in any letter case, inside a packed file and as a file name', () => {
    const address = RELEASES_REPOSITORY;
    const places = {
      'res/a.xml': Buffer.from(address.toUpperCase(), 'utf16le'),
      'assets/p.golpo': zip({ 'main.js': `fetch("https://github.com/${address}")` }),
      'assets/NOTICES.Z': gzipSync(`see ${address}`),
      [`assets/${address}/x`]: 'x',
    };
    for (const [name, bytes] of Object.entries(places)) {
      const r = store(file(zip(apkFiles('store', { extra: { [name]: bytes } }))));
      assert.equal(r.code, 1, name);
      assert.ok(r.text.includes(`LEAK`) && r.text.includes(name) && r.text.includes('[releases-repository]'), r.text);
    }
  });
  it('a plugin that only the open edition has fails in a store build on Android and iOS, under any name, and as a list entry', () => {
    const plugins = { apk: 'assets/flutter_assets/assets/plugins', ipa: 'Frameworks/App.framework/flutter_assets/assets/plugins' };
    const packed = zip({ 'manifest.json': '{"id":"org.golpo.audnexus"}', 'plugin.js': 'x' });
    const made = {
      apk: (flavour, extra) => file(zip(apkFiles(flavour, { extra }))),
      ipa: (flavour, extra) => file(zip(ipaFiles(flavour, { extra })), 'ipa'),
    };
    for (const [ext, make] of Object.entries(made)) {
      for (const [name, bytes] of [
        [`${plugins[ext]}/org.golpo.audnexus.golpo`, packed],
        [`${plugins[ext]}/org.golpo.audnexus.golpo`, 'not a zip'],
        [`${plugins[ext]}/other.golpo`, packed],
        [`${plugins[ext]}/index.json`, '{"plugins":[{"id":"org.golpo.audnexus"}]}'],
      ]) {
        const r = store(make('store', { [name]: bytes }));
        assert.equal(r.code, 1, `${name}: ${r.text}`);
        assert.ok(r.text.includes(name) && r.text.includes('holds the plugin org.golpo.audnexus, which only the open edition has'), r.text);
        assert.equal(open(make('open', { [name]: bytes })).code, 0, name);
      }
    }
  });
  it('two files whose names differ only in case are both read', () => {
    const r = store(file(zip(apkFiles('store', { extra: { 'res/Ab.xml': RELEASES_REPOSITORY, 'res/aB.xml': 'nothing' } }))));
    assert.equal(r.code, 1);
  });
});

describe('an open build with something missing', () => {
  for (const m of [...list.markers, ...list.addresses]) {
    it(`fails without ${m.id} in one place`, () => {
      const without = m.in === 'dex' ? { dex: '' } : { texts: (abi) => openTexts().filter((t) => abi !== 'x86_64' || t !== m.text) };
      const r = open(file(zip(apkFiles('open', without))));
      assert.equal(r.code, 1, r.text);
      assert.match(r.text, new RegExp(`MISSING .*\\[${m.id}\\]`));
      if (m.in !== 'dex') assert.match(r.text, /MISSING .*lib\/x86_64\/libapp\.so \(x86_64\)/);
      assert.match(r.text, /\(1 finding\)/);
    });
  }
  it('looks at every ABI of an iOS universal binary', () => {
    const texts = openTexts('ios');
    const r = open(folder(appFiles('open', { extra: { 'Frameworks/App.framework/App': macho({ arm64: texts, x86_64: texts.slice(1) }) } })));
    assert.equal(r.code, 1, r.text);
    assert.match(r.text, /MISSING .*\(x86_64\): \[about-open-name\]/);
    assert.match(r.text, /\(1 finding\)/);
  });
});

describe('the wrong flavour named', () => {
  it('an open build called store, and a store build called open, fail and say so', () => {
    const a = store(file(zip(apkFiles('open'))));
    assert.equal(a.code, 1);
    assert.match(a.text, /WRONG EDITION .*is the open edition's, but the caller says store/);
    const b = open(file(zip(ipaFiles('store')), 'ipa'));
    assert.equal(b.code, 1);
    assert.match(b.text, /WRONG EDITION .*is the store edition's, but the caller says open/);
  });
  it('a store package whose code is right but whose id is the open one fails', () => {
    const r = store(file(zip(apkFiles('store', { extra: { 'AndroidManifest.xml': 'me.nafiulis.golpo.open' } }))));
    assert.equal(r.code, 1);
    assert.match(r.text, /WRONG EDITION/);
  });
});

describe('a file that cannot be checked is exit 2, never a pass', () => {
  const good = zip(apkFiles('store'));
  const flipped = Buffer.from(good);
  // A byte in the packed data of the first snapshot, away from the zip's own tables.
  flipped[good.indexOf(Buffer.from('lib/arm64-v8a/libapp.so')) + 60] ^= 0xff;
  const extra = (e) => zip(apkFiles('store', { extra: e }));
  const debug = elf('x86_64', []).toString('latin1').replaceAll('_kDart', '_other');
  const cases = {
    'a truncated file': [good.subarray(0, good.length - 40), /not a readable zip/],
    'a damaged entry': [flipped, /cannot be read/],
    'an entry listed twice': [zip(apkFiles('store'), { twice: 'classes.dex' }), /twice/],
    'not a zip': ['plain text', /not a zip/],
    'an empty file': ['', /not a zip/],
    'an unknown layout': [zip({ 'readme.txt': 'hello' }), /unknown layout/],
    'two apps in one IPA': [zip({ ...ipaFiles('store'), 'Payload/Other.app/Info.plist': 'x' }), /more than one app/],
    'no Dart snapshot': [extra(Object.fromEntries(ABIS.map((a) => [`lib/${a}/libapp.so`, null]))), /no Dart snapshot in it/],
    'an ABI without a Dart snapshot': [extra({ 'lib/x86/libflutter.so': 'engine' }), /lib\/x86\/ holds native code but no Dart snapshot/],
    'an empty snapshot': [extra({ 'lib/x86_64/libapp.so': '' }), /not compiled code of a known ABI/],
    'a snapshot of another ABI than its folder': [extra({ 'lib/x86_64/libapp.so': elf('arm64-v8a', []) }), /is compiled for arm64-v8a/],
    'native code that is not Dart': [extra({ 'lib/x86_64/libapp.so': Buffer.from(debug, 'latin1') }), /not a Dart snapshot/],
    'a snapshot without the control text': [extra({ 'lib/x86_64/libapp.so': Buffer.from(elf('x86_64', []).toString('latin1').replace('licences', 'xxxxxxxx'), 'latin1') }), /control text/],
    'a debug build': [extra({ 'assets/flutter_assets/kernel_blob.bin': 'kernel' }), /debug build/],
    'no Kotlin code': [extra({ 'classes.dex': null }), /no Kotlin code/],
    'no manifest id': [extra({ 'AndroidManifest.xml': 'com.example.other' }), /not a Golpo app/],
    'a damaged packed file': [extra({ 'assets/p.golpo': zip({ a: 'text text text' }).subarray(0, 40) }), /assets\/p\.golpo is not a readable zip/],
    'a damaged gzip file': [extra({ 'assets/N.Z': gzipSync('text text text').subarray(0, 14) }), /damaged gzip/],
    'a damaged universal binary': [zip(ipaFiles('store', { extra: { 'Frameworks/App.framework/App': macho({ arm64: [] }).subarray(0, 90) } })), /damaged universal binary/],
  };
  for (const [name, [bytes, why]] of Object.entries(cases)) {
    it(name, () => {
      const r = store(file(bytes));
      assert.equal(r.code, 2, r.text);
      assert.match(r.text, why);
      assert.match(r.text, /CANNOT CHECK/);
      assert.doesNotMatch(r.text, /: ok /);
    });
  }
  it('a missing file, a folder that is no app and an app folder with a link', () => {
    assert.equal(store(join(work, 'gone.apk')).code, 2);
    assert.match(store(folder({ 'a.txt': 'x' })).text, /unknown layout/);
    const linked = folder(appFiles('store'));
    symlinkSync('Runner', join(linked, 'Other'));
    const r = store(linked);
    assert.equal(r.code, 2);
    assert.match(r.text, /is a link/);
  });
  it('wins over a leak in another file, and every file is still reported', () => {
    const r = run('--flavour', 'store', file('nothing'), file(zip(apkFiles('store', { dex: 'me.nafiulis.golpo/install_source' }))), '--flavour', 'open', file(zip(apkFiles('open'))));
    assert.equal(r.code, 2);
    assert.match(r.text, /CANNOT CHECK/);
    assert.match(r.text, /LEAK/);
    assert.match(r.text, /: ok /);
  });
  it('bad usage: no file, no flavour, an unknown flavour, an unknown option', () => {
    for (const argv of [[], ['x.apk'], ['--flavour', 'beta', 'x.apk'], ['--flavour'], ['--flavour', 'store', '--quiet', 'x.apk']]) assert.equal(run(...argv).code, 2, argv.join(' '));
  });
  it('the command itself exits with these codes', () => {
    const script = join(REPO_ROOT, 'tools/release/guard/guard.mjs');
    const cli = (...a) => spawnSync(process.execPath, [script, ...a], { encoding: 'utf8' }).status;
    // The stand-in files hold no real manifest, which the isolation check refuses to guess at (exit 2); the markers alone, as a program:
    const wrapper = join(work, 'markers-only.mjs');
    writeFileSync(wrapper, `import { main } from ${JSON.stringify(`file://${script}`)}; process.exitCode = main(process.argv.slice(2), { isolation: false });`);
    const markersOnly = (...a) => spawnSync(process.execPath, [wrapper, ...a], { encoding: 'utf8' }).status;
    assert.equal(markersOnly('--flavour', 'store', file(good)), 0);
    assert.equal(markersOnly('--flavour', 'open', file(good)), 1);
    assert.equal(cli('--flavour', 'store', file(good)), 2);
    assert.equal(cli('--flavour', 'store', file('no')), 2);
  });
});

describe('the marker list', () => {
  const raw = JSON.parse(readFileSync(LIST_FILE, 'utf8'));
  it('every text is still in the code of its source file (not only in a comment)', () => {
    for (const m of [...list.inBoth, ...list.markers, ...list.addresses, ...list.inNoBuild]) {
      const code = readFileSync(join(REPO_ROOT, m.source), 'utf8').split('\n').filter((l) => !/^\s*(\/\/|\/?\*|#)/.test(l)).join('\n');
      assert.ok(code.includes(m.text), `${m.id}: ${JSON.stringify(m.text)} is no longer in ${m.source}: no build can hold it, so choose a new marker (tools/release/guard/markers.json)`);
    }
  });
  it('wants every install route and the whole unverified warning in both editions', () => {
    assert.deepEqual(new Set(list.inBoth.map((m) => m.id)), new Set([
      'link-install-ui', 'link-field-ui', 'link-install-code', 'package-download-code', 'repository-install-ui', 'repository-install-code',
      'manifest-link-code', 'manifest-link-fetch', 'file-install-ui', 'file-install-code', 'manifest-file-ui', 'manifest-file-code',
      'unverified-warning', 'unverified-risk-tick', 'about-open-line', 'link-update-checks',
    ]));
    assert.deepEqual(list.inNoBuild.map((m) => m.id), ['qr-install-ui']);
  });
  it('has only distribution texts as open-only: About, the updater, the installer lookup and both addresses', () => {
    for (const m of list.markers) assert.match(m.id, /^(about|update|installer|backup)-/);
    const ids = new Set([...list.markers, ...list.addresses].map((m) => m.id));
    for (const id of ['about-open-name', 'about-direct-install', 'about-releases-page', 'about-altstore', 'update-checker-code', 'update-banner-code', 'installer-lookup-native', 'releases-repository', 'altstore-source']) assert.ok(ids.has(id), id);
  });
  it('no open-only text is part of a text both editions must hold', () => {
    for (const a of [...list.markers, ...list.addresses]) for (const b of list.inBoth) assert.ok(!b.text.toLowerCase().includes(a.text.toLowerCase()), `${a.id} is inside ${b.id}`);
  });
  it('takes the releases address from the one constant, which the open build is given too', () => {
    assert.ok(!readFileSync(LIST_FILE, 'utf8').includes(RELEASES_REPOSITORY));
    assert.equal(list.addresses.find((m) => m.id === 'releases-repository').text, RELEASES_REPOSITORY);
    assert.match(readFileSync(join(REPO_ROOT, 'tools/versions.env'), 'utf8'), new RegExp(`^RELEASES_REPO=${RELEASES_REPOSITORY}$`, 'm'));
  });
  it('refuses a list that would pass by being wrong', () => {
    const broken = (change) => {
      const copy = structuredClone(raw);
      change(copy);
      return () => parseList(copy);
    };
    assert.doesNotThrow(broken(() => {}));
    assert.throws(broken((l) => { l.markers = []; }), /no markers/);
    assert.throws(broken((l) => { delete l.inBoth; }), /no inBoth/);
    assert.throws(broken((l) => { l.inBoth[0].in = 'dex'; l.inBoth[0].platforms = ['android']; }), /Dart snapshots only/);
    assert.throws(broken((l) => { l.inBoth[0].id = l.markers[0].id; }), /used twice/);
    assert.throws(broken((l) => { delete l.addresses; }), /no addresses/);
    assert.throws(broken((l) => { l.controls = []; }), /no controls/);
    assert.throws(broken((l) => { l.markers[0].text = 'short'; }), /too short/);
    assert.throws(broken((l) => { l.markers[1].id = l.markers[0].id; }), /used twice/);
    assert.throws(broken((l) => { l.markers[0].in = 'swift'; }), /dart or dex/);
    assert.throws(broken((l) => { l.markers[0].platforms = []; }), /platforms/);
    assert.throws(broken((l) => { l.markers[0].in = 'dex'; }), /only Android/);
    assert.throws(broken((l) => { delete l.markers[0].source; }), /no source/);
  });
});
