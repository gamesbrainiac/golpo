#!/usr/bin/env node
// Builds the third-party notices that the app's "Open-source licences" page adds to Flutter's own list of Dart
// packages: native code compiled into the app (QuickJS, SQLite), the Android libraries of each edition, and what
// is inside the bundled plugins. Everything is generated from files in the repository; nothing is typed by hand
// except the small tables marked below.
//
//   node tools/audit/notices.mjs --write   writes app/assets/licences/notices-<edition>.json (make notices)
//   node tools/audit/notices.mjs --check   fails when a committed asset differs from what the sources give
//
// Sources: packages/golpo_plugin_host/native/quickjs (LICENSE word for word, plus the notices written in the
// headers of the source), packages/golpo_speech/native/tinyasr/LICENSE, tools/audit/notices/android-libraries.json (refreshed by `make notices-refresh`, the only
// step that runs Gradle), packages/plugin_sdk/LICENSE, the built plugin bundles in app/assets/plugins, and the
// vendored entries of tools/audit/allowed-licences.txt. One asset per edition: an entry that only the open edition
// ships is not in the store edition's asset, and the store asset never mentions the open edition.
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { neverReleased, openEditionOnly } from '../release/first-party-packages.mjs';
import { LIBRARIES_FILE } from './android-libraries.mjs';
import { loadPolicy } from './licences.mjs';
import { readZipBytes } from './zip.mjs';

const here = dirname(fileURLToPath(import.meta.url));
export const EDITIONS = ['store', 'open'];
export const assetPath = (edition) => `app/assets/licences/notices-${edition}.json`;

const read = (root, rel) => readFileSync(join(root, rel), 'utf8');
const squash = (t) => t.replace(/\s+/g, ' ').trim();

// ---------------------------------------------------------------- QuickJS and other vendored native code

/** Comment blocks of a C file that carry a copyright and permission notice, with the comment marks removed. */
export function noticeBlocks(source) {
  const blocks = [];
  for (const m of source.matchAll(/\/\*([\s\S]*?)\*\//g)) {
    const raw = m[1];
    if (!/copyright/i.test(raw) || !/permission is hereby granted|unicode license/i.test(raw)) continue;
    const text = raw
      .split('\n')
      .map((l) => l.replace(/^\s*\* ?/, '').replace(/\s+$/, ''))
      .join('\n')
      .replace(/^\n+|\n+$/g, '');
    blocks.push(text);
  }
  return blocks;
}

/**
 * The notice of QuickJS: its LICENSE file word for word; one line per distinct copyright notice found in the
 * headers of the source files (libregexp, libunicode, dtoa, cutils, the atomics header ...) with the file's
 * own title; and every header whose permission text is not the same MIT text, in full.
 */
export function quickjsNotice(root) {
  const dir = 'packages/golpo_plugin_host/native/quickjs';
  const licence = read(root, `${dir}/LICENSE`);
  const mit = squash(licence.slice(licence.indexOf('Permission is hereby granted')));
  const source = read(root, `${dir}/quickjs-amalgam.c`) + read(root, `${dir}/quickjs.h`);
  const lines = new Map();
  const other = new Map();
  for (const block of noticeBlocks(source)) {
    const at = block.search(/Permission is hereby granted/);
    const body = at >= 0 ? squash(block.slice(at)) : '';
    if (at >= 0 && body === mit) {
      const head = block.slice(0, at).split('\n').map((l) => l.trim()).filter(Boolean);
      const copyrights = head.filter((l) => /^copyright/i.test(l));
      const title = head.find((l) => !/^copyright/i.test(l)) ?? 'source file';
      lines.set(`${title}: ${copyrights.join('; ')}`, true);
    } else {
      other.set(squash(block), block);
    }
  }
  const parts = [licence.replace(/\s+$/, '')];
  if (lines.size) {
    parts.push(
      'Notices written in the headers of the source files of the engine (libregexp, libunicode, dtoa, cutils and the\n' +
        'others are compiled into the same library). They are under the same MIT terms as above:\n\n' +
        [...lines.keys()].sort().map((l) => `- ${l}`).join('\n'),
    );
  }
  for (const block of [...other.values()].sort()) {
    parts.push(`Notice carried by a source file of the engine, in full:\n\n${block}`);
  }
  return {
    covers: ['vendored:quickjs-ng'],
    label: 'QuickJS (quickjs-ng)',
    text: `${parts.join('\n\n')}\n`,
  };
}

/** SQLite is built into the app by the sqlite3 package. It is public domain: no notice is required. */
function sqliteNotice() {
  return {
    covers: [],
    label: 'SQLite',
    text:
      'SQLite is built into the app (through the sqlite3 package, whose own licence is listed with the Dart packages).\n' +
      'The SQLite source code is in the public domain: its authors have disclaimed copyright (https://www.sqlite.org/copyright.html).\n' +
      'No notice is required; this entry is here so that the page is complete.\n',
  };
}

/** The speech recogniser (packages/golpo_speech): TinyASR, Rust's standard library inside it, and the speech data that is downloaded. */
function speechNotices(root) {
  const apache = read(root, 'packages/golpo_speech/native/tinyasr/LICENSE');
  const text = (head, licence) => `${head}\n\n${licence.trimEnd()}\n`;
  return [
    {
      covers: ['vendored:tinyasr', 'vendored:tinyasr-speech-data'],
      label: 'TinyASR',
      text: text(
        'TinyASR writes down the words of an audiobook on this device (https://github.com/dkaraush/tinyasr).\n' +
          'Its speech data is not part of the app: Golpo downloads it only after you agree\n' +
          '(https://huggingface.co/TelegramMessenger/TinyASR). The data was trained mainly on YODAS v3 by ESPnet\n' +
          '(https://huggingface.co/datasets/espnet/yodas3), under the Creative Commons Attribution 3.0 licence\n' +
          '(https://creativecommons.org/licenses/by/3.0/).\n' +
          'The library and the speech data are under the Apache License 2.0:',
        apache,
      ),
    },
    {
      covers: ['vendored:silero-vad'],
      label: 'Silero VAD',
      text: text(
        'Silero VAD finds the speech in a recording (https://github.com/snakers4/silero-vad). It is downloaded with the speech data.',
        read(root, 'tools/audit/notices/licence-texts/silero-vad-MIT.txt'),
      ),
    },
    {
      covers: ['vendored:rust-std'],
      label: 'Rust standard library',
      text: text(
        'Parts of the Rust standard library are inside the speech recogniser (https://github.com/rust-lang/rust).\n' +
          'It may be used under the MIT licence or the Apache License 2.0; here it is the MIT licence:',
        read(root, 'tools/audit/notices/licence-texts/rust-std-MIT.txt'),
      ),
    },
  ];
}

// ---------------------------------------------------------------- plugins

/** The module markers esbuild writes into a bundle: `// src/x.ts`, `// golpo-sdk:...`, `// node_modules/...`. */
export function bundleModules(js) {
  return [...new Set([...js.matchAll(/^ *\/\/ ((?:src|node_modules|golpo-sdk:|\.\.|\/)[^\s]*)$/gm)].map((m) => m[1]))].sort();
}

/**
 * What is inside the bundled plugin packages (app/assets/plugins/*.golpo): their own code, the plugin SDK's
 * runtime module (MIT, packages/plugin_sdk/LICENSE). The page is the one of a finished version, so a plugin that no
 * finished version has (neverReleased) is not named: Project Gutenberg, whose catalogue is public domain and needs no notice.
 * Nor does the page of the store edition name a plugin that it does not have (openEditionOnly).
 * Any module that is none of those makes this throw: third-party code in a plugin needs an entry first.
 */
export function pluginNotices(root, edition) {
  const dir = join(root, 'app/assets/plugins');
  const index = JSON.parse(readFileSync(join(dir, 'index.json'), 'utf8'));
  const never = [...neverReleased(root), ...(edition === 'open' ? [] : openEditionOnly(root))];
  const names = (index.plugins ?? index).filter((p) => !never.includes(p.id)).map((p) => p.file ?? p.path ?? p.id ?? p.name).filter(Boolean);
  const bundles = names.length ? names : [];
  const seen = [];
  for (const file of bundles) {
    const path = join(dir, file.endsWith('.golpo') ? file : `${file}.golpo`);
    if (!existsSync(path)) continue;
    const entries = readZipBytes(readFileSync(path));
    const js = entries.get('plugin.js')?.().toString('utf8') ?? '';
    for (const mod of bundleModules(js)) {
      if (mod.startsWith('src') || mod.startsWith('golpo-sdk:@golpoaudio/plugin-sdk')) continue;
      throw new Error(`${file} bundles ${mod}: third-party code in a plugin needs an entry in tools/audit/notices.mjs first`);
    }
    seen.push(file.replace(/\.golpo$/, ''));
  }
  if (seen.length === 0) throw new Error('no bundled plugin found in app/assets/plugins/index.json');
  const sdk = read(root, 'packages/plugin_sdk/LICENSE').replace(/\s+$/, '');
  return [
    {
      covers: ['plugins:sdk-runtime'],
      label: 'Plugin SDK runtime (inside each bundled plugin)',
      text:
        `Each bundled plugin (${seen.join(', ')}) contains the small runtime module of the Golpo plugin SDK, ` +
        `@golpoaudio/plugin-sdk. Its licence:\n\n${sdk}\n`,
    },
  ];
}

// ---------------------------------------------------------------- Android libraries

const GPL_CE_SOURCE = 'https://github.com/google/desugar_jdk_libs';

/** Which licence a POM's licence name means: 'apache', 'bsd3', 'gpl-ce', 'android-sdk' or 'flutter'; throws otherwise. */
export function licenceClass(licences, coordinate) {
  const names = licences.map((l) => l.name).join(' / ');
  if (/apache/i.test(names)) return 'apache';
  if (/android software development kit/i.test(names)) return 'android-sdk';
  if (/classpath/i.test(names) && /general public license/i.test(names)) return 'gpl-ce';
  if (/flutter engine/i.test(names)) return 'flutter';
  if (/bsd/i.test(names)) return 'bsd3';
  throw new Error(`${coordinate}: licence "${names || '(none)'}" has no text source in tools/audit/notices.mjs`);
}

const CLASS_NAMES = { apache: 'Apache-2.0', bsd3: 'BSD-3-Clause', 'gpl-ce': 'GPL-2.0 with Classpath Exception', 'android-sdk': 'Android SDK terms', flutter: 'Flutter' };
const APACHE_LABEL = 'Apache License, Version 2.0 (text for the Android libraries)';
const labelOf = (coordinate) => {
  const group = coordinate.split(':')[0];
  return group.startsWith('androidx.') ? 'AndroidX libraries (androidx.*)' : `${group} (Android libraries)`;
};

/** Entries for the libraries of one edition, grouped by publisher and licence so the page stays usable. */
export function androidNotices(root, edition) {
  const list = JSON.parse(read(root, LIBRARIES_FILE));
  const coordinates = list.editions[edition];
  if (!coordinates) throw new Error(`${LIBRARIES_FILE} has no list for the ${edition} edition`);
  // The Apache-2.0 text: the one most artefacts carry themselves.
  const counts = new Map();
  for (const lib of Object.values(list.libraries)) {
    for (const h of lib.licenceTexts) if (/Apache License/.test(list.texts[h] ?? '')) counts.set(h, (counts.get(h) ?? 0) + 1);
  }
  const apacheHash = [...counts].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))[0]?.[0];
  if (!apacheHash) throw new Error(`${LIBRARIES_FILE}: no artefact carries the Apache-2.0 text`);
  const gplCe = read(root, 'tools/audit/notices/licence-texts/gpl-2.0-classpath-exception.txt').replace(/\s+$/, '');
  const groups = new Map();
  for (const coordinate of coordinates) {
    const lib = list.libraries[coordinate];
    if (!lib) throw new Error(`${coordinate} is in the ${edition} list but not in ${LIBRARIES_FILE}`);
    const cls = licenceClass(lib.licences, coordinate);
    const key = `${labelOf(coordinate)}|${cls}`;
    const g = groups.get(key) ?? { label: labelOf(coordinate), cls, libs: [] };
    g.libs.push({ coordinate, lib });
    groups.set(key, g);
  }
  const out = [];
  const classesOf = new Map();
  for (const g of groups.values()) classesOf.set(g.label, (classesOf.get(g.label) ?? 0) + 1);
  for (const g of [...groups.values()].sort((a, b) => `${a.label}${a.cls}`.localeCompare(`${b.label}${b.cls}`))) {
    const lines = g.libs.map(({ coordinate, lib }) => {
      const [, a, v] = coordinate.split(':');
      const at = coordinate.split(':')[0];
      const holder = lib.holder ? `Copyright ${lib.holder}` : 'copyright holder not stated by the library';
      return `- ${at}:${a} ${v}: ${holder}`;
    });
    const link = [...new Set(g.libs.flatMap(({ lib }) => lib.licences.map((l) => `${l.name} (${l.url})`)))].join('; ');
    const extra = [];
    const notices = [];
    for (const { coordinate, lib } of g.libs) {
      for (const h of lib.licenceTexts) {
        if (h !== apacheHash && !/Apache License/.test(list.texts[h])) extra.push(`Licence text carried by ${coordinate}:\n\n${list.texts[h]}`);
      }
      for (const n of lib.notices) notices.push(`NOTICE of ${coordinate} (${n.file}):\n\n${list.texts[n.text]}`);
    }
    let body;
    if (g.cls === 'apache') body = `Licence: ${link}. The full licence text is the entry "${APACHE_LABEL}" on this page.`;
    else if (g.cls === 'gpl-ce') {
      body =
        `Licence: ${link}. Source code of this library: ${GPL_CE_SOURCE} ` +
        `(the version used is named above). The library is compiled into the app to run newer Java features on older Android versions.\n\n${gplCe}`;
    } else if (g.cls === 'android-sdk') {
      body =
        `Licence: ${link}. These libraries are Google's own and come under Google's Android Software Development Kit ` +
        'License, not an open-source licence. The Cast framework is used to find and control Google Cast devices on the local network.';
    } else if (g.cls === 'flutter') {
      body = `Licence: ${link}. The Flutter licence texts are listed under "flutter" on this page.`;
    } else body = `Licence: ${link}.`;
    const text = [`${g.libs.length === 1 ? 'Library' : 'Libraries'}:\n${lines.join('\n')}`, body, ...extra, ...notices].join('\n\n');
    out.push({ covers: g.libs.map(({ coordinate }) => `gradle:${coordinate.split(':').slice(0, 2).join(':')}`), label: classesOf.get(g.label) > 1 ? `${g.label}, ${CLASS_NAMES[g.cls]}` : g.label, text: `${text}\n` });
  }
  if (out.some((e) => e.text.includes(APACHE_LABEL))) {
    out.push({ covers: [], label: APACHE_LABEL, text: `${list.texts[apacheHash]}\n` });
  }
  return out;
}

// ---------------------------------------------------------------- assembling

/** All entries of one edition: { label, text, covers }, in page order. */
export function buildEntries(root, edition) {
  if (!EDITIONS.includes(edition)) throw new Error(`unknown edition ${edition}`);
  return [quickjsNotice(root), sqliteNotice(), ...speechNotices(root), ...pluginNotices(root, edition), ...androidNotices(root, edition)];
}

/** The text of the asset of one edition: compact JSON, entries as [label, text]. Nothing about other editions. */
export function buildAsset(root, edition) {
  const entries = buildEntries(root, edition).map((e) => [e.label, e.text]);
  return `${JSON.stringify({ v: 1, entries })}\n`;
}

/**
 * What must be on the page: the vendored entries of the policy, every Gradle exception that "ships in" the app,
 * and every library of the edition's Gradle list. Returns the missing ones ([] when all are covered).
 */
export function missingEntries(root, edition, policyFile = join(here, 'allowed-licences.txt')) {
  const policy = loadPolicy(policyFile);
  const list = JSON.parse(read(root, LIBRARIES_FILE));
  const required = new Set();
  for (const v of policy.vendored.values()) required.add(`vendored:${v.id}`);
  for (const [key, e] of policy.exception) if (key.startsWith('gradle:') && /ships in the/i.test(e.reason)) required.add(key);
  for (const c of list.editions[edition] ?? []) required.add(`gradle:${c.split(':').slice(0, 2).join(':')}`);
  const covered = new Set(buildEntries(root, edition).flatMap((e) => e.covers));
  return [...required].filter((r) => !covered.has(r)).sort();
}

/** Problems with the committed assets: [] when each equals what the sources give, has text and covers everything. */
export function checkAssets(root) {
  const problems = [];
  for (const edition of EDITIONS) {
    const file = assetPath(edition);
    if (!existsSync(join(root, file))) {
      problems.push(`${file} is missing: run make notices`);
      continue;
    }
    if (read(root, file) !== buildAsset(root, edition)) problems.push(`${file} is out of date with its sources: run make notices`);
    const asset = JSON.parse(read(root, file));
    for (const [label, text] of asset.entries) if (!text || !text.trim()) problems.push(`${file}: the entry "${label}" has no text`);
    for (const m of missingEntries(root, edition)) problems.push(`${file}: no entry for ${m}`);
  }
  const store = existsSync(join(root, assetPath('store'))) ? read(root, assetPath('store')) : '';
  if (/\bopen edition\b|golpo-open|Golpo Open/i.test(store)) problems.push(`${assetPath('store')} mentions the open edition`);
  return problems;
}

export function writeAssets(root) {
  for (const edition of EDITIONS) {
    const file = join(root, assetPath(edition));
    mkdirSync(dirname(file), { recursive: true });
    writeFileSync(file, buildAsset(root, edition));
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2);
  let root = resolve(here, '../..');
  let mode = null;
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--root') root = resolve(args[++i]);
    else if (args[i] === '--write' || args[i] === '--check') mode = args[i];
    else {
      console.error(`unknown argument ${args[i]}`);
      process.exit(2);
    }
  }
  if (!mode) {
    console.error('usage: node tools/audit/notices.mjs --write | --check [--root DIR]');
    process.exit(2);
  }
  try {
    if (mode === '--write') {
      writeAssets(root);
      for (const e of EDITIONS) console.log(`wrote ${assetPath(e)} (${Buffer.byteLength(read(root, assetPath(e)))} bytes)`);
    } else {
      const problems = checkAssets(root);
      for (const p of problems) console.log(`FAIL ${p}`);
      console.log(problems.length ? `FAIL notices: ${problems.length} problems` : 'PASS notices');
      process.exit(problems.length ? 1 : 0);
    }
  } catch (e) {
    console.error(`notices: ${e.message}`);
    process.exit(2);
  }
}
