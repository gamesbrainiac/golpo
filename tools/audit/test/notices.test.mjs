// The third-party notices of the licences page (task FND-728): the committed assets match their sources, every
// shipped native or Android dependency of the licence audit has an entry, the QuickJS notice is word for word,
// and the two editions are kept apart. Works on a temporary copy of the repository files it needs.
// Run: node --test tools/audit/test/notices.test.mjs
import assert from 'node:assert/strict';
import { cpSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';
import { NEVER_RELEASED_FILE, OPEN_ONLY_FILE } from '../../release/first-party-packages.mjs';
import { LIBRARIES_FILE, inputsOf, parseDependencyTree, staleness } from '../android-libraries.mjs';
import { EDITIONS, assetPath, bundleModules, checkAssets, licenceClass, missingEntries, noticeBlocks, writeAssets } from '../notices.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const repo = resolve(here, '../../..');
const POLICY = join(repo, 'tools/audit/allowed-licences.txt');

/** A temporary copy of the files the notice tool reads. */
function copyOfRepo() {
  const root = mkdtempSync(join(tmpdir(), 'golpo-notices-'));
  for (const rel of [
    'packages/golpo_plugin_host/native/quickjs',
    'packages/golpo_speech/native/tinyasr/LICENSE',
    'packages/plugin_sdk/LICENSE',
    NEVER_RELEASED_FILE,
    OPEN_ONLY_FILE,
    'app/assets/plugins',
    'app/assets/licences',
    'tools/audit/notices',
  ]) {
    mkdirSync(dirname(join(root, rel)), { recursive: true });
    cpSync(join(repo, rel), join(root, rel), { recursive: true });
  }
  return root;
}
const json = (root, rel) => JSON.parse(readFileSync(join(root, rel), 'utf8'));
const save = (root, rel, value) => writeFileSync(join(root, rel), `${JSON.stringify(value, null, 2)}\n`);

describe('the committed notice assets', () => {
  it('are what the sources give, have text everywhere and cover everything that ships', () => {
    assert.deepEqual(checkAssets(repo), []);
  });

  it('carry the QuickJS licence file word for word, in both editions', () => {
    const licence = readFileSync(join(repo, 'packages/golpo_plugin_host/native/quickjs/LICENSE'), 'utf8').replace(/\s+$/, '');
    for (const edition of EDITIONS) {
      const entries = json(repo, assetPath(edition)).entries;
      const quickjs = entries.find(([label]) => label.startsWith('QuickJS'));
      assert.ok(quickjs, `${edition}: no QuickJS entry`);
      assert.ok(quickjs[1].startsWith(licence), `${edition}: the entry does not start with the LICENSE file text`);
      assert.match(quickjs[1], /Copyright \(c\) 2023 Marcin Kolny/, 'a notice that only a source header carries is missing');
      assert.match(quickjs[1], /UNICODE LICENSE V3/);
    }
  });

  it('carry the licences of the speech recogniser and credit what its speech data was made from', () => {
    const licence = readFileSync(join(repo, 'packages/golpo_speech/native/tinyasr/LICENSE'), 'utf8').trimEnd();
    for (const edition of EDITIONS) {
      const entries = new Map(json(repo, assetPath(edition)).entries);
      assert.ok(entries.get('TinyASR')?.includes(licence), `${edition}: no Apache licence of TinyASR`);
      assert.match(entries.get('TinyASR'), /YODAS v3.*ESPnet[\s\S]*creativecommons\.org\/licenses\/by\/3\.0/);
      assert.match(entries.get('Silero VAD') ?? '', /Copyright \(c\) 2020-present Silero Team/);
      assert.match(entries.get('Rust standard library') ?? '', /The Rust Project Contributors/);
    }
  });

  it('do not name a plugin that no finished version has', () => {
    for (const edition of EDITIONS) assert.doesNotMatch(readFileSync(join(repo, assetPath(edition)), 'utf8'), /gutenberg/i);
  });

  it('name Audnexus in the open edition only', () => {
    assert.match(readFileSync(join(repo, assetPath('open')), 'utf8'), /org\.golpo\.audnexus/);
    assert.doesNotMatch(readFileSync(join(repo, assetPath('store')), 'utf8'), /audnexus/i);
  });

  it('name each Android library of the Gradle list and the Cast framework with its licence link', () => {
    const list = json(repo, LIBRARIES_FILE);
    const store = json(repo, assetPath('store')).entries.map(([, text]) => text).join('\n');
    for (const coordinate of list.editions.store) {
      const [g, a, v] = coordinate.split(':');
      assert.ok(store.includes(`${g}:${a} ${v}`), `${coordinate} is not on the store page`);
    }
    assert.match(store, /play-services-cast-framework 22\.3\.1/);
    assert.match(store, /https:\/\/developer\.android\.com\/studio\/terms\.html/);
    assert.match(store, /desugar_jdk_libs 2\.1\.4/);
  });
});

describe('what makes the notice check fail', () => {
  it('an asset that is out of date with the QuickJS licence file', () => {
    const root = copyOfRepo();
    const file = join(root, 'packages/golpo_plugin_host/native/quickjs/LICENSE');
    writeFileSync(file, readFileSync(file, 'utf8').replace('Copyright (c) 2023-2026 Ben Noordhuis', 'Copyright (c) 2023-2026 Someone Else'));
    assert.ok(checkAssets(root).some((p) => /out of date/.test(p)));
  });

  it('an entry whose text is empty', () => {
    const root = copyOfRepo();
    const asset = json(root, assetPath('store'));
    asset.entries[1][1] = '  \n';
    writeFileSync(join(root, assetPath('store')), `${JSON.stringify(asset)}\n`);
    assert.ok(checkAssets(root).some((p) => /has no text/.test(p)));
  });

  it('a vendored dependency of the audit policy that has no entry', () => {
    const root = copyOfRepo();
    const policy = join(root, 'policy.txt');
    writeFileSync(policy, `${readFileSync(POLICY, 'utf8')}\nvendored libfoo | packages/foo/LICENSE | test\n`);
    assert.deepEqual(missingEntries(root, 'store', policy), ['vendored:libfoo']);
  });

  it('a Gradle exception that "ships in" the app but has no library entry', () => {
    const root = copyOfRepo();
    const policy = join(root, 'policy.txt');
    writeFileSync(policy, `${readFileSync(POLICY, 'utf8')}\nexception gradle:com.example:newlib | MIT | ships in the Android app (test)\n`);
    assert.deepEqual(missingEntries(root, 'store', policy), ['gradle:com.example:newlib']);
  });

  it('a library of the Gradle list that the committed list does not describe', () => {
    const root = copyOfRepo();
    const list = json(root, LIBRARIES_FILE);
    list.editions.store.push('com.example:ghost:1.0');
    save(root, LIBRARIES_FILE, list);
    assert.throws(() => checkAssets(root), /com\.example:ghost:1\.0 is in the store list but not in/);
  });

  it('a licence that has no text source', () => {
    assert.throws(() => licenceClass([{ name: 'Some Custom Licence', url: '' }], 'com.example:x:1'), /no text source/);
  });
});

describe('editions', () => {
  it('an entry that only the open edition ships is on its page and not on the store page', () => {
    const root = copyOfRepo();
    const list = json(root, LIBRARIES_FILE);
    list.editions.open.push('com.example:open-only:1.0');
    list.libraries['com.example:open-only:1.0'] = {
      name: 'open-only',
      url: '',
      licences: [{ name: 'The Apache Software License, Version 2.0', url: 'https://www.apache.org/licenses/LICENSE-2.0.txt' }],
      holder: 'Example',
      notices: [],
      licenceTexts: [],
    };
    save(root, LIBRARIES_FILE, list);
    writeAssets(root);
    assert.match(readFileSync(join(root, assetPath('open')), 'utf8'), /com\.example:open-only 1\.0/);
    assert.doesNotMatch(readFileSync(join(root, assetPath('store')), 'utf8'), /open-only/);
    assert.deepEqual(checkAssets(root), []);
  });

  it('the store asset never mentions the open edition', () => {
    assert.doesNotMatch(readFileSync(join(repo, assetPath('store')), 'utf8'), /open edition|Golpo Open|golpo-open/i);
  });
});

describe('the pieces', () => {
  it('reads copyright notices out of C comment headers, comment marks removed', () => {
    const blocks = noticeBlocks('/*\n * Title\n *\n * Copyright (c) 2020 A\n *\n * Permission is hereby granted, free\n */\nint x; /* other */');
    assert.deepEqual(blocks, ['Title\n\nCopyright (c) 2020 A\n\nPermission is hereby granted, free']);
  });

  it('finds third-party modules in a plugin bundle by esbuild path comments', () => {
    const js = '// src/index.ts\n  // golpo-sdk:@golpoaudio/plugin-sdk\n// node_modules/left-pad/index.js\nvar x = 1; // not a module\n';
    assert.deepEqual(bundleModules(js), ['golpo-sdk:@golpoaudio/plugin-sdk', 'node_modules/left-pad/index.js', 'src/index.ts']);
  });

  it('reads resolved coordinates from a Gradle tree and ignores constraints', () => {
    const tree = '+--- a.b:c:1.0 -> 1.2\n|    +--- d.e:f:2.0 (c)\n|    \\--- g.h:i:3.0 (*)\n';
    assert.deepEqual(parseDependencyTree(tree), ['a.b:c:1.2', 'g.h:i:3.0']);
  });
});

describe('staleness of the committed Android list', () => {
  const tree = (extra = '') => {
    const root = mkdtempSync(join(tmpdir(), 'golpo-stale-'));
    mkdirSync(join(root, 'app/android/app'), { recursive: true });
    writeFileSync(join(root, 'pubspec.lock'), 'packages: {}\n');
    writeFileSync(join(root, 'app/android/app/build.gradle.kts'), `// first\ndependencies {\n    implementation("a.b:c:1.0")\n}\n${extra}`);
    return root;
  };

  it('is clean for the same dependency lines, also after a comment or other setting changed', () => {
    const root = tree();
    const list = { inputs: inputsOf(root) };
    writeFileSync(join(root, 'app/android/app/build.gradle.kts'), '// other comment\nandroid { minSdk = 26 }\ndependencies {\n    implementation("a.b:c:1.0")\n}\n');
    assert.deepEqual(staleness(root, list), []);
  });

  it('complains when a dependency line of a build.gradle.kts or the pubspec.lock changed', () => {
    const root = tree();
    const list = { inputs: inputsOf(root) };
    writeFileSync(join(root, 'app/android/app/build.gradle.kts'), 'dependencies {\n    implementation("a.b:c:2.0")\n}\n');
    assert.match(staleness(root, list).join('\n'), /build\.gradle\.kts changed since the last refresh/);
    const root2 = tree();
    const list2 = { inputs: inputsOf(root2) };
    writeFileSync(join(root2, 'pubspec.lock'), 'packages:\n  x: {}\n');
    assert.match(staleness(root2, list2).join('\n'), /pubspec\.lock changed/);
  });
});
