// Stand-in app bundles for the tests of `make release-ios-open` (task 3.2): no Xcode, no real build. A Mach-O here is a
// real header with the load commands and signature blob the checks read, a plist is real (binary or XML), and the bundle
// is a real folder that tools/release/ipa-zip.mjs packs.
import { chmodSync, cpSync, mkdirSync, readdirSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { delimiter, dirname, join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { tempDir, NO_PLUGINS, writePluginState } from './android-open-fixture.mjs';

const here = dirname(fileURLToPath(import.meta.url));
export const REAL_ROOT = join(here, '../../..');
export const APP_ID = 'me.nafiulis.golpo.open';
export const REGISTRANT = 'file:///Users/builder/Code/golpo/app/.dart_tool/flutter_build/dart_plugin_registrant.dart';

const put = (path, data) => {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, data);
};
const program = (path, text) => {
  put(path, text);
  chmodSync(path, 0o755);
};

// ------------------------------------------------------------------------------------------------ property lists

const xmlValue = (v, pad) => {
  if (Array.isArray(v)) return `${pad}<array>\n${v.map((x) => xmlValue(x, `${pad}  `)).join('')}${pad}</array>\n`;
  if (v && typeof v === 'object') {
    return `${pad}<dict>\n${Object.entries(v).map(([k, x]) => `${pad}  <key>${k}</key>\n${xmlValue(x, `${pad}  `)}`).join('')}${pad}</dict>\n`;
  }
  if (typeof v === 'boolean') return `${pad}<${v}/>\n`;
  if (typeof v === 'number') return `${pad}<integer>${v}</integer>\n`;
  return `${pad}<string>${String(v).replace(/&/g, '&amp;').replace(/</g, '&lt;')}</string>\n`;
};
export const xmlPlist = (obj) => Buffer.from(`<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">\n${xmlValue(obj, '')}</plist>\n`);

/** A binary property list (bplist00) with one-byte references and two-byte offsets: strings, small integers, booleans, arrays and dicts. */
export function binaryPlist(root) {
  const objects = [];
  const add = (v) => {
    const index = objects.length;
    objects.push(null);
    let bytes;
    const lenHead = (type, n) => (n < 15 ? [(type << 4) | n] : [(type << 4) | 0xf, 0x10, n]);
    if (typeof v === 'boolean') bytes = Buffer.from([v ? 0x09 : 0x08]);
    else if (typeof v === 'number') bytes = Buffer.from([0x10, v]);
    else if (typeof v === 'string') bytes = Buffer.concat([Buffer.from(lenHead(0x5, v.length)), Buffer.from(v, 'latin1')]);
    else if (Array.isArray(v)) bytes = Buffer.concat([Buffer.from(lenHead(0xa, v.length)), Buffer.from(v.map(add))]);
    else {
      const keys = Object.keys(v).map(add);
      const values = Object.values(v).map(add);
      bytes = Buffer.concat([Buffer.from(lenHead(0xd, keys.length)), Buffer.from(keys), Buffer.from(values)]);
    }
    objects[index] = bytes;
    return index;
  };
  const top = add(root);
  const header = Buffer.from('bplist00');
  const offsets = [];
  let at = header.length;
  for (const o of objects) {
    offsets.push(at);
    at += o.length;
  }
  const table = Buffer.concat(offsets.map((o) => Buffer.from([o >> 8, o & 0xff])));
  const trailer = Buffer.alloc(32);
  trailer[6] = 2;
  trailer[7] = 1;
  trailer.writeBigUInt64BE(BigInt(objects.length), 8);
  trailer.writeBigUInt64BE(BigInt(top), 16);
  trailer.writeBigUInt64BE(BigInt(at), 24);
  return Buffer.concat([header, ...objects, table, trailer]);
}

// ---------------------------------------------------------------------------------------------------- Mach-O

const CPU = { arm64: 0x0100000c, x86_64: 0x01000007 };
const versionWord = (text) => {
  const [a, b = 0, c = 0] = text.split('.').map(Number);
  return (a << 16) | (b << 8) | c;
};

/** The signature blob: `kind` is none | linker | adhoc | team | cms | entitlements. */
function signatureBlob(kind) {
  const flags = { linker: 0x20002, adhoc: 0x2, team: 0x0, cms: 0x2, entitlements: 0x2 }[kind];
  const team = kind === 'team' ? Buffer.from('ABCDE12345\0') : Buffer.alloc(0);
  const dir = Buffer.alloc(52 + team.length);
  dir.writeUInt32BE(0xfade0c02, 0);
  dir.writeUInt32BE(dir.length, 4);
  dir.writeUInt32BE(0x20400, 8);
  dir.writeUInt32BE(flags, 12);
  dir.writeUInt32BE(kind === 'team' ? 52 : 0, 48);
  team.copy(dir, 52);
  const extra = [];
  if (kind === 'cms') extra.push([0x10000, Buffer.concat([Buffer.from([0xfa, 0xde, 0x0b, 0x01, 0, 0, 0, 20]), Buffer.alloc(12, 7)])]);
  if (kind === 'entitlements') extra.push([5, Buffer.concat([Buffer.from([0xfa, 0xde, 0x71, 0x71, 0, 0, 0, 12]), Buffer.alloc(4, 1)])]);
  const blobs = [[0, dir], ...extra];
  const head = 12 + blobs.length * 8;
  const out = Buffer.alloc(head);
  out.writeUInt32BE(0xfade0cc0, 0);
  out.writeUInt32BE(blobs.length, 8);
  let offset = head;
  blobs.forEach(([type, blob], i) => {
    out.writeUInt32BE(type, 12 + i * 8);
    out.writeUInt32BE(offset, 16 + i * 8);
    offset += blob.length;
  });
  out.writeUInt32BE(offset, 4);
  return Buffer.concat([out, ...blobs.map(([, b]) => b)]);
}

/** A thin 64-bit Mach-O. Options: arch, platform (2 iOS, 7 simulator), minos, sig, trailing (text after the code). */
export function machO({ arch = 'arm64', platform = 2, minos = '16.1', sig = 'none', trailing = '' } = {}) {
  const sigBlob = sig === 'none' ? Buffer.alloc(0) : signatureBlob(sig);
  const cmds = 24 + (sig === 'none' ? 0 : 16);
  const header = Buffer.alloc(32);
  header.writeUInt32LE(0xfeedfacf, 0);
  header.writeUInt32LE(CPU[arch], 4);
  header.writeUInt32LE(2, 12);
  header.writeUInt32LE(sig === 'none' ? 1 : 2, 16);
  header.writeUInt32LE(cmds, 20);
  const build = Buffer.alloc(24);
  build.writeUInt32LE(0x32, 0);
  build.writeUInt32LE(24, 4);
  build.writeUInt32LE(platform, 8);
  build.writeUInt32LE(versionWord(minos), 12);
  build.writeUInt32LE(versionWord('27.3'), 16);
  const codeStart = 32 + cmds + 64;
  const code = Buffer.alloc(64, 0x90);
  const parts = [header, build];
  if (sig !== 'none') {
    const link = Buffer.alloc(16);
    link.writeUInt32LE(0x1d, 0);
    link.writeUInt32LE(16, 4);
    link.writeUInt32LE(codeStart, 8);
    link.writeUInt32LE(sigBlob.length, 12);
    parts.push(link);
  }
  parts.push(code, sigBlob, Buffer.from(trailing));
  return Buffer.concat(parts);
}

/** A fat file holding the given thin slices (as the compiler writes a one-arch universal binary). */
export function fat(...slices) {
  const head = Buffer.alloc(8 + slices.length * 20);
  head.writeUInt32BE(0xcafebabe, 0);
  head.writeUInt32BE(slices.length, 4);
  let offset = Math.ceil(head.length / 16) * 16;
  const body = [Buffer.alloc(offset - head.length)];
  slices.forEach((slice, i) => {
    head.writeUInt32BE(0x0100000c, 8 + i * 20);
    head.writeUInt32BE(offset, 16 + i * 20);
    head.writeUInt32BE(slice.length, 20 + i * 20);
    const pad = (16 - ((offset + slice.length) % 16)) % 16;
    body.push(slice, Buffer.alloc(pad));
    offset += slice.length + pad;
  });
  return Buffer.concat([head, ...body]);
}

// ----------------------------------------------------------------------------------------------- the app bundle

const infoPlist = (o) => ({
  CFBundleDisplayName: o.displayName ?? 'Golpo Open',
  CFBundleExecutable: 'Runner',
  CFBundleIdentifier: o.appId ?? APP_ID,
  CFBundleName: 'Golpo Open',
  CFBundleShortVersionString: o.shortVersion ?? '0.0.1.1',
  CFBundleVersion: o.build ?? '101',
  DTPlatformName: o.platformName ?? 'iphoneos',
  MinimumOSVersion: o.minIos ?? '16.1',
  UIBackgroundModes: ['audio'],
  ...(o.bonjour ? { NSBonjourServices: ['_dartVmService._tcp'] } : {}),
});

const extensionPlist = (o) => ({
  CFBundleDisplayName: o.extDisplayName ?? 'Golpo Open',
  CFBundleExecutable: 'GolpoDownloadsActivity',
  CFBundleIdentifier: o.extId ?? `${APP_ID}.LiveActivity`,
  CFBundleShortVersionString: o.extShortVersion ?? o.shortVersion ?? '0.0.1.1',
  CFBundleVersion: o.extBuild ?? o.build ?? '101',
  DTPlatformName: 'iphoneos',
  MinimumOSVersion: o.extMinIos ?? '16.1',
  NSExtension: { NSExtensionPointIdentifier: o.extPoint ?? 'com.apple.widgetkit-extension' },
});

/**
 * Writes a good Runner.app into `dir` (a folder that exists) and returns its path. Options change one thing each; the ones
 * not named here are `files` ({ 'relative/path': Buffer|string }, added or replacing) and `remove` (paths to delete).
 */
export function writeApp(dir, o = {}) {
  const app = join(dir, 'Runner.app');
  rmSync(app, { recursive: true, force: true });
  const exe = (extra = {}) => machO({ sig: o.sig ?? 'linker', ...extra });
  put(join(app, 'Info.plist'), o.xmlPlist ? xmlPlist(infoPlist(o)) : binaryPlist(infoPlist(o)));
  put(join(app, 'Runner'), exe({ platform: o.platform, arch: o.arch, minos: o.binaryMinos, trailing: o.runnerTrailing ?? '' }));
  chmodSync(join(app, 'Runner'), 0o755);
  put(join(app, 'Frameworks/App.framework/App'), fat(exe({ trailing: o.appTrailing ?? `\0${REGISTRANT}\0` })));
  put(join(app, 'Frameworks/App.framework/Info.plist'), binaryPlist({ CFBundleIdentifier: 'io.flutter.flutter.app' }));
  put(join(app, 'Frameworks/App.framework/flutter_assets/AssetManifest.bin'), 'manifest');
  put(join(app, 'Frameworks/App.framework/flutter_assets/assets/plugins/index.json'), NO_PLUGINS);
  put(join(app, 'Frameworks/Flutter.framework/Flutter'), machO({ sig: o.flutterSig ?? 'linker' }));
  chmodSync(join(app, 'Frameworks/Flutter.framework/Flutter'), 0o700);
  put(join(app, 'Frameworks/Flutter.framework/icudtl.dat'), Buffer.alloc(4096, 3));
  chmodSync(join(app, 'Frameworks/Flutter.framework/icudtl.dat'), 0o600);
  put(join(app, 'PlugIns/GolpoDownloadsActivity.appex/Info.plist'), binaryPlist(extensionPlist(o)));
  put(join(app, 'PlugIns/GolpoDownloadsActivity.appex/GolpoDownloadsActivity'), exe({ trailing: o.extTrailing ?? '' }));
  chmodSync(join(app, 'PlugIns/GolpoDownloadsActivity.appex/GolpoDownloadsActivity'), 0o755);
  put(join(app, 'Assets.car'), Buffer.alloc(2048, 1));
  put(join(app, 'AppIcon60x60@2x.png'), 'an icon');
  symlinkSync('AppIcon60x60@2x.png', join(app, 'icon-link.png'));
  if (o.signedFrameworks) put(join(app, 'Frameworks/Flutter.framework/_CodeSignature/CodeResources'), 'resources');
  if (o.extra) for (const [path, data] of Object.entries(o.extra)) put(join(app, path), data);
  for (const path of o.remove ?? []) rmSync(join(app, path), { recursive: true, force: true });
  return app;
}

// -------------------------------------------------------------------------------------- the command's fixture

const LIST = (dir) => readdirSync(dir);

/** A repository the command can run in, with fake `flutter`, `xcodebuild`, `xcrun`, `strip`, `codesign` and `uname`. */
export function createIpaCommandFixture() {
  const base = tempDir('golpo-ipa-cmd-');
  const root = join(base, 'repo');
  const bin = join(base, 'bin');
  mkdirSync(join(root, 'app/ios/Runner.xcodeproj/xcshareddata/xcschemes'), { recursive: true });
  writeFileSync(join(root, 'app/ios/Runner.xcodeproj/xcshareddata/xcschemes/open.xcscheme'), '<Scheme/>');
  for (const f of LIST(join(REAL_ROOT, 'tools/release')).filter((n) => /\.(mjs|sh)$/.test(n))) {
    mkdirSync(join(root, 'tools/release'), { recursive: true });
    cpSync(join(REAL_ROOT, 'tools/release', f), join(root, 'tools/release', f));
  }
  cpSync(join(REAL_ROOT, 'tools/release/schema'), join(root, 'tools/release/schema'), { recursive: true });
  for (const f of ['tools/lib/toolchain.sh', 'tools/lib/flavour.sh', 'tools/build-check/verify.mjs', 'tools/brand/default-icons.mjs', 'tools/guardrails/no-dev-trust.mjs', 'tools/audit/zip.mjs', 'tools/android/check-play-services.sh', 'tools/android/play-services-dependencies.txt']) {
    mkdirSync(dirname(join(root, f)), { recursive: true });
    cpSync(join(REAL_ROOT, f), join(root, f));
  }
  put(join(root, 'tools/versions.env'), 'APP_ID=me.nafiulis.golpo\nAPP_ID_OPEN=me.nafiulis.golpo.open\nRELEASES_REPO=example/releases\nIOS_MIN_VERSION=16.1\n');
  writePluginState(root);
  const calls = join(base, 'calls.log');
  writeFileSync(calls, '');
  // fake flutter: logs its arguments and writes the stand-in app, changed by FAKE_APP (JSON options of writeApp)
  put(join(base, 'fake-flutter.mjs'), `import { appendFileSync, mkdirSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { writeApp } from ${JSON.stringify(join(here, 'make-ipa-fixture.mjs'))};
const args = process.argv.slice(2);
appendFileSync(${JSON.stringify(calls)}, args.join(' ') + '\\n');
const value = (flag) => args[args.indexOf(flag) + 1];
if (process.env.FAKE_FAIL) { console.error('Xcode build failed: no signing team'); process.exit(1); }
if (process.env.FAKE_NO_APP) process.exit(0);
const out = join(process.cwd(), 'build/ios/iphoneos');
mkdirSync(out, { recursive: true });
const shortVersion = value('--build-name').replace('-rc.', '.');
writeApp(out, { shortVersion, build: value('--build-number'), ...JSON.parse(process.env.FAKE_APP ?? '{}') });
`);
  program(join(bin, 'flutter'), `#!/usr/bin/env bash\nexec ${JSON.stringify(process.execPath)} ${JSON.stringify(join(base, 'fake-flutter.mjs'))} "$@"\n`);
  // fake Apple tools: they only log; the fixture's bundle is already what strip and codesign would leave, unless a test says otherwise
  program(join(bin, 'xcodebuild'), `#!/usr/bin/env bash\n[[ -n "$FAKE_NO_XCODE" ]] && exit 1\n[[ "$1" == "-license" && -n "$FAKE_NO_LICENCE" ]] && exit 1\nexit 0\n`);
  program(join(bin, 'xcrun'), `#!/usr/bin/env bash\n[[ -n "$FAKE_NO_SDK" ]] && exit 1\necho /fake/iPhoneOS.sdk\n`);
  program(join(bin, 'uname'), `#!/usr/bin/env bash\n[[ -n "$FAKE_UNAME" && "$1" == "-s" ]] && echo "$FAKE_UNAME" && exit 0\nexec /usr/bin/uname "$@"\n`);
  program(join(bin, 'strip'), `#!/usr/bin/env bash\necho "strip $*" >> ${JSON.stringify(calls)}\n[[ -n "$FAKE_STRIP_FAILS" ]] && exit 1\n# a real strip drops the debug map: the fixture's marks it with the text after "DEBUGMAP"\nexec ${JSON.stringify(process.execPath)} ${JSON.stringify(join(base, 'fake-strip.mjs'))} "$@"\n`);
  put(join(base, 'fake-strip.mjs'), `import { readFileSync, writeFileSync } from 'node:fs';
const file = process.argv[3];
const data = readFileSync(file);
const at = data.indexOf('DEBUGMAP');
if (at >= 0 && !process.env.FAKE_STRIP_NOOP) writeFileSync(file, data.subarray(0, at));
`);
  program(join(bin, 'codesign'), `#!/usr/bin/env bash\necho "codesign $*" >> ${JSON.stringify(calls)}\nexec ${JSON.stringify(process.execPath)} ${JSON.stringify(join(base, 'fake-codesign.mjs'))} "$@"\n`);
  put(join(base, 'fake-codesign.mjs'), `import { writeFileSync } from 'node:fs';
import { machO } from ${JSON.stringify(join(here, 'make-ipa-fixture.mjs'))};
if (process.env.FAKE_CODESIGN_NOOP) process.exit(0);
writeFileSync(process.argv[3], machO({ sig: 'none' }));
`);
  return { base, root, bin, calls, out: join(root, 'build/release/ios-open'), cleanup: () => rmSync(base, { recursive: true, force: true }) };
}

/** Runs the command's script in a command fixture: { code, out } (stdout and stderr together). */
export function runIpaCommand(f, args, env = {}) {
  const r = spawnSync('bash', [join(f.root, 'tools/release/make-ipa.sh'), ...args], {
    cwd: f.root,
    encoding: 'utf8',
    env: { ...process.env, PATH: `${f.bin}${delimiter}${process.env.PATH}`, GOLPO_IN_CONTAINER: '', ...env },
  });
  return { code: r.status, out: r.stdout + r.stderr };
}
