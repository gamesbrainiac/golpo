// Proves the release-build guardrail tools/guardrails/no-dev-trust.mjs (task 4.15) can fail: each
// marker is planted in a fixture artefact (a store APK, an open APK, an IPA, a .app directory) and
// the guardrail must fail naming the file and the marker; clean fixtures of both flavours pass.
// Also keeps the guardrail's markers in step with the sources that define them.
// Run: node --test tools/guardrails/test/no-dev-trust.test.mjs
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { after, describe, it } from 'node:test';
import { zip as memoryZip } from '../../release/test/guard-fixture.mjs';
import {
  DEV_CA_SUBJECT,
  DEV_HOSTS_MARKER,
  DEV_MOCK_STORE_HOST,
  MARKERS,
  main,
  repoRoot,
} from '../no-dev-trust.mjs';

const TIMEOUT = { timeout: 30000 };
const tmp = mkdtempSync(join(tmpdir(), 'no-dev-trust-test-'));
after(() => rmSync(tmp, { recursive: true, force: true }));
let seq = 0;

// A fake development CA: any DER bytes in a certificate block (the guardrail does not parse X.509).
const caDer = Buffer.from(Array.from({ length: 300 }, (_, i) => (i * 37 + 11) % 256));
const caB64 = caDer.toString('base64');
const caPem = `-----BEGIN CERTIFICATE-----\n${caB64.match(/.{1,64}/g).join('\n')}\n-----END CERTIFICATE-----\n`;
const caColonFingerprint = createHash('sha256').update(caDer).digest('hex').toUpperCase().match(/../g).join(':');
const caFile = join(tmp, 'ca.pem');
writeFileSync(caFile, caPem);

/** Writes files (path -> Buffer|string) under a new directory and returns it. */
function tree(files) {
  const dir = join(tmp, `t${seq++}`);
  for (const [p, content] of Object.entries(files)) {
    mkdirSync(dirname(join(dir, p)), { recursive: true });
    writeFileSync(join(dir, p), content);
  }
  return dir;
}

/** Zips files into an archive with the given name (an APK, IPA or plugin package is a zip). */
function zip(name, files) {
  const dir = tree(files);
  const out = join(tmp, `z${seq++}-${name}`);
  const r = spawnSync('zip', ['-q', '-r', '-X', out, '.'], { cwd: dir, encoding: 'utf8' });
  assert.equal(r.status, 0, r.stderr);
  return out;
}

const filler = (label) => Buffer.from(`\u0000\u0001${label} compiled bytes \u00ff\u0000`, 'latin1');

// Clean release-like contents of an Android APK of each flavour and of an iOS app bundle.
const androidClean = (flavour) => ({
  'AndroidManifest.xml': Buffer.from(`manifest package me.nafiulis.golpo${flavour === 'open' ? '.open' : ''}`, 'utf16le'),
  'resources.arsc': filler('arsc'),
  'res/xml/backup_rules.xml': filler('xml'),
  'classes.dex': filler('dex isCleartextTrafficPermitted'),
  'lib/arm64-v8a/libapp.so': filler(`dart aot ${flavour} librivox.org archive.org`),
  'lib/arm64-v8a/libflutter.so': filler('engine'),
  'assets/flutter_assets/assets/plugins/index.json': '{"plugins":[]}',
});
const iosClean = {
  'Runner.app/Info.plist': '<plist><dict><key>CFBundleIdentifier</key><string>me.nafiulis.golpo</string></dict></plist>',
  'Runner.app/Runner': filler('swift'),
  'Runner.app/Frameworks/App.framework/App': filler('dart aot'),
  'Runner.app/Frameworks/Flutter.framework/Flutter': filler('engine NSAllowsArbitraryLoads'),
};

function run(args) {
  let out = '';
  let err = '';
  const code = main(args, { out: { write: (s) => (out += s) }, err: { write: (s) => (err += s) } });
  return { code, out, err };
}

describe('clean release artefacts pass', () => {
  it('store and open APKs, an IPA and a .app directory', TIMEOUT, () => {
    const store = zip('app-store-release.apk', androidClean('store'));
    const open = zip('app-open-release.apk', androidClean('open'));
    const ipa = zip('Runner.ipa', Object.fromEntries(Object.entries(iosClean).map(([k, v]) => [`Payload/${k}`, v])));
    const app = join(tree(iosClean), 'Runner.app');
    const r = run(['--ca', caFile, store, open, ipa, app]);
    assert.equal(r.code, 0, r.err);
    assert.equal(r.out.match(/no-dev-trust: ok /g).length, 4, r.out);
  });
});

// Each planted marker: [label, files to add to a clean artefact, the file the finding names, marker id].
const utf16 = (s) => Buffer.from(s, 'utf16le');
const plants = [
  ['Dart code path in the AOT snapshot', 'android', { 'lib/arm64-v8a/libapp.so': filler(`${DEV_HOSTS_MARKER}: x resolved`) }, 'lib/arm64-v8a/libapp.so', 'dev-hosts-code'],
  ['Kotlin debug source set in dex', 'android', { 'classes2.dex': filler(DEV_HOSTS_MARKER) }, 'classes2.dex', 'dev-hosts-code'],
  ['channel key in dex', 'android', { 'classes.dex': filler('devHostNames') }, 'classes.dex', 'dev-host-names-key'],
  ['channel key in the AOT snapshot', 'android', { 'lib/arm64-v8a/libapp.so': filler('devHostAddress') }, 'lib/arm64-v8a/libapp.so', 'dev-host-address-key'],
  ['development host name', 'android', { 'lib/arm64-v8a/libapp.so': filler(DEV_MOCK_STORE_HOST) }, 'lib/arm64-v8a/libapp.so', 'dev-host-name'],
  ['development host name in a bundled plugin package', 'android', { 'assets/flutter_assets/assets/plugins/org.golpo.mockstore.golpo': 'NESTED' }, 'assets/flutter_assets/assets/plugins/org.golpo.mockstore.golpo!manifest.json', 'dev-host-name'],
  ['development CA subject in an asset', 'android', { 'assets/flutter_assets/assets/trust/dev/ca.der': filler(DEV_CA_SUBJECT) }, 'assets/flutter_assets/assets/trust/dev/ca.der', 'dev-ca-subject'],
  ['development CA DER bytes', 'android', { 'res/raw/x.bin': Buffer.concat([filler('a'), caDer, filler('b')]) }, 'res/raw/x.bin', 'dev-ca-der'],
  ['development CA as one-line PEM in the AOT snapshot', 'android', { 'lib/arm64-v8a/libapp.so': filler(caPem.replace(/\n/g, ' ')) }, 'lib/arm64-v8a/libapp.so', 'dev-ca-pem'],
  ['development CA fingerprint (colon hex)', 'android', { 'assets/flutter_assets/fp.txt': 'FP' }, 'assets/flutter_assets/fp.txt', 'dev-ca-sha256'],
  ['development CA raw resource name', 'android', { 'resources.arsc': utf16('golpo_dev_ca') }, 'resources.arsc', 'dev-ca-resource'],
  ['development CA raw resource file', 'android', { 'res/raw/golpo_dev_ca.pem': 'x' }, 'res/raw/golpo_dev_ca.pem', 'dev-ca-resource'],
  ['debug-overrides in binary XML (UTF-16)', 'android', { 'res/Yz.xml': utf16('network-security-config debug-overrides trust-anchors') }, 'res/Yz.xml', 'nsc-debug-overrides'],
  ['debug network security config resource name', 'android', { 'resources.arsc': Buffer.from('network_security_config_no_dev_ca') }, 'resources.arsc', 'nsc-debug-resource'],
  ['cleartext domain config', 'android', { 'res/xml/network_security_config.xml': utf16('domain-config cleartextTrafficPermitted') }, 'res/xml/network_security_config.xml', 'nsc-cleartext'],
  ['network security config in the manifest', 'android', { 'AndroidManifest.xml': utf16('application networkSecurityConfig') }, 'AndroidManifest.xml', 'nsc-manifest'],
  ['debug kernel (not a release build)', 'android', { 'assets/flutter_assets/kernel_blob.bin': filler('kernel') }, 'assets/flutter_assets/kernel_blob.bin', 'debug-kernel'],
  ['Project Gutenberg, by its file name', 'android', { 'assets/flutter_assets/assets/plugins/org.golpo.gutenberg.golpo': 'x' }, 'assets/flutter_assets/assets/plugins/org.golpo.gutenberg.golpo', 'never-shipped-plugin'],
  ["the mock store's plugin, in another folder", 'android', { 'assets/Org.Golpo.MockStore.golpo': 'x' }, 'assets/Org.Golpo.MockStore.golpo', 'never-shipped-plugin'],
  ['Project Gutenberg in an iPhone app', 'ios', { 'Runner.app/Frameworks/App.framework/flutter_assets/assets/plugins/org.golpo.gutenberg.golpo': 'x' }, 'Runner.app/Frameworks/App.framework/flutter_assets/assets/plugins/org.golpo.gutenberg.golpo', 'never-shipped-plugin'],
  ['Swift DEBUG code path in the iOS executable', 'ios', { 'Runner.app/Runner': filler(DEV_HOSTS_MARKER) }, 'Runner.app/Runner', 'dev-hosts-code'],
  ['Dart code path in App.framework', 'ios', { 'Runner.app/Frameworks/App.framework/App': filler(DEV_HOSTS_MARKER) }, 'Runner.app/Frameworks/App.framework/App', 'dev-hosts-code'],
  ['App Transport Security relaxation', 'ios', { 'Runner.app/Info.plist': '<key>NSAllowsArbitraryLoads</key><true/>' }, 'Runner.app/Info.plist', 'ats-arbitrary'],
  ['insecure HTTP exception', 'ios', { 'Runner.app/Info.plist': '<key>NSExceptionAllowsInsecureHTTPLoads</key>' }, 'Runner.app/Info.plist', 'ats-insecure-http'],
];

describe('every planted marker fails, naming the file and the marker', () => {
  for (const [label, platform, files, file, id] of plants) {
    for (const flavour of platform === 'android' ? ['store', 'open'] : ['store']) {
      it(`${label} (${platform === 'android' ? `${flavour} APK` : 'IPA'})`, TIMEOUT, () => {
        let planted = { ...files };
        if (id === 'dev-ca-sha256') planted = { [Object.keys(files)[0]]: `fingerprint ${caColonFingerprint}` };
        if (file.includes('.golpo!')) {
          const nested = zip('org.golpo.mockstore.golpo', { 'manifest.json': `{"allow":["${DEV_MOCK_STORE_HOST}"]}` });
          planted = { [Object.keys(files)[0]]: readFileSync(nested) };
        }
        const artefact =
          platform === 'android'
            ? zip(`app-${flavour}-release.apk`, { ...androidClean(flavour), ...planted })
            : zip('Runner.ipa', Object.fromEntries(Object.entries({ ...iosClean, ...planted }).map(([k, v]) => [`Payload/${k}`, v])));
        const r = run(['--ca', caFile, artefact]);
        assert.equal(r.code, 1, `expected a failure; out: ${r.out} err: ${r.err}`);
        const named = platform === 'android' ? file : `Payload/${file}`;
        const line = r.err.split('\n').find((l) => l.includes(`: ${artefact.split('/').pop()}!${named}: `) && l.includes(`[${id}]`));
        assert.ok(line, `no finding naming ${named} and [${id}] in:\n${r.err}`);
      });
    }
  }

  it('a planted marker in a .app directory names the file', TIMEOUT, () => {
    const app = join(tree({ ...iosClean, 'Runner.app/Frameworks/App.framework/App': filler(DEV_MOCK_STORE_HOST) }), 'Runner.app');
    const r = run(['--no-ca', app]);
    assert.equal(r.code, 1);
    assert.match(r.err, /Frameworks\/App\.framework\/App: development host name \[dev-host-name\] "mock-store\.golpo\.test"/);
  });

  it('the bare ids are no finding: the app holds the rule, and a list of its assets', TIMEOUT, () => {
    const ids = filler('org.golpo.gutenberg org.golpo.mockstore assets/plugins/org.golpo.gutenberg.golpo');
    const apk = zip('app-store-release.apk', { ...androidClean('store'), 'lib/arm64-v8a/libapp.so': ids, 'assets/flutter_assets/AssetManifest.bin': ids });
    assert.equal(run(['--no-ca', apk]).code, 0);
  });

  it('markers scoped to resources or plists do not fire elsewhere', TIMEOUT, () => {
    const apk = zip('app-store-release.apk', { ...androidClean('store'), 'lib/arm64-v8a/libflutter.so': filler('debug-overrides networkSecurityConfig') });
    assert.equal(run(['--no-ca', apk]).code, 0);
  });
});

describe('the guardrail refuses what it cannot judge', () => {
  it('a missing artefact', TIMEOUT, () => {
    const r = run(['--no-ca', join(tmp, 'nothing.apk')]);
    assert.equal(r.code, 2);
    assert.match(r.err, /no such artefact/);
  });
  it('an artefact without compiled app code', TIMEOUT, () => {
    const r = run(['--no-ca', zip('empty.apk', { 'README.txt': 'hello' })]);
    assert.equal(r.code, 2);
    assert.match(r.err, /no compiled app code/);
  });
  it('no artefact named', TIMEOUT, () => {
    assert.equal(run([]).code, 2);
  });
});

// A zip kept in memory and written as it is: the `zip` command above builds from a directory, and a
// directory on a case-insensitive file system cannot hold two names that differ only in case.
describe('names that differ only in case (OPN-121)', () => {
  const write = (name, bytes) => {
    const f = join(tmp, `m${seq++}-${name}`);
    writeFileSync(f, bytes);
    return f;
  };
  const planted = Buffer.concat([filler('a'), caDer, filler('b')]);
  const clean = filler('png');
  for (const [label, first, second] of [
    ['the certificate in the entry listed second', clean, planted],
    ['the certificate in the entry listed first', planted, clean],
  ]) {
    it(`an APK with res/2d.png and res/2D.png fails, ${label}`, TIMEOUT, () => {
      const entries = Object.entries(androidClean('store'));
      const apk = write('case.apk', memoryZip(Object.fromEntries([...entries, ['res/2d.png', first], ['res/2D.png', second]])));
      const r = run(['--ca', caFile, apk]);
      assert.equal(r.code, 1, `out: ${r.out} err: ${r.err}`);
      assert.match(r.err, /case\.apk!res\/2[dD]\.png: development CA certificate \(DER\) \[dev-ca-der\]/);
    });
  }
  it('a nested package with such a pair fails too', TIMEOUT, () => {
    const inner = memoryZip({ 'a/x.bin': planted, 'a/X.bin': clean });
    const apk = write('nested.apk', memoryZip({ ...androidClean('store'), 'assets/p.golpo': inner }));
    const r = run(['--ca', caFile, apk]);
    assert.equal(r.code, 1, r.err);
    assert.match(r.err, /nested\.apk!assets\/p\.golpo!a\/x\.bin: .*\[dev-ca-der\]/);
  });
  it('a name listed twice is refused, never passed', TIMEOUT, () => {
    const apk = write('twice.apk', memoryZip(androidClean('store'), { twice: 'classes.dex' }));
    const r = run(['--ca', caFile, apk]);
    assert.equal(r.code, 2, r.out);
    assert.match(r.err, /twice/);
  });
  it('a damaged entry is refused, never passed', TIMEOUT, () => {
    const bytes = Buffer.from(memoryZip({ ...androidClean('store'), 'res/raw/zz.bin': Buffer.from('xxxxxxxx') }));
    const central = bytes.lastIndexOf(Buffer.from('res/raw/zz.bin'));
    bytes.writeUInt32LE((bytes.readUInt32LE(central - 46 + 16) ^ 1) >>> 0, central - 46 + 16); // the checksum in the directory
    const r = run(['--ca', caFile, write('damaged.apk', bytes)]);
    assert.equal(r.code, 2, r.out);
    assert.match(r.err, /damaged/);
  });
  it('a nested package that cannot be read is refused', TIMEOUT, () => {
    const broken = Buffer.concat([Buffer.from([0x50, 0x4b, 0x03, 0x04]), Buffer.alloc(40, 7)]);
    const r = run(['--ca', caFile, write('broken.apk', memoryZip({ ...androidClean('store'), 'assets/p.golpo': broken }))]);
    assert.equal(r.code, 2, r.out);
  });
  it('a marker in an entry name with no files under it is found', TIMEOUT, () => {
    const apk = write('dirname.apk', memoryZip({ ...androidClean('store'), 'res/raw/golpo_dev_ca/': '' }));
    const r = run(['--no-ca', apk]);
    assert.equal(r.code, 1, r.out);
    assert.match(r.err, /\[dev-ca-resource\]/);
  });
});

describe('the markers agree with the sources that define them', () => {
  const read = (p) => readFileSync(join(repoRoot, p), 'utf8');
  it('the code-path marker in Dart, Kotlin and Swift', TIMEOUT, () => {
    assert.match(read('packages/golpo_plugin_host/lib/src/services/dev_hosts.dart'), new RegExp(`devHostsMarker = '${DEV_HOSTS_MARKER}'`));
    assert.match(read('app/android/app/src/debug/kotlin/me/nafiulis/golpo/downloads/DevHostExemptions.kt'), new RegExp(`DEV_HOSTS_MARKER = "${DEV_HOSTS_MARKER}"`));
    assert.match(read('app/ios/Runner/Downloads/DevHostExemption.swift'), new RegExp(`devHostsMarker = "${DEV_HOSTS_MARKER}"`));
  });
  it('the development host name, channel keys and CA names', TIMEOUT, () => {
    assert.match(read('packages/golpo_plugin_host/lib/src/services/dev_hosts.dart'), new RegExp(`devMockStoreHost = '${DEV_MOCK_STORE_HOST.replace(/\./g, '\\.')}'`));
    const channel = read('app/lib/platform/downloads/dev_hosts_channel.dart');
    for (const id of ['dev-host-names-key', 'dev-host-address-key']) {
      assert.ok(channel.includes(`'${MARKERS.find((m) => m.id === id).text}'`), id);
    }
    assert.ok(read('tools/mock-store/pki/gen.sh').includes(`CN = ${DEV_CA_SUBJECT}`));
    assert.ok(read('app/android/app/build.gradle.kts').includes('golpo_dev_ca'));
    assert.ok(read('app/android/app/src/debug/res/xml/network_security_config.xml').includes('<debug-overrides>'));
    assert.ok(read('app/android/app/src/debug/AndroidManifest.xml').includes('network_security_config_no_dev_ca') || read('app/android/app/build.gradle.kts').includes('network_security_config_no_dev_ca'));
  });
});
