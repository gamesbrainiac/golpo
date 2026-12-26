// The IPA check and the reproducible packing of `make release-ios-open` (task 3.2) on stand-in app bundles: no Xcode.
// A good bundle, then one test per fault, each of which must fail the check with a message that names the fault.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync, rmSync, symlinkSync, utimesSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { after, describe, it } from 'node:test';
import { checkIpa, iosShortVersion } from '../ipa-check.mjs';
import { parsePlist, readMachO } from '../ipa-formats.mjs';
import { packApp, readZip, zipEntries } from '../ipa-zip.mjs';
import { REGISTRANT, REAL_ROOT, binaryPlist, fat, machO, writeApp, xmlPlist } from './make-ipa-fixture.mjs';
import { tempDir } from './android-open-fixture.mjs';

const dirs = [];
const scratch = () => {
  const d = tempDir('golpo-ipa-test-');
  dirs.push(d);
  return d;
};
after(() => {
  dirs.forEach((d) => rmSync(d, { recursive: true, force: true }));
});

const VERSION = { name: '0.0.1-rc.1', code: '101' };
/** Writes a bundle with `options`, packs it, checks the IPA file. */
function check(options = {}, version = VERSION) {
  const dir = scratch();
  const app = writeApp(dir, options);
  const ipa = join(dir, 'golpo-open.ipa');
  writeFileSync(ipa, packApp(app, 'Runner.app'));
  return checkIpa({ ipa, version, root: REAL_ROOT });
}
const fails = (options, pattern, version) => {
  const r = check(options, version);
  assert.ok(r.problems.some((p) => pattern.test(p)), `wanted a problem matching ${pattern}; got:\n${r.problems.join('\n')}`);
  return r;
};

describe('a good bundle', () => {
  const r = check();
  it('passes with no problem', () => assert.deepEqual(r.problems, []));
  it('says what it found: ids, version, binaries, no signing, no host path but the one it cannot strip', () => {
    const text = r.notes.join('\n');
    assert.match(text, /app me\.nafiulis\.golpo\.open, "Golpo Open", version 0\.0\.1\.1 \(0\.0\.1-rc\.1\), build 101, minimum iOS 16\.1/);
    assert.match(text, /extension me\.nafiulis\.golpo\.open\.LiveActivity/);
    assert.match(text, /4 Mach-O binaries, all arm64 for iOS devices/);
    assert.match(text, /no _CodeSignature, no provisioning profile/);
    assert.match(text, /CANNOT BE STRIPPED: Frameworks\/App\.framework\/App holds file:\/\/\/Users\/builder\//);
  });
  it('a stable version is its own short version', () => {
    assert.equal(iosShortVersion('1.4.0'), '1.4.0');
    assert.equal(iosShortVersion('1.5.0-rc.2'), '1.5.0.2');
    const ok = check({ shortVersion: '1.4.0', build: '10499' }, { name: '1.4.0', code: '10499' });
    assert.deepEqual(ok.problems, []);
  });
  it('reads an XML property list as well as a binary one', () => {
    assert.deepEqual(check({ xmlPlist: true }).problems, []);
  });
});

describe('the zip is reproducible', () => {
  const dir = scratch();
  const app = writeApp(dir);
  const first = packApp(app, 'Runner.app');
  it('gives the same bytes twice, whatever the file times and the order of reading', () => {
    utimesSync(join(app, 'Assets.car'), new Date('2001-02-03T04:05:06Z'), new Date('2001-02-03T04:05:06Z'));
    assert.equal(createHash('sha256').update(packApp(app, 'Runner.app')).digest('hex'), createHash('sha256').update(first).digest('hex'));
  });
  const zip = readZip(first);
  const byName = new Map(zip.entries.map((e) => [e.name, e]));
  it('starts with Payload/ and sorts every name by its bytes', () => {
    assert.equal(zip.entries[0].name, 'Payload/');
    const names = zip.entries.map((e) => e.name);
    assert.deepEqual(names, [...names].sort((a, b) => Buffer.compare(Buffer.from(a), Buffer.from(b))));
    assert.ok(byName.has('Payload/Runner.app/Frameworks/App.framework/App'));
  });
  it('gives every entry the time 1980-01-01 00:00:00', () => {
    assert.ok(zip.entries.every((e) => e.dosDate === 0x21 && e.dosTime === 0));
  });
  it('keeps executable bits as 0755 and every other file as 0644, whatever the build gave', () => {
    const mode = (n) => byName.get(`Payload/Runner.app/${n}`).mode & 0o7777;
    assert.equal(mode('Runner'), 0o755);
    assert.equal(mode('Frameworks/Flutter.framework/Flutter'), 0o755, 'was 0700');
    assert.equal(mode('Frameworks/Flutter.framework/icudtl.dat'), 0o644, 'was 0600');
    assert.equal(mode('Assets.car'), 0o644);
  });
  it('keeps a symbolic link as a link and not as a copy of its target', () => {
    const link = byName.get('Payload/Runner.app/icon-link.png');
    assert.equal((link.mode & 0o170000), 0o120000);
    assert.equal(zip.read(link).toString(), 'AppIcon60x60@2x.png');
  });
  it('reads back every file as it was', () => {
    assert.deepEqual(zip.read(byName.get('Payload/Runner.app/Assets.car')), readFileSync(join(app, 'Assets.car')));
  });
});

describe('the formats', () => {
  it('a binary plist and an XML plist hold the same values', () => {
    const value = { a: 'text', n: 7, t: true, f: false, list: ['x', 'y'], nested: { k: 'v' } };
    assert.deepEqual(parsePlist(binaryPlist(value)), value);
    assert.deepEqual(parsePlist(xmlPlist(value)), value);
  });
  it('a fat file is read slice by slice', () => {
    const slices = readMachO(fat(machO({ sig: 'linker' })));
    assert.equal(slices.length, 1);
    assert.deepEqual([slices[0].arch, slices[0].platform, slices[0].minos, slices[0].signature.linkerSigned], ['arm64', 2, '16.1', true]);
  });
});

describe('identity faults', () => {
  it('a bundle id that does not end in .open', () => fails({ appId: 'me.nafiulis.golpo' }, /does not end in \.open/));
  it('another bundle id that does end in .open', () => fails({ appId: 'org.example.open' }, /CFBundleIdentifier is "org\.example\.open", wanted "me\.nafiulis\.golpo\.open"/));
  it('the wrong version', () => fails({ shortVersion: '0.0.2' }, /CFBundleShortVersionString is "0\.0\.2", wanted "0\.0\.1\.1"/));
  it('the wrong build number', () => fails({ build: '7' }, /CFBundleVersion is "7", wanted "101"/));
  it('the wrong minimum iOS version', () => fails({ minIos: '17.0' }, /MinimumOSVersion is "17\.0", wanted "16\.1"/));
  it('the wrong display name', () => fails({ displayName: 'Golpo' }, /CFBundleDisplayName is "Golpo", wanted "Golpo Open"/));
  it('a build for the simulator platform name', () => fails({ platformName: 'iphonesimulator' }, /DTPlatformName is "iphonesimulator"/));
  it('an extension with the wrong id', () => fails({ extId: 'me.nafiulis.golpo.LiveActivity' }, /extension CFBundleIdentifier is "me\.nafiulis\.golpo\.LiveActivity", wanted "me\.nafiulis\.golpo\.open\.LiveActivity"/));
  it('an extension of another version', () => fails({ extBuild: '100' }, /extension CFBundleVersion is "100", wanted "101"/));
  it('an extension with another minimum iOS', () => fails({ extMinIos: '16.0' }, /extension MinimumOSVersion/));
  it('an extension that is not a WidgetKit extension', () => fails({ extPoint: 'com.apple.share-services' }, /extension point is "com\.apple\.share-services"/));
  it('no extension at all', () => fails({ remove: ['PlugIns'] }, /the app extensions are \[\], wanted exactly \[GolpoDownloadsActivity\.appex\]/));
  it('one more extension', () => fails({ extra: { 'PlugIns/Other.appex/Info.plist': binaryPlist({ CFBundleIdentifier: 'x' }) } }, /the app extensions are \[GolpoDownloadsActivity\.appex, Other\.appex\]/));
  it('no app property list', () => fails({ remove: ['Info.plist'] }, /Payload\/Runner\.app\/Info\.plist is missing/));
});

describe('binary faults', () => {
  it('a simulator binary', () => fails({ platform: 7 }, /Runner: built for iOS simulator, not for an iPhone/));
  it('a macOS binary', () => fails({ platform: 1 }, /Runner: built for macOS/));
  it('an x86_64 slice', () => fails({ arch: 'x86_64' }, /Runner: a x86_64 slice/));
  it('a binary that needs a newer iOS than the minimum', () => fails({ binaryMinos: '17.2' }, /Runner: needs iOS 17\.2, above the minimum 16\.1/));
  it('a binary that is missing', () => fails({ remove: ['Runner'] }, /app executable Runner is missing/));
  it('the compiled Dart code missing', () => fails({ remove: ['Frameworks/App.framework/App'] }, /Frameworks\/App\.framework\/App \(the compiled Dart code\) is missing/));
});

describe('signing artefacts', () => {
  it('a _CodeSignature folder', () => fails({ signedFrameworks: true }, /Frameworks\/Flutter\.framework\/_CodeSignature\/CodeResources: a signing artefact/));
  it('an embedded.mobileprovision', () => fails({ extra: { 'embedded.mobileprovision': 'profile' } }, /embedded\.mobileprovision: a signing artefact/));
  it('a provisioning profile in the extension', () => fails({ extra: { 'PlugIns/GolpoDownloadsActivity.appex/embedded.mobileprovision': 'profile' } }, /GolpoDownloadsActivity\.appex\/embedded\.mobileprovision: a signing artefact/));
  it('a certificate file', () => fails({ extra: { 'dev.p12': 'key' } }, /dev\.p12: a signing artefact/));
  it('a development certificate name in a file', () => fails({ extra: { 'notes.txt': 'signed by Apple Development: Someone (ABCDE12345)' } }, /notes\.txt: contains "Apple Development"/));
  it('a distribution certificate name inside a binary', () => fails({ runnerTrailing: 'iPhone Distribution: Someone' }, /Runner: contains "iPhone Distribution"/));
  it('a Mach-O with an ad hoc signature that is not the linker\'s', () => fails({ flutterSig: 'adhoc' }, /Flutter\.framework\/Flutter: has a signature that is not the linker's ad hoc one \(code directory flags 0x2;/));
  it('a Mach-O signed with a team id', () => fails({ flutterSig: 'team' }, /Flutter\.framework\/Flutter: carries the team id ABCDE12345/));
  it('a Mach-O with a CMS signature', () => fails({ flutterSig: 'cms' }, /Flutter\.framework\/Flutter: carries a CMS signature/));
  it('a Mach-O with entitlements in its signature', () => fails({ flutterSig: 'entitlements' }, /Flutter\.framework\/Flutter: has entitlements embedded/));
  it('the linker\'s ad hoc signature and no signature at all are both accepted', () => {
    assert.deepEqual(check({ sig: 'none', flutterSig: 'none' }).problems, []);
    assert.deepEqual(check({ sig: 'linker' }).problems, []);
  });
});

describe('a debug build', () => {
  it('a JIT kernel', () => fails({ extra: { 'Frameworks/App.framework/flutter_assets/kernel_blob.bin': 'k' } }, /kernel_blob\.bin: a file of a debug build/));
  it('a VM snapshot', () => fails({ extra: { 'Frameworks/App.framework/flutter_assets/vm_snapshot_data': 'k' } }, /vm_snapshot_data: a file of a debug build/));
  it('Xcode\'s debug dylib', () => fails({ extra: { 'Runner.debug.dylib': machO() } }, /Runner\.debug\.dylib: a file of a debug build/));
  it('the Dart VM service advertised', () => fails({ bonjour: true }, /NSBonjourServices/));
});

describe('paths of this Mac', () => {
  it('the debug map left in the app binary: each path is reported with its file and what it is', () => {
    const r = fails({ runnerTrailing: '\0/Users/builder/Library/Developer/Xcode/DerivedData/Runner-abc/Build/x.o\0/Users/builder/.pub-cache/hosted/pub.dev/a-1/Sources/a/\0' }, /Runner: holds \/Users\/builder\/Library\/Developer\/Xcode\/DerivedData\/Runner-abc\/Build\/x\.o, Xcode's build folder of this Mac/);
    assert.ok(r.problems.some((p) => /Runner: holds \/Users\/builder\/\.pub-cache\/.*package or SDK source folder/.test(p)));
    assert.equal(r.problems.filter((p) => p.includes('/Users/')).length, 2, 'every hit is reported');
  });
  it('the same in the extension', () => fails({ extTrailing: '/Users/builder/Code/x/' }, /PlugIns\/GolpoDownloadsActivity\.appex\/GolpoDownloadsActivity: holds \/Users\/builder\/Code\/x\//));
  it('in a plain resource', () => fails({ extra: { 'config.json': '{"dir":"/Users/builder/work"}' } }, /config\.json: holds .*\/Users\/builder\/work/));
  it('another path in the Dart snapshot than the registrant\'s address', () => fails({ appTrailing: `\0${REGISTRANT}\0file:///Users/builder/Code/golpo/app/lib/main.dart\0` }, /App\.framework\/App: holds file:\/\/\/Users\/builder\/Code\/golpo\/app\/lib\/main\.dart/));
  it('the registrant\'s address anywhere but in the Dart snapshot', () => fails({ runnerTrailing: `\0${REGISTRANT}\0` }, /Runner: holds file:\/\/\/Users\/builder/));
  it('no hit at all is said plainly', () => {
    const r = check({ appTrailing: '' });
    assert.deepEqual(r.problems, []);
    assert.ok(r.notes.includes('no "/Users/" in any file'));
  });
  it('a symbolic link with an absolute target', () => {
    const dir = scratch();
    const app = writeApp(dir);
    symlinkSync('/Users/builder/secret', join(app, 'bad-link'));
    const ipa = join(dir, 'x.ipa');
    writeFileSync(ipa, packApp(app, 'Runner.app'));
    const r = checkIpa({ ipa, version: VERSION, root: REAL_ROOT });
    assert.ok(r.problems.some((p) => /bad-link: a symbolic link to "\/Users\/builder\/secret", which leaves the app/.test(p)));
  });
});

describe('the zip itself', () => {
  const pack = (entries, options = {}) => {
    const dir = scratch();
    const ipa = join(dir, 'x.ipa');
    writeFileSync(ipa, options.raw ?? zipEntries(entries));
    return checkIpa({ ipa, version: VERSION, root: REAL_ROOT });
  };
  const good = () => {
    const dir = scratch();
    return readZip(packApp(writeApp(dir), 'Runner.app'));
  };
  it('not a zip at all', () => {
    const r = pack([], { raw: Buffer.from('not a zip file at all, just text') });
    assert.match(r.problems.join('\n'), /is not a readable zip: not a zip file/);
  });
  it('a file that does not exist', () => {
    const r = checkIpa({ ipa: join(scratch(), 'none.ipa'), version: VERSION, root: REAL_ROOT });
    assert.match(r.problems.join('\n'), /does not exist/);
  });
  it('a file outside Payload', () => {
    const z = good();
    const entries = z.entries.map((e) => ({ path: e.name, mode: e.mode, data: e.name.endsWith('/') ? Buffer.alloc(0) : z.read(e) }));
    const r = pack([...entries, { path: 'README.txt', mode: 0o100644, data: Buffer.from('x') }]);
    assert.match(r.problems.join('\n'), /README\.txt: outside Payload\//);
  });
  it('a second app and a macOS leftover', () => {
    const z = good();
    const entries = z.entries.map((e) => ({ path: e.name, mode: e.mode, data: e.name.endsWith('/') ? Buffer.alloc(0) : z.read(e) }));
    const r = pack([...entries, { path: 'Payload/Other.app/Info.plist', mode: 0o100644, data: Buffer.from('x') }, { path: 'Payload/Runner.app/.DS_Store', mode: 0o100644, data: Buffer.from('x') }]);
    assert.match(r.problems.join('\n'), /Payload\/ holds Other\.app besides Runner\.app/);
    assert.match(r.problems.join('\n'), /\.DS_Store: a macOS leftover/);
  });
  it('an unsafe path', () => {
    const r = pack([{ path: 'Payload/Runner.app/../../evil', mode: 0o100644, data: Buffer.from('x') }]);
    assert.match(r.problems.join('\n'), /an unsafe path/);
  });
  it('a time that is not the fixed one', () => {
    const dir = scratch();
    const bytes = Buffer.from(packApp(writeApp(dir), 'Runner.app'));
    // the first central directory record: set its date field to 2020-05-17
    const cd = bytes.indexOf(Buffer.from([0x50, 0x4b, 0x01, 0x02]));
    bytes.writeUInt16LE(((2020 - 1980) << 9) | (5 << 5) | 17, cd + 14);
    const r = pack([], { raw: bytes });
    assert.match(r.problems.join('\n'), /do not carry the fixed time 1980-01-01 00:00:00: the IPA would not be reproducible/);
  });
  it('a damaged file', () => {
    const dir = scratch();
    const bytes = Buffer.from(packApp(writeApp(dir), 'Runner.app'));
    const at = bytes.indexOf(Buffer.from('an icon'));
    bytes[at] ^= 0xff;
    const r = pack([], { raw: bytes });
    assert.match(r.problems.join('\n'), /AppIcon60x60@2x\.png: the content does not match its size and CRC-32/);
  });
  it('a mode other than 0755 or 0644', () => {
    const z = good();
    const entries = z.entries.map((e) => ({ path: e.name, mode: e.name === 'Payload/Runner.app/Assets.car' ? 0o100777 : e.mode, data: e.name.endsWith('/') ? Buffer.alloc(0) : z.read(e) }));
    assert.match(pack(entries).problems.join('\n'), /have a mode other than 0755 or 0644/);
  });
});
