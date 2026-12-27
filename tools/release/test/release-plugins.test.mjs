// The plugins of a release build (add-reference-plugins task 2.14): when app/release_plugins may be built with, what a
// finished file has to hold, and the iPhone half that puts the folder into a build. The Android half is Gradle's
// (app/android/app/build.gradle.kts); `make guard-flavours` builds with it and looks at the result. The keys are throwaway.
import assert from 'node:assert/strict';
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { after, afterEach, before, describe, it } from 'node:test';
import { DEVELOPMENT_DIR, RELEASE_DIR } from '../first-party-packages.mjs';
import { REAL_ROOT } from './android-open-fixture.mjs';
import { GUTENBERG, PLUGINS, createFirstPartyFixture, must, newKey, putIntoApp, runMake, runSignPlugins } from './first-party-fixture.mjs';
import { git } from './sign-apk-fixture.mjs';

const TIMEOUT = { timeout: 120_000 };
const base = realpathSync(mkdtempSync(join(tmpdir(), 'golpo-release-plugins-test-')));
after(() => rmSync(base, { recursive: true, force: true }));
const FILES = ['index.json', ...PLUGINS.map((id) => `${id}.golpo`)];

let f;
const at = (path) => join(f.root, path);
const tool = (...args) => {
  const r = spawnSync(process.execPath, [at('tools/release/first-party-packages.mjs'), ...args, '--root', f.root], { encoding: 'utf8' });
  return { code: r.status, out: r.stdout + r.stderr };
};
const ready = () => tool('release-ready');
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

/** The folder of a release build made now, laid out as in an APK, an app bundle or an iPhone app. */
function artefact(name, { layout = 'Payload/Runner.app/Frameworks/App.framework', from = RELEASE_DIR } = {}) {
  const dir = join(base, name);
  rmSync(dir, { recursive: true, force: true });
  cpSync(at(from), join(dir, layout, 'flutter_assets/assets/plugins'), { recursive: true });
  put(join(dir, layout, 'flutter_assets/AssetManifest.bin'), `assets/plugins/${GUTENBERG}.golpo`);
  return { dir, plugins: join(dir, layout, 'flutter_assets/assets/plugins') };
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
    assert.equal(tool('release-artefact', artefact('none').dir).code, 0);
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
    assert.match(r.out, /release plugins: org\.golpo\.librivox \S+, org\.golpo\.openlibrary \S+\n/);
    rmSync(at(`${RELEASE_DIR}/${PLUGINS[1]}.golpo`));
    refused(ready(), /org\.golpo\.openlibrary is not signed yet/);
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
      const good = tool('release-artefact', pack(artefact('good', { layout })));
      assert.equal(good.code, 0, good.out);
      assert.ok(good.out.includes(`(${[...FILES].sort().join(', ')})`), good.out);

      refused(tool('release-artefact', pack(artefact('dev', { layout, from: DEVELOPMENT_DIR }))), /org\.golpo\.gutenberg\.golpo is in the release build but not in app\/release_plugins/);
      const less = artefact('less', { layout });
      rmSync(join(less.plugins, `${PLUGINS[0]}.golpo`));
      refused(tool('release-artefact', pack(less)), /org\.golpo\.librivox\.golpo of app\/release_plugins is missing/);
      const other = artefact('other', { layout });
      cpSync(join(other.plugins, `${PLUGINS[0]}.golpo`), join(other.plugins, `${PLUGINS[1]}.golpo`));
      refused(tool('release-artefact', pack(other)), /org\.golpo\.openlibrary\.golpo in the release build is not the one/);
      const none = artefact('empty', { layout });
      rmSync(none.plugins, { recursive: true });
      refused(tool('release-artefact', pack(none)), /index\.json of app\/release_plugins is missing/);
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
    for (const env of [{ CONFIGURATION: 'Release-store' }, { CONFIGURATION: 'Release-open' }, { CONFIGURATION: 'Custom', FLUTTER_BUILD_MODE: 'release' }]) {
      const r = phase(env);
      assert.equal(r.code, 0, r.out);
      assert.deepEqual(r.files, [...FILES].sort());
      for (const name of FILES) assert.deepEqual(readFileSync(join(r.dir, name)), readFileSync(at(`${RELEASE_DIR}/${name}`)));
      assert.equal(r.signed, `--force --sign - ${r.framework}/App\n`);
    }
    assert.match(phase({ CONFIGURATION: 'Release-store', EXPANDED_CODE_SIGN_IDENTITY: 'ABC' }).signed, /^--force --sign ABC /);
  });

  it('debug and profile builds keep the development bundle', () => {
    // (the last one: what `flutter build ios --config-only --profile` and an archive of the Release configuration give)
    for (const env of [{ CONFIGURATION: 'Debug-open' }, { CONFIGURATION: 'Profile-store' }, { CONFIGURATION: 'Release-store', FLUTTER_BUILD_MODE: 'profile' }]) {
      const r = phase(env);
      assert.equal(r.code, 0, r.out);
      assert.ok(r.files.includes(`${GUTENBERG}.golpo`));
      assert.equal(r.signed, '');
    }
  });

  it('an iPhone release build fails without the release bundle, or when Flutter puts its assets elsewhere', () => {
    refused(phase({ CONFIGURATION: 'Release-store' }, () => rmSync(at(RELEASE_DIR), { recursive: true })), /error: .*index\.json is missing/);
    git(f, 'checkout', '-q', '--', 'app');
    refused(phase({ CONFIGURATION: 'Release-store' }, (framework) => rmSync(join(framework, 'flutter_assets'), { recursive: true })), /error: .* is not there/);
  });

  it('the Xcode project starts it right after Flutter, and stops when it fails', () => {
    const project = readFileSync(join(REAL_ROOT, 'app/ios/Runner.xcodeproj/project.pbxproj'), 'utf8');
    assert.match(project, /xcode_backend\.sh\\" build && \/bin\/sh \\"\$SRCROOT\/release_plugins\.sh\\"";/);
  });
});
