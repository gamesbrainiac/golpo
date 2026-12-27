// Which paths need which build (make build-check, bootstrap-foundation 7.4), and the guard that keeps the list honest.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { dirname, join } from 'node:path';
import { describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';
import { classifyPath, decide } from '../classify.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const effect = (p) => {
  const c = classifyPath(p);
  return `${c.android ? 'android' : ''}${c.android && c.ios ? '+' : ''}${c.ios ? 'ios' : ''}` || 'none';
};

describe('which paths trigger which build', () => {
  const cases = [
    ['app/lib/main.dart', 'android+ios'],
    ['app/assets/plugins/org.golpo.librivox.golpo', 'android+ios'],
    ['app/assets/fonts/Inter.ttf', 'android+ios'],
    ['app/pubspec.yaml', 'android+ios'],
    ['pubspec.lock', 'android+ios'],
    ['pubspec.yaml', 'android+ios'],
    ['packages/golpo_core/lib/src/x.dart', 'android+ios'],
    ['packages/golpo_engine_hook/hook/build.dart', 'android+ios'],
    ['tools/versions.env', 'android+ios'],
    ['tools/lib/flavour.sh', 'android+ios'],
    ['tools/bundle-plugins.sh', 'android+ios'],
    ['tools/quickjs/build.sh', 'android+ios'],
    ['Makefile', 'android+ios'],
    ['.fvmrc', 'android+ios'],
    ['app/ios/Runner/AppDelegate.swift', 'ios'],
    ['app/ios/Runner.xcodeproj/project.pbxproj', 'ios'],
    ['tools/ios/build.sh', 'ios'],
    ['app/android/app/build.gradle.kts', 'android'],
    ['app/android/app/src/main/kotlin/A.kt', 'android'],
    ['tools/android/build.sh', 'android'],
    ['docs/ci.md', 'none'],
    ['README.md', 'none'],
    ['CHANGELOG.md', 'none'],
    ['openspec/changes/x/tasks.md', 'none'],
    ['features/quality-gates/build-verification.feature', 'none'],
    ['golpo.board.md', 'none'],
    ['.github/workflows/ci.yml', 'none'],
    ['plugins/org.golpo.librivox/src/index.ts', 'none'],
    ['packages/plugin_sdk/src/index.ts', 'none'],
    ['packages/golpo_core/test/a_test.dart', 'none'],
    ['packages/golpo_core/README.md', 'none'],
    ['app/test/a_test.dart', 'none'],
    ['app/integration_test/e2e/main.dart', 'none'],
    ['app/android/app/src/test/kotlin/ATest.kt', 'none'],
    ['app/ios/RunnerTests/TransferRules/run.sh', 'none'],
    ['tools/audit/audit.mjs', 'none'],
    ['tools/ios/test/build_ios_test.sh', 'none'],
    ['tools/build-check/run.mjs', 'none'],
    ['tools/test.sh', 'none'],
    ['tools/e2e-android/run.mjs', 'none'],
  ];
  for (const [path, want] of cases) {
    it(`${path} needs ${want}`, () => assert.equal(effect(path), want));
  }

  it('a path nobody classified is built for both, and is reported as unclassified', () => {
    assert.equal(effect('brand-new-folder/file.txt'), 'android+ios');
    assert.equal(classifyPath('brand-new-folder/file.txt').rule, null);
    assert.deepEqual(decide(['brand-new-folder/file.txt']).unclassified, ['brand-new-folder/file.txt']);
    assert.equal(effect('tools/brand-new-tool/run.sh'), 'android+ios');
  });

  it('decide() lists the paths behind each build and the ones that need none', () => {
    const d = decide(['docs/a.md', 'app/ios/Runner/x.swift', 'app/android/app/build.gradle.kts', 'app/lib/main.dart']);
    assert.deepEqual(d.android, ['app/android/app/build.gradle.kts', 'app/lib/main.dart']);
    assert.deepEqual(d.ios, ['app/ios/Runner/x.swift', 'app/lib/main.dart']);
    assert.deepEqual(d.none, ['docs/a.md']);
    assert.deepEqual(decide(['docs/a.md', 'tools/test.sh']), { android: [], ios: [], none: ['docs/a.md', 'tools/test.sh'], unclassified: [] });
  });
});

describe('the list is complete', () => {
  const files = spawnSync('git', ['ls-files', '-co', '--exclude-standard', '-z'], { cwd: root, encoding: 'utf8', maxBuffer: 1 << 28 }).stdout.split('\0').filter(Boolean);
  // a rule decides a top-level entry when its first file is covered; an entry whose files are split over rules (app, tools, packages) is checked per sub-entry
  const entries = (prefix, depth) => [...new Set(files.filter((f) => f.startsWith(prefix)).map((f) => f.split('/').slice(0, depth).join('/')))].filter((e) => e.split('/').length === depth);
  const unclassified = (paths) => paths.filter((p) => files.filter((f) => f === p || f.startsWith(`${p}/`)).some((f) => classifyPath(f).rule === null));

  it('every top-level folder and file of the repository has a rule', () => {
    assert.deepEqual(unclassified(entries('', 1)), [], 'classify it in tools/build-check/classify.mjs: does a change there reach the Android or the iPhone app?');
  });
  it('every folder and file of app/ has a rule', () => {
    assert.deepEqual(unclassified(entries('app/', 2)), []);
  });
  it('every folder and file of tools/ has a rule', () => {
    assert.deepEqual(unclassified(entries('tools/', 2)), [], 'a new tool is listed as safe to skip in classify.mjs only when it cannot change a build');
  });
  it('every package and plugin has a rule', () => {
    assert.deepEqual(unclassified([...entries('packages/', 2), ...entries('plugins/', 2)]), []);
  });
});
