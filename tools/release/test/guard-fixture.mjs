// Stand-in app files for the artefact guard's tests (task 1.11): real zips of a few KB, made at run time, whose Dart
// snapshots are an ELF or Mach-O header, the Dart symbol names and the texts a build would hold. No real build.
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { crc32, deflateRawSync } from 'node:zlib';
import { readList } from '../guard/guard.mjs';

export const list = readList();
export const ABIS = ['arm64-v8a', 'armeabi-v7a', 'x86_64'];
const MACHINE = { 'arm64-v8a': 183, 'armeabi-v7a': 40, x86_64: 62 };
export const openTexts = (platform = 'android') => [...list.markers, ...list.addresses].filter((m) => m.in === 'dart' && m.platforms.includes(platform)).map((m) => m.text);
const SHARED = ['Open-source licences', 'Library', 'Storytime'];
/** What every build of either edition holds, less the texts of `without`: the install routes and the warning of an unverified plugin. */
const bothTexts = (without) => [...SHARED, ...list.inBoth.map((m) => m.text)].filter((t) => !without.includes(t));

/** A zip of { name: Buffer or string }. Entries are deflated. `twice` lists a name a second time. */
export function zip(files, { twice } = {}) {
  const locals = [];
  const central = [];
  let offset = 0;
  const all = Object.entries(files);
  if (twice) all.push([twice, files[twice]]);
  for (const [name, content] of all) {
    const data = Buffer.from(content);
    const packed = deflateRawSync(data);
    const n = Buffer.from(name);
    const head = Buffer.alloc(30);
    head.writeUInt32LE(0x04034b50, 0);
    head.writeUInt16LE(20, 4);
    head.writeUInt16LE(8, 8);
    head.writeUInt32LE(crc32(data), 14);
    head.writeUInt32LE(packed.length, 18);
    head.writeUInt32LE(data.length, 22);
    head.writeUInt16LE(n.length, 26);
    const dir = Buffer.alloc(46);
    dir.writeUInt32LE(0x02014b50, 0);
    head.copy(dir, 6, 4, 28);
    dir.writeUInt32LE(offset, 42);
    locals.push(head, n, packed);
    central.push(dir, n);
    offset += 30 + n.length + packed.length;
  }
  const directory = Buffer.concat(central);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(all.length, 8);
  end.writeUInt16LE(all.length, 10);
  end.writeUInt32LE(directory.length, 12);
  end.writeUInt32LE(offset, 16);
  return Buffer.concat([...locals, directory, end]);
}

// Dart keeps a string with a character above U+00FF as UTF-16, every other one with one byte a character.
const dartString = (text) => Buffer.from(text, /[^\u0000-\u00ff]/.test(text) ? 'utf16le' : 'latin1');
const body = (texts) => Buffer.concat([Buffer.from('\0_kDartSnapshotData\0_kDartSnapshotText\0'), ...texts.flatMap((t) => [dartString(t), Buffer.alloc(2)])]);

export function elf(abi, texts, without = []) {
  const head = Buffer.alloc(64);
  head.writeUInt32BE(0x7f454c46, 0);
  head.writeUInt16LE(MACHINE[abi], 18);
  return Buffer.concat([head, body([...bothTexts(without), ...texts])]);
}

const CPU = { arm64: 0x0100000c, x86_64: 0x01000007 };

/** An Apple universal binary of { abi: texts }, as Xcode makes it (also when there is only arm64). */
export function macho(slices, without = []) {
  const abis = Object.keys(slices);
  const fat = Buffer.alloc(8 + 20 * abis.length);
  fat.writeUInt32BE(0xcafebabe, 0);
  fat.writeUInt32BE(abis.length, 4);
  let offset = fat.length;
  const parts = abis.map((abi, i) => {
    const head = Buffer.alloc(32);
    head.writeUInt32LE(0xfeedfacf, 0);
    head.writeUInt32LE(CPU[abi], 4);
    const part = Buffer.concat([head, body([...bothTexts(without), ...slices[abi]])]);
    fat.writeUInt32BE(CPU[abi], 8 + 20 * i);
    fat.writeUInt32BE(offset, 8 + 20 * i + 8);
    fat.writeUInt32BE(part.length, 8 + 20 * i + 12);
    offset += part.length;
    return part;
  });
  return Buffer.concat([fat, ...parts]);
}

const idOf = (flavour) => `me.nafiulis.golpo${flavour === 'open' ? '.open' : ''}`;
const CHANNEL = 'me.nafiulis.golpo/install_source';

/** The files of an APK. `texts(abi)` are the open-only texts of that ABI's snapshot, `without(abi)` the texts of both editions it lacks; `extra` adds or replaces files (null removes). */
export function apkFiles(flavour, { texts = () => (flavour === 'open' ? openTexts() : []), without = () => [], dex = flavour === 'open' ? CHANNEL : '', extra = {} } = {}) {
  const files = {
    'AndroidManifest.xml': Buffer.from(idOf(flavour), 'utf16le'),
    'classes.dex': `dex\n035\0me.nafiulis.golpo/downloads\0${dex}`,
    'assets/flutter_assets/assets/plugins/org.golpo.one.golpo': zip({ 'manifest.json': '{"id":"org.golpo.one"}' }),
  };
  for (const abi of ABIS) {
    files[`lib/${abi}/libapp.so`] = elf(abi, texts(abi), without(abi));
    files[`lib/${abi}/libflutter.so`] = 'engine';
  }
  return prune({ ...files, ...extra });
}

const prune = (files) => Object.fromEntries(Object.entries(files).filter(([, v]) => v !== null));

export function aabFiles(flavour, options) {
  const out = { 'BundleConfig.pb': 'config' };
  for (const [name, bytes] of Object.entries(apkFiles(flavour, options))) {
    if (name === 'AndroidManifest.xml') out['base/manifest/AndroidManifest.xml'] = idOf(flavour);
    else if (name.endsWith('.dex')) out[`base/dex/${name}`] = bytes;
    else out[`base/${name}`] = bytes;
  }
  return out;
}

export function appFiles(flavour, { texts = flavour === 'open' ? openTexts('ios') : [], without = [], extra = {} } = {}) {
  return prune({
    'Info.plist': `<plist><string>${idOf(flavour)}</string></plist>`,
    Runner: 'native',
    'Frameworks/App.framework/App': macho({ arm64: texts }, without),
    ...extra,
  });
}

export const ipaFiles = (flavour, options) => Object.fromEntries(Object.entries(appFiles(flavour, options)).map(([n, b]) => [`Payload/Runner.app/${n}`, b]));

export function writeFolder(dir, files) {
  for (const [name, bytes] of Object.entries(files)) {
    mkdirSync(dirname(join(dir, name)), { recursive: true });
    writeFileSync(join(dir, name), bytes);
  }
  return dir;
}
