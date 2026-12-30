// The plugins of a release build (add-reference-plugins task 2.14): when app/release_plugins may be built with, what a
// finished file has to hold, and the iPhone half that puts the folder into a build. The Android half is Gradle's
// (app/android/app/build.gradle.kts); `make guard-flavours` builds with it and looks at the result. The keys are throwaway.
import assert from 'node:assert/strict';
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { after, afterEach, before, describe, it } from 'node:test';
import { DEVELOPMENT_DIR, RELEASE_DIR, STORE_LISTS } from '../first-party-packages.mjs';
import { REAL_ROOT } from './android-open-fixture.mjs';
import { AUDNEXUS, GUTENBERG, PLUGINS, STORE_PLUGINS, createFirstPartyFixture, must, newKey, putIntoApp, runMake, runSignPlugins } from './first-party-fixture.mjs';
import { git } from './sign-apk-fixture.mjs';

const TIMEOUT = { timeout: 120_000 };
const base = realpathSync(mkdtempSync(join(tmpdir(), 'golpo-release-plugins-test-')));
after(() => rmSync(base, { recursive: true, force: true }));
const FILES = ['index.json', ...PLUGINS.map((id) => `${id}.golpo`)];
const STORE_FILES = ['index.json', ...STORE_PLUGINS.map((id) => `${id}.golpo`)];
/** The files a store build made from `dir` takes: the list for it, and what that list names. */
const storeFile = (dir, name) => readFileSync(at(name === 'index.json' ? STORE_LISTS[dir] : `${dir}/${name}`));

let f;
const at = (path) => join(f.root, path);
const tool = (...args) => {
  const r = spawnSync(process.execPath, [at('tools/release/first-party-packages.mjs'), ...args, '--root', f.root], { encoding: 'utf8' });
  return { code: r.status, out: r.stdout + r.stderr };
};
const ready = () => tool('release-ready');
const holds = (flavour, path) => tool('release-artefact', '--flavour', flavour, path);
const refused = (r, pattern) => {
  assert.equal(r.code, 1, r.out);
  assert.match(r.out, pattern);
};
const put = (file, bytes) => {
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, bytes);
};

before(() => {
  mkdirSync(join(base, 'fixture'));
  f = createFirstPartyFixture(join(base, 'fixture'));
}, TIMEOUT);

/** The folder of a release build of the open edition made now, laid out as in an APK, an app bundle or an iPhone app. */
function artefact(name, { layout = 'Payload/Runner.app/Frameworks/App.framework', from = RELEASE_DIR } = {}) {
  const dir = join(base, name);
  rmSync(dir, { recursive: true, force: true });
  cpSync(at(from), join(dir, layout, 'flutter_assets/assets/plugins'), { recursive: true });
  put(join(dir, layout, 'flutter_assets/AssetManifest.bin'), `assets/plugins/${GUTENBERG}.golpo`);
  return { dir, plugins: join(dir, layout, 'flutter_assets/assets/plugins') };
}
/** The same of the store edition. */
function storeArtefact(name, options) {
  const made = artefact(name, options);
  writeFileSync(join(made.plugins, 'index.json'), storeFile(RELEASE_DIR, 'index.json'));
  rmSync(join(made.plugins, `${AUDNEXUS}.golpo`), { force: true });
  return made;
}
function zipped({ dir }) {
  rmSync(`${dir}.zip`, { force: true });
  const r = spawnSync('zip', ['-q', '-r', `${dir}.zip`, '.'], { cwd: dir, encoding: 'utf8' });
  assert.equal(r.status, 0, r.stderr);
  return `${dir}.zip`;
}

describe('while the app holds the TEST ONLY key', TIMEOUT, () => {
  it('a release build may be made, and has no plugin', () => {
    const r = ready();
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /release plugins: none, because the app holds the TEST ONLY key/);
    for (const flavour of ['store', 'open']) assert.equal(holds(flavour, artefact('none').dir).code, 0);
    assert.equal(tool('release-artefact', artefact('none').dir).code, 2, 'the edition has to be named');
  });

  it('a plugin in the release bundle is refused, and so is a missing list', () => {
    cpSync(at(DEVELOPMENT_DIR), at(RELEASE_DIR), { recursive: true });
    refused(ready(), /has to hold an empty list and no plugin while the app holds the TEST ONLY key/);
    rmSync(at(RELEASE_DIR), { recursive: true });
    mkdirSync(at(RELEASE_DIR));
    refused(ready(), /has to hold an empty list/);
    git(f, 'checkout', '-q', '--', RELEASE_DIR);
  });

  it('there is nothing to take into the release bundle', () => {
    const r = runMake(f, 'bundle-plugins', 'RELEASE=1');
    assert.notEqual(r.code, 0);
    assert.match(r.out, /the app holds the TEST ONLY key, so there is no release bundle yet/);
    assert.equal(git(f, 'status', '--porcelain'), '');
  });
});

describe("with the owner's key in the app", TIMEOUT, () => {
  before(() => {
    const key = newKey(f, 'throwaway.key');
    putIntoApp(f, key);
    refused(ready(), /org\.golpo\.librivox is not signed yet/);
    must(runSignPlugins(f, key));
    must(runMake(f, 'bundle-plugins', 'RELEASE=1'));
    git(f, 'add', '-A');
    git(f, 'commit', '-q', '-m', 'signed');
  }, TIMEOUT);
  afterEach(() => {
    git(f, 'checkout', '-q', '--', 'app');
    git(f, 'clean', '-q', '-f', '--', 'app');
  });

  it('a release build may be made with every plugin signed, and with no fewer', () => {
    const r = ready();
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /release plugins: org\.golpo\.librivox \S+, org\.golpo\.openlibrary \S+, org\.golpo\.audnexus \S+\n/);
    rmSync(at(`${RELEASE_DIR}/${PLUGINS[1]}.golpo`));
    refused(ready(), /org\.golpo\.openlibrary is not signed yet/);
  });

  it('a list for store builds that is not the one of the release bundle stops a release build', () => {
    cpSync(at(`${RELEASE_DIR}/index.json`), at(STORE_LISTS[RELEASE_DIR]));
    refused(ready(), /app\/store_plugins\/release\.json is stale or missing/);
    refused(tool('store-lists', '--check'), /release\.json is stale or missing/);
    assert.equal(tool('store-lists').code, 0);
    assert.equal(git(f, 'status', '--porcelain'), '');
  });

  it('Project Gutenberg in the release bundle stops a release build', () => {
    cpSync(at(`${DEVELOPMENT_DIR}/${GUTENBERG}.golpo`), at(`${RELEASE_DIR}/${GUTENBERG}.golpo`));
    refused(ready(), /org\.golpo\.gutenberg is never part of a finished version/);
  });

  for (const [what, layout, pack] of [
    ['an APK', 'assets', zipped],
    ['an app bundle', 'base/assets', zipped],
    ['an IPA', 'Payload/Runner.app/Frameworks/App.framework', zipped],
    ['an .app folder', 'Frameworks/App.framework', ({ dir }) => dir],
  ]) {
    it(`${what} has to hold exactly the release bundle`, () => {
      const good = holds('open', pack(artefact('good', { layout })));
      assert.equal(good.code, 0, good.out);
      assert.ok(good.out.includes(`(open: ${[...FILES].sort().join(', ')})`), good.out);

      refused(holds('open', pack(artefact('dev', { layout, from: DEVELOPMENT_DIR }))), /org\.golpo\.gutenberg\.golpo is in the release build but not in app\/release_plugins/);
      const less = artefact('less', { layout });
      rmSync(join(less.plugins, `${PLUGINS[0]}.golpo`));
      refused(holds('open', pack(less)), /org\.golpo\.librivox\.golpo of app\/release_plugins is missing/);
      const other = artefact('other', { layout });
      cpSync(join(other.plugins, `${PLUGINS[0]}.golpo`), join(other.plugins, `${PLUGINS[1]}.golpo`));
      refused(holds('open', pack(other)), /org\.golpo\.openlibrary\.golpo in the release build is not the one/);
      const none = artefact('empty', { layout });
      rmSync(none.plugins, { recursive: true });
      refused(holds('open', pack(none)), /index\.json of app\/release_plugins is missing/);
    });

    it(`${what} of the store edition may not hold Audnexus, and one of the open edition has to`, () => {
      const good = holds('store', pack(storeArtefact('store', { layout })));
      assert.equal(good.code, 0, good.out);
      assert.ok(good.out.includes(`(store: ${[...STORE_FILES].sort().join(', ')})`), good.out);
      refused(holds('open', pack(storeArtefact('store', { layout }))), /org\.golpo\.audnexus\.golpo of app\/release_plugins is missing/);

      const leak = storeArtefact('leak', { layout });
      cpSync(at(`${RELEASE_DIR}/${AUDNEXUS}.golpo`), join(leak.plugins, `${AUDNEXUS}.golpo`));
      refused(holds('store', pack(leak)), /org\.golpo\.audnexus\.golpo is in the store build, and only the open edition has it/);
      // a wrong committed list does not make it right
      cpSync(at(`${RELEASE_DIR}/index.json`), at(STORE_LISTS[RELEASE_DIR]));
      refused(holds('store', pack(artefact('all', { layout }))), /index\.json in the release build is not the one of app\/store_plugins\/release\.json/);
    });
  }

  // The build phase of the Runner target, with the folders and variables that Xcode gives it.
  const phase = (env, prepare = () => {}) => {
    const products = join(base, 'products');
    const framework = join(products, 'App.framework');
    rmSync(products, { recursive: true, force: true });
    cpSync(at(DEVELOPMENT_DIR), join(framework, 'flutter_assets/assets/plugins'), { recursive: true });
    put(join(products, 'bin/codesign'), `#!/bin/sh\nprintf '%s\\n' "$*" >> "${products}/codesign.log"\n`);
    spawnSync('chmod', ['755', join(products, 'bin/codesign')]);
    mkdirSync(at('app/ios'), { recursive: true });
    prepare(framework);
    const r = spawnSync('/bin/sh', [join(REAL_ROOT, 'app/ios/release_plugins.sh')], { encoding: 'utf8', env: { PATH: `${join(products, 'bin')}:/usr/bin:/bin`, SRCROOT: at('app/ios'), BUILT_PRODUCTS_DIR: products, ...env } });
    const dir = join(framework, 'flutter_assets/assets/plugins');
    const log = join(products, 'codesign.log');
    return { code: r.status, out: r.stdout + r.stderr, dir, files: existsSync(dir) ? readdirSync(dir).sort() : [], signed: existsSync(log) ? readFileSync(log, 'utf8') : '', framework };
  };

  it('an iPhone release build gets the release bundle, and the framework is signed again', () => {
    const open = (name) => readFileSync(at(`${RELEASE_DIR}/${name}`));
    const store = (name) => storeFile(RELEASE_DIR, name);
    // (a configuration that is not one of the open edition's counts as the store edition)
    for (const [env, files, want] of [
      [{ CONFIGURATION: 'Release-store' }, STORE_FILES, store],
      [{ CONFIGURATION: 'Release-open' }, FILES, open],
      [{ CONFIGURATION: 'Custom', FLUTTER_BUILD_MODE: 'release' }, STORE_FILES, store],
    ]) {
      const r = phase(env);
      assert.equal(r.code, 0, r.out);
      assert.deepEqual(r.files, [...files].sort());
      for (const name of files) assert.deepEqual(readFileSync(join(r.dir, name)), want(name));
      assert.equal(r.signed, `--force --sign - ${r.framework}/App\n`);
    }
    assert.match(phase({ CONFIGURATION: 'Release-store', EXPANDED_CODE_SIGN_IDENTITY: 'ABC' }).signed, /^--force --sign ABC /);
  });

  it('debug and profile builds keep the development bundle, those of the store edition without Audnexus', () => {
    for (const env of [{ CONFIGURATION: 'Debug-open' }, { CONFIGURATION: 'Profile-open' }]) {
      const r = phase(env);
      assert.equal(r.code, 0, r.out);
      assert.ok(r.files.includes(`${GUTENBERG}.golpo`) && r.files.includes(`${AUDNEXUS}.golpo`));
      assert.equal(r.signed, '');
    }
    // (the last one: what `flutter build ios --config-only --profile` and an archive of the Release configuration give)
    for (const env of [{ CONFIGURATION: 'Debug-store' }, { CONFIGURATION: 'Profile-store' }, { CONFIGURATION: 'Release-store', FLUTTER_BUILD_MODE: 'profile' }]) {
      const r = phase(env);
      assert.equal(r.code, 0, r.out);
      assert.deepEqual(r.files, [...STORE_FILES, `${GUTENBERG}.golpo`].sort());
      for (const name of r.files) assert.deepEqual(readFileSync(join(r.dir, name)), storeFile(DEVELOPMENT_DIR, name));
      assert.equal(r.signed, `--force --sign - ${r.framework}/App\n`);
    }
  });

  it('an iPhone release build fails without the release bundle, or when Flutter puts its assets elsewhere', () => {
    refused(phase({ CONFIGURATION: 'Release-open' }, () => rmSync(at(RELEASE_DIR), { recursive: true })), /error: .*index\.json is missing/);
    refused(phase({ CONFIGURATION: 'Release-store' }, () => rmSync(at(STORE_LISTS[RELEASE_DIR]))), /error: .*release\.json is missing/);
    git(f, 'checkout', '-q', '--', 'app');
    refused(phase({ CONFIGURATION: 'Release-store' }, (framework) => rmSync(join(framework, 'flutter_assets'), { recursive: true })), /error: .* is not there/);
  });

  it('the Gradle build does the same for every variant that is not a debug or profile one of the open edition', () => {
    const gradle = readFileSync(join(REAL_ROOT, 'app/android/app/build.gradle.kts'), 'utf8');
    const block = gradle.slice(gradle.indexOf('tasks.withType<com.flutter.gradle.tasks.CopyFlutterAssetsTask>().configureEach {'));
    const parts = [
      'val release = name.endsWith("Release")',
      'val open = name.startsWith("copyFlutterAssetsOpen")',
      'if (open && !release) return@configureEach',
      'val source = golpoAppDir.resolve(if (release) "release_plugins" else "assets/plugins")',
      'val list = if (open) source.resolve("index.json") else golpoAppDir.resolve("store_plugins/${if (release) "release" else "development"}.json")',
      'doLast {',
      'val names = list.readText()',
      'target.deleteRecursively()',
      'list.copyTo(target.resolve("index.json"))',
      'source.listFiles { f -> f.extension == "golpo" && "\\"${f.name}\\"" in names }!!.forEach { it.copyTo(target.resolve(it.name)) }',
    ];
    let at_ = 0;
    for (const part of parts) {
      const found = block.indexOf(part, at_);
      assert.ok(found >= 0, `missing or out of order: ${part}`);
      at_ = found + part.length;
    }
    // no other line of the file touches the plugins of a build
    assert.equal(gradle.split('CopyFlutterAssetsTask>()').length, 2);
  });

  it('the Xcode project starts it right after Flutter, and stops when it fails', () => {
    const project = readFileSync(join(REAL_ROOT, 'app/ios/Runner.xcodeproj/project.pbxproj'), 'utf8');
    assert.match(project, /xcode_backend\.sh\\" build && \/bin\/sh \\"\$SRCROOT\/release_plugins\.sh\\"";/);
  });
});
