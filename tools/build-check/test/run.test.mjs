// `make build-check` against fixture repositories with a pretend make, aapt2 and xcodebuild (bootstrap-foundation 7.4).
// No Flutter, Gradle or Xcode runs; a real build never runs inside make check.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { after, describe, it } from 'node:test';
import { bumpedChangelog } from '../../release/bump.mjs';
import { verifyAndroid, verifyIos } from '../verify.mjs';
import { VERSIONS, createFixture } from './fixture.mjs';

const fixtures = [];
const fixture = () => {
  const f = createFixture();
  fixtures.push(f);
  return f;
};
after(() => fixtures.forEach((f) => f.cleanup()));
const line = (r, label) => r.lines.find((l) => l.startsWith('PASS ') && l.includes(label)) ?? r.lines.find((l) => /^(FAIL|SKIP|NOT CHECKED)\s/.test(l) && l.includes(label));
const mac = { skip: process.platform !== 'darwin' && 'iOS artefacts are read with plutil (macOS)' };

describe('what is built for a change', () => {
  it('documentation, plan text and tooling alone need no build, and it says so', () => {
    const f = fixture();
    f.write('docs/ci.md', '# CI, changed\n');
    f.write('openspec/changes/x/tasks.md', '- [ ] 1\n');
    f.write('tools/audit/audit.mjs', '// tooling\n');
    f.commit();
    const r = f.run();
    assert.equal(r.code, 0, r.out);
    assert.deepEqual(f.calls(), []);
    for (const l of ['android store', 'android open', 'ios store']) {
      assert.match(line(r, l), /^SKIP\s+.*not needed, because only documentation, plan text and tooling changed \(3 files\)/);
    }
    assert.match(r.out, /PASS: no build was needed/);
  });

  it('the CHANGELOG.md that the first release adds needs no build and is a classified path', () => {
    const f = fixture();
    f.write('CHANGELOG.md', bumpedChangelog('', '0.1.0', '- The first release.'));
    f.commit();
    const r = f.run();
    assert.equal(r.code, 0, r.out);
    assert.deepEqual(f.calls(), []);
    assert.match(line(r, 'android store'), /^SKIP\s+.*not needed, because only documentation, plan text and tooling changed \(1 file\)/);
    assert.doesNotMatch(r.out, /CHANGELOG\.md.*not classified|not classified.*CHANGELOG\.md/);
  });

  it('a change to the app builds both Android flavours and iOS, and checks each', mac, () => {
    const f = fixture();
    f.write('app/lib/main.dart', 'void main() { print(1); }\n');
    f.commit();
    const r = f.run();
    assert.equal(r.code, 0, r.out);
    assert.deepEqual(f.calls(), ['build-android-store', 'build-android-open', 'build-ios-store', 'build-ios-open', 'guard-flavours', 'flavour-parity']);
    assert.match(line(r, 'android store'), /^PASS\s+android store\s+[\d.]+s\s+[\d.]+ MiB/);
    assert.match(line(r, 'android open'), /^PASS/);
    assert.match(line(r, 'ios store'), /^PASS/);
    assert.match(r.out, /id me\.nafiulis\.golpo\.open, label "Golpo Open"/);
    assert.match(r.out, /3 bundled plugin files equal the committed ones/);
    assert.match(r.out, /no PlugIns\/\*\.appex \(no extension built yet: accepted\)/);
  });

  it('a change to app/ios builds iOS only; Android is not needed, because no changed path reaches it', mac, () => {
    const f = fixture();
    f.write('app/ios/Runner/AppDelegate.swift', '// changed\n');
    f.commit();
    const r = f.run();
    assert.equal(r.code, 0, r.out);
    assert.deepEqual(f.calls(), ['build-ios-store', 'build-ios-open', 'flavour-parity']);
    assert.match(line(r, 'android store'), /^SKIP\s.*not needed, because no changed path can reach the Android app/);
    assert.match(line(r, 'ios store'), /^PASS/);
  });

  it('a change to app/android builds both Android flavours only', () => {
    const f = fixture();
    f.write('app/android/app/build.gradle.kts', '// changed\n');
    f.commit();
    const r = f.run();
    assert.equal(r.code, 0, r.out);
    assert.deepEqual(f.calls(), ['build-android-store', 'build-android-open', 'guard-flavours', 'flavour-parity']);
    assert.match(line(r, 'ios store'), /^SKIP\s.*not needed, because no changed path can reach the iPhone app/);
  });

  it('pubspec.lock, a package, an asset, a shared build script and the pinned versions each need the iOS build', mac, () => {
    for (const path of ['pubspec.lock', 'packages/golpo_core/lib/a.dart', 'app/assets/fonts/x.ttf', 'tools/lib/flavour.sh', 'app/pubspec.yaml', 'tools/versions.env']) {
      const f = fixture();
      f.write(path, path === 'tools/versions.env' ? `${VERSIONS}# changed\n` : `${path} changed\n`);
      f.commit();
      const r = f.run();
      assert.equal(r.code, 0, `${path}: ${r.out}`);
      assert.deepEqual(f.calls(), ['build-android-store', 'build-android-open', 'build-ios-store', 'build-ios-open', 'guard-flavours', 'flavour-parity'], path);
    }
  });

  it('plugin sources, tests and notes inside app or packages need no build', () => {
    const f = fixture();
    f.write('plugins/org.golpo.one/src/index.ts', '// changed\n');
    f.write('app/test/x_test.dart', '// test\n');
    f.write('packages/golpo_core/README.md', '# notes\n');
    f.commit();
    const r = f.run();
    assert.equal(r.code, 0, r.out);
    assert.deepEqual(f.calls(), []);
  });

  it('a path nobody classified builds everything and says which path it was', mac, () => {
    const f = fixture();
    f.write('brand-new-folder/file.txt', 'x\n');
    f.commit();
    const r = f.run();
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /WARNING: 1 changed path is in no rule of tools\/build-check\/classify\.mjs, so both builds run: brand-new-folder\/file\.txt/);
    assert.deepEqual(f.calls(), ['build-android-store', 'build-android-open', 'build-ios-store', 'build-ios-open', 'guard-flavours', 'flavour-parity']);
  });

  it('uncommitted and untracked changes count, not only commits', () => {
    const f = fixture();
    f.write('app/lib/main.dart', 'void main() { print(2); }\n'); // not committed
    const r = f.run({ SKIP_IOS: '1' });
    assert.equal(r.code, 0, r.out);
    assert.deepEqual(f.calls(), ['build-android-store', 'build-android-open', 'guard-flavours', 'flavour-parity']);
    const g = fixture();
    g.write('app/lib/new_file.dart', '// untracked\n');
    g.run({ SKIP_IOS: '1' });
    assert.deepEqual(g.calls(), ['build-android-store', 'build-android-open', 'guard-flavours', 'flavour-parity']);
  });

  it('ALL=1 builds everything, whatever changed', mac, () => {
    const f = fixture();
    f.write('docs/ci.md', '# only docs\n');
    f.commit();
    const r = f.run({ ALL: '1' });
    assert.equal(r.code, 0, r.out);
    assert.deepEqual(f.calls(), ['build-android-store', 'build-android-open', 'build-ios-store', 'build-ios-open', 'guard-flavours', 'flavour-parity']);
    assert.match(r.out, /ALL=1: building everything/);
  });

  it('BASE=<ref> compares with that ref; an unknown ref builds everything and warns', () => {
    const f = fixture();
    f.write('app/lib/main.dart', 'void main() { print(3); }\n');
    f.commit('app change');
    f.write('docs/ci.md', '# docs after the app change\n');
    f.commit('docs change');
    const docsOnly = f.run({ BASE: 'HEAD~1' });
    assert.equal(docsOnly.code, 0, docsOnly.out);
    assert.deepEqual(f.calls(), []);
    assert.match(docsOnly.out, /comparing with HEAD~1 .*: 1 changed path\b/);
    const sinceMain = f.run({ BASE: 'main', SKIP_IOS: '1' });
    assert.deepEqual(f.calls(), ['build-android-store', 'build-android-open', 'guard-flavours', 'flavour-parity']);
    assert.match(sinceMain.out, /comparing with main/);
    const unknown = f.run({ BASE: 'origin/nowhere', SKIP_IOS: '1' });
    assert.match(unknown.out, /WARNING: origin\/nowhere is not a known ref here .*building everything/);
    assert.equal(f.calls().length, 8);
  });

  it('nothing changed since the base: nothing is built', () => {
    const f = fixture();
    const r = f.run();
    assert.equal(r.code, 0, r.out);
    assert.match(line(r, 'ios store'), /not needed, because nothing changed since main/);
  });
});

describe('both flavours before a push (add-open-distribution 1.12)', () => {
  const change = () => {
    const f = fixture();
    f.write('app/lib/main.dart', 'void main() { print(7); }\n');
    f.commit();
    return f;
  };
  it('Both flavours before a push: one result line each for the store and the open build, then the guard and the parity', mac, () => {
    const f = change();
    const r = f.run();
    assert.equal(r.code, 0, r.out);
    for (const l of ['android store', 'android open', 'ios store', 'ios open', 'guard flavours', 'flavour parity']) assert.match(line(r, l), /^PASS/, l);
    assert.match(r.out, /build-check: PASS$/m);
  });
  it('Break only in open: a stand-in build that breaks only the open flavour fails the check and names it', () => {
    const f = change();
    const r = f.run({ SKIP_IOS: '1' }, { 'build-android-open': { status: 1 } });
    assert.equal(r.code, 1, r.out);
    assert.match(line(r, 'android store'), /^PASS/);
    assert.match(line(r, 'android open'), /^FAIL\s+android open\s/);
    assert.match(r.out, /build-check: FAIL: android-open/);
    assert.match(r.out, /build-check: FAIL: android-open;/);
  });
  it('a broken open iPhone build fails the check and names ios open', mac, () => {
    const f = change();
    const r = f.run({}, { 'build-ios-open': { status: 65 } });
    assert.equal(r.code, 1, r.out);
    assert.match(line(r, 'ios store'), /^PASS/);
    assert.match(line(r, 'ios open'), /^FAIL\s+ios open\s/);
    assert.match(r.out, /build-check: FAIL: ios-open/);
  });
  it('the open iPhone app must carry the open bundle id and label', mac, () => {
    const f = change();
    const r = f.run({}, { 'build-ios-open': { bundleId: 'me.nafiulis.golpo', label: 'Golpo' } });
    assert.equal(r.code, 1, r.out);
    assert.match(r.out, /bundle id is me\.nafiulis\.golpo; the open flavour's is me\.nafiulis\.golpo\.open/);
    assert.match(r.out, /label is "Golpo"; the open flavour's is "Golpo Open"/);
  });
  it('a guard failure fails the check on its own line and does not hide the parity run', () => {
    const f = change();
    const r = f.run({ SKIP_IOS: '1' }, { 'guard-flavours': { status: 1 } });
    assert.equal(r.code, 1, r.out);
    assert.match(line(r, 'android open'), /^PASS/);
    assert.match(line(r, 'guard flavours'), /^FAIL\s+guard flavours\s/);
    assert.match(line(r, 'flavour parity'), /^PASS/);
    assert.match(r.out, /build-check: FAIL: guard-flavours/);
  });
  it('a parity failure fails the check', () => {
    const f = change();
    const r = f.run({ SKIP_IOS: '1' }, { 'flavour-parity': { status: 1 } });
    assert.equal(r.code, 1, r.out);
    assert.match(line(r, 'flavour parity'), /^FAIL/);
  });
  it('a change that reaches only the iPhone app runs no guard (it judges release APKs), but runs the parity', mac, () => {
    const f = fixture();
    f.write('app/ios/Runner/AppDelegate.swift', '// ios only\n');
    f.commit();
    const r = f.run();
    assert.equal(r.code, 0, r.out);
    assert.match(line(r, 'guard flavours'), /^SKIP\s.*no changed path can reach the Android app/);
    assert.match(line(r, 'flavour parity'), /^PASS/);
  });
  it('documentation alone runs neither the guard nor the parity', () => {
    const f = fixture();
    f.write('docs/ci.md', '# changed\n');
    f.commit();
    const r = f.run();
    assert.equal(r.code, 0, r.out);
    assert.deepEqual(f.calls(), []);
    assert.match(line(r, 'guard flavours'), /^SKIP\s.*not needed/);
    assert.match(line(r, 'flavour parity'), /^SKIP\s.*not needed/);
  });
});

describe('a failure fails the check', () => {
  it('a failed build names it, shows the end of its log and exits 1', mac, () => {
    const f = fixture();
    f.write('app/ios/Runner/AppDelegate.swift', '// breaks\n');
    f.commit();
    const r = f.run({}, { 'build-ios-store': { status: 65 } });
    assert.equal(r.code, 1, r.out);
    assert.match(line(r, 'ios store'), /^FAIL\s+ios store\s+[\d.]+s\s+make build-ios-store failed \(exit 65\)/);
    assert.match(r.out, /\| pretend failure of build-ios-store/);
    assert.match(r.out, /build-check: FAIL: ios-store/);
  });

  it('one failing build does not hide the others', mac, () => {
    const f = fixture();
    f.write('app/lib/main.dart', 'void main() { print(4); }\n');
    f.commit();
    const r = f.run({}, { 'build-android-open': { status: 1 } });
    assert.equal(r.code, 1, r.out);
    assert.match(line(r, 'android store'), /^PASS/);
    assert.match(line(r, 'android open'), /^FAIL/);
    assert.match(line(r, 'ios store'), /^PASS/);
    assert.match(r.out, /build-check: FAIL: android-open/);
  });

  it('a build that succeeds but leaves no artefact fails, even when an old one was there', () => {
    const f = fixture();
    f.write('app/android/app/build.gradle.kts', '// changed\n');
    f.commit();
    assert.equal(f.run({}, {}).code, 0);
    const r = f.run({}, { 'build-android-store': { noArtefact: true } });
    assert.equal(r.code, 1, r.out);
    assert.match(line(r, 'android store'), /^FAIL/);
    assert.match(r.out, /- the build left no APK at /);
  });

  it('a wrong application id, a wrong label and the test copy fail', () => {
    const f = fixture();
    f.write('app/android/app/build.gradle.kts', '// changed\n');
    f.commit();
    let r = f.run({}, { 'build-android-open': { id: 'me.nafiulis.golpo' } });
    assert.equal(r.code, 1, r.out);
    assert.match(r.out, /application id is me\.nafiulis\.golpo; the open flavour's is me\.nafiulis\.golpo\.open/);
    r = f.run({}, { 'build-android-store': { label: 'Golpo Open' } });
    assert.match(r.out, /label is "Golpo Open"; the store flavour's is "Golpo"/);
    r = f.run({}, { 'build-android-store': { id: 'me.nafiulis.golpo.e2e', label: 'Golpo test' } });
    assert.match(r.out, /the APK is the device-test copy \(me\.nafiulis\.golpo\.e2e\)/);
    assert.match(r.out, /the label is "Golpo test"/);
  });

  it('bundled plugins that differ from, miss or add to the committed ones fail', () => {
    const f = fixture();
    f.write('app/android/app/build.gradle.kts', '// changed\n');
    f.commit();
    assert.match(f.run({}, { 'build-android-store': { plugins: 'different' } }).out, /bundled plugins differ from the committed ones .*: index\.json/);
    assert.match(f.run({}, { 'build-android-store': { plugins: 'missing' } }).out, /bundled plugins missing from the build: index\.json/);
    assert.match(f.run({}, { 'build-android-store': { plugins: 'extra' } }).out, /bundled plugins in the build that are not committed: org\.example\.stray\.golpo/);
  });

  it('a plugin that only the open edition has fails in a store build, and is missed in an open one', () => {
    const f = fixture();
    f.write('app/android/app/build.gradle.kts', '// changed\n');
    f.commit();
    const clean = f.run();
    assert.equal(clean.code, 0, clean.out);
    const leak = f.run({}, { 'build-android-store': { plugins: 'openOnly' } });
    assert.notEqual(leak.code, 0);
    assert.match(leak.out, /the store build holds plugins that only the open edition has: org\.golpo\.open\.golpo/);
    const { problems } = verifyAndroid({ apk: join(f.root, 'app/build/app/outputs/flutter-apk/app-store-debug.apk'), flavour: 'open', root: f.root });
    assert.ok(problems.some((p) => /bundled plugins differ from the committed ones .*: index\.json/.test(p)), problems.join('\n'));
  });

  it('a development certificate or CA name in the build fails', () => {
    const f = fixture();
    f.write('app/android/app/build.gradle.kts', '// changed\n');
    f.commit();
    assert.match(f.run({}, { 'build-android-store': { devCa: true } }).out, /res\/raw\/golpo_dev_ca\.pem holds a development certificate/);
    assert.match(f.run({}, { 'build-android-open': { devSubject: true } }).out, /development trust: .*development CA subject name/);
  });

  it('a Flutter default icon fails (checked with a stand-in hash set)', () => {
    const f = fixture();
    f.write('app/android/app/build.gradle.kts', '// changed\n');
    f.commit();
    assert.equal(f.run({ SKIP_IOS: '1' }).code, 0);
    const apk = join(f.root, 'app/build/app/outputs/flutter-apk/app-store-debug.apk');
    const icon = createHash('sha256').update('golpo icon, not the Flutter one').digest('hex');
    const r = verifyAndroid({ apk, flavour: 'store', root: f.root, env: { ANDROID_HOME: join(dirname(f.root), 'sdk') }, defaultIcons: new Set([icon]) });
    assert.deepEqual(r.problems, ['res/mipmap-hdpi/ic_launcher.png is the Flutter default icon']);
  });
});

describe('each edition has its own icon (OPN-106)', () => {
  const sdk = (f) => ({ ANDROID_HOME: join(dirname(f.root), 'sdk') });
  const apkOf = (f, name) => join(f.root, `app/build/app/outputs/flutter-apk/${name}`);

  it('the open build refuses the store icon and the store build the open icon; each accepts its own', () => {
    const f = fixture();
    f.write('app/android/app/build.gradle.kts', '// changed\n');
    f.commit();
    assert.equal(f.run({ SKIP_IOS: '1' }).code, 0);
    const store = apkOf(f, 'app-store-debug.apk');
    const open = apkOf(f, 'app-open-debug.apk');
    const picture = spawnSync('unzip', ['-p', store, 'res/mipmap-hdpi/ic_launcher.png'], { maxBuffer: 1 << 24 }).stdout;
    const put = (edition, bytes) => {
      const dir = join(f.root, 'app/android/app/src', edition, 'res/mipmap-hdpi');
      mkdirSync(dir, { recursive: true });
      writeFileSync(join(dir, 'ic_launcher.png'), bytes);
    };
    // the committed store icon is what the fake build put in both APKs: the open build must refuse it
    put('main', picture);
    put('open', Buffer.from('an open icon with a badge'));
    const refused = verifyAndroid({ apk: open, flavour: 'open', root: f.root, env: sdk(f) });
    assert.deepEqual(refused.problems, ["res/mipmap-hdpi/ic_launcher.png is the store edition's icon, not the open edition's"]);
    // the open build that carries the open picture is accepted
    put('main', Buffer.from('a store icon'));
    put('open', picture);
    assert.deepEqual(verifyAndroid({ apk: open, flavour: 'open', root: f.root, env: sdk(f) }).problems, []);
    // and the store build that carries the open picture is refused
    assert.deepEqual(verifyAndroid({ apk: store, flavour: 'store', root: f.root, env: sdk(f) }).problems, ["res/mipmap-hdpi/ic_launcher.png is the open edition's icon, not the store edition's"]);
  });
});

describe('the iPhone build needs Xcode', () => {
  it('without Xcode it says the build could NOT be checked and exits non-zero', () => {
    const f = fixture();
    f.write('app/lib/main.dart', 'void main() { print(5); }\n');
    f.commit();
    const r = f.run({ BUILD_CHECK_XCODEBUILD: join(dirname(f.root), 'no-such-xcodebuild') });
    assert.equal(r.code, 1, r.out);
    assert.match(line(r, 'ios store'), /^FAIL\s+ios store\s+the iOS build could NOT be checked: /);
    assert.deepEqual(f.calls(), ['build-android-store', 'build-android-open', 'guard-flavours', 'flavour-parity']);
  });

  it('SKIP_IOS=1 says it was NOT checked, still builds Android and exits 0', () => {
    const f = fixture();
    f.write('app/lib/main.dart', 'void main() { print(6); }\n');
    f.commit();
    const r = f.run({ SKIP_IOS: '1', BUILD_CHECK_XCODEBUILD: join(dirname(f.root), 'no-such-xcodebuild') });
    assert.equal(r.code, 0, r.out);
    assert.match(line(r, 'ios store'), /^NOT CHECKED\s+ios store\s+SKIP_IOS=1 was given: the iOS build was NOT checked/);
    assert.match(r.out, /PASS, but NOT CHECKED: ios-store/);
    assert.deepEqual(f.calls(), ['build-android-store', 'build-android-open', 'guard-flavours', 'flavour-parity']);
  });

  it('when iOS is not needed, a missing Xcode does not matter', () => {
    const f = fixture();
    f.write('app/android/app/build.gradle.kts', '// changed\n');
    f.commit();
    const r = f.run({ BUILD_CHECK_XCODEBUILD: join(dirname(f.root), 'no-such-xcodebuild') });
    assert.equal(r.code, 0, r.out);
    assert.match(line(r, 'ios store'), /^SKIP.*not needed/);
  });

  it('a script that cannot run on this machine (exit 11) is reported as NOT checked and fails', mac, () => {
    const f = fixture();
    f.write('app/ios/Runner/AppDelegate.swift', '// x\n');
    f.commit();
    const r = f.run({}, { 'build-ios-store': { status: 11 } });
    assert.equal(r.code, 1);
    assert.match(r.out, /the iOS build could NOT be checked on this machine/);
  });
});

describe('what is checked in the iPhone app', () => {
  const build = (fake) => {
    const f = fixture();
    f.write('app/ios/Runner/AppDelegate.swift', '// x\n');
    f.commit();
    return { f, r: f.run({}, { 'build-ios-store': fake }) };
  };
  it('the minimum iOS version, the bundle id and the label are the pinned ones', mac, () => {
    assert.match(build({ minOs: '15.0' }).r.out, /MinimumOSVersion is 15\.0; the pin is 16\.1/);
    assert.match(build({ bundleId: 'me.nafiulis.golpo.open' }).r.out, /bundle id is me\.nafiulis\.golpo\.open; the store flavour's is me\.nafiulis\.golpo/);
    assert.match(build({ label: 'Flutter App' }).r.out, /label is "Flutter App"/);
  });
  it('the downloads extension is accepted absent or present, and checked when present', mac, () => {
    assert.equal(build({}).r.code, 0);
    const ok = build({ extension: 'ok' });
    assert.equal(ok.r.code, 0, ok.r.out);
    assert.match(ok.r.out, /extension Downloads\.appex: me\.nafiulis\.golpo\.Downloads/);
    assert.match(build({ extension: 'wrongId' }).r.out, /PlugIns\/Downloads\.appex: bundle id com\.example\.other is not inside me\.nafiulis\.golpo/);
    assert.match(build({ extension: 'ok', extMinOs: '14.0' }).r.out, /PlugIns\/Downloads\.appex: MinimumOSVersion is 14\.0/);
  });
  it('a Flutter default icon, a development CA and bundled plugins that differ fail', mac, () => {
    const { f, r } = build({});
    assert.equal(r.code, 0, r.out);
    const icon = createHash('sha256').update('golpo icon, not the Flutter one').digest('hex');
    const app = join(f.root, 'app/build/ios/iphonesimulator/Runner.app');
    assert.deepEqual(verifyIos({ app, root: f.root, flavour: 'open', defaultIcons: new Set([icon]) }).problems, ['AppIcon60x60@2x.png is the Flutter default icon']);
    assert.match(verifyIos({ app, root: f.root, flavour: 'store' }).problems[0], /bundle id is me\.nafiulis\.golpo\.open; the store flavour's is me\.nafiulis\.golpo/);
    assert.match(build({ devSubject: true }).r.out, /development trust: Runner\.debug\.dylib: development CA subject name/);
    assert.match(build({ plugins: 'different' }).r.out, /bundled plugins differ/);
    assert.match(build({ plugins: 'openOnly' }).r.out, /the store build holds plugins that only the open edition has: org\.golpo\.open\.golpo/);
  });
});

describe('sizes', () => {
  it('the second run shows the size against the last recorded build; the record stays under the state folder', () => {
    const f = fixture();
    f.write('app/android/app/build.gradle.kts', '// changed\n');
    f.commit();
    assert.match(line(f.run(), 'android store'), /no earlier build recorded/);
    assert.match(line(f.run(), 'android store'), /same size as the last recorded build/);
    // a bigger APK: more plugin bytes
    writeFileSync(join(f.root, 'app/assets/plugins/org.golpo.two.golpo'), 'x'.repeat(3 * 1048576));
    f.commit('bigger plugin');
    assert.match(line(f.run(), 'android store'), /\+[\d.]+ MiB \(\+[\d.]+%\) against the last recorded build/);
    assert.equal(spawnSync('git', ['status', '--porcelain'], { cwd: f.root, encoding: 'utf8' }).stdout.includes('build-check'), false);
  });
});
