// release-prepare, step build (task 4.6): the whole step with stand-in build commands in a throwaway repository and a
// throwaway neutral folder. No Flutter, no Gradle, no Xcode. The real run is the one dry run made by hand at the end.
import assert from 'node:assert/strict';
import { chmodSync, existsSync, lstatSync, mkdirSync, readFileSync, readdirSync, realpathSync, symlinkSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { after, describe, it } from 'node:test';
import { BUILD_DIR, MARKER, createBuildStep, expectedFiles, makeRunId, realStages, removeOwnFolder } from '../build-step.mjs';
import { needles } from '../path-scan.mjs';
import { missingComponents } from '../toolchain.mjs';
import { STEPS, runPrepare } from '../prepare.mjs';
import { IDENTITY_NAME, PIN_FILES, parseIdentity } from '../provenance.mjs';
import { zipEntries } from '../ipa-zip.mjs';
import { createBuildRepo, readLog, standInStages, TOOLS } from './build-step-fixture.mjs';
import { createHash } from 'node:crypto';

const repos = [];
after(() => repos.forEach((r) => r.cleanup()));
const repo = (opts) => {
  const r = createBuildRepo(opts);
  repos.push(r);
  r.log = join(r.base, 'stages.log');
  r.out = join(r.root, 'build', 'release', '1.4.0');
  return r;
};

async function build(r, { tag = 'v1.4.0', dryRun = false, stages, tools = TOOLS, scanNeedles = [], random = '1a2b3c4d', missing = [] } = {}) {
  let text = '';
  const step = createBuildStep({ buildDir: r.buildDir, stages: stages ?? standInStages({ log: r.log }), readTools: () => tools, checkComponents: () => missing, now: () => new Date('2027-01-15T09:30:00Z'), random, scanNeedles });
  const result = await runPrepare({ root: r.root, tag, dryRun, io: { write: (t) => { text += t; } }, steps: [step] });
  return { ...result, text };
}
const stagesRan = (r) => readLog(r.log).map((l) => l.split(' ')[0]);

describe('the build step', () => {
  it('is the third step of the command, after notes and verify', () => {
    assert.deepEqual(STEPS.map((s) => s.id), ['notes', 'verify', 'build', 'plan']);
    assert.equal(BUILD_DIR, '/Users/Shared/golpo-build');
  });

  it('builds the four groups in a clean copy of the tag, writes the identity, deletes the folder and the copy has no uncommitted file', async () => {
    const r = repo();
    const result = await build(r);
    assert.equal(result.ok, true, result.text);
    assert.deepEqual(stagesRan(r), ['packages', 'android-store', 'android-open', 'ios-store', 'ios-open']);
    // the stages ran in the neutral folder, with its path as PWD, never in the checkout
    for (const line of readLog(r.log).filter((l) => l.includes('cwd='))) {
      assert.ok(line.includes(`cwd=${realpathSync(r.base)}/golpo-build `), line);
      assert.ok(line.includes(`PWD=${r.buildDir} `), line);
      assert.ok(line.endsWith(`PUB_CACHE=${r.buildDir}/.pub-cache`), line);
    }
    assert.equal(existsSync(r.buildDir), false, 'the folder is gone');
    for (const [group, files] of Object.entries(expectedFiles('1.4.0'))) for (const f of files) assert.ok(existsSync(join(r.out, group, f)), `${group}/${f}`);
    assert.deepEqual(readdirSync(r.out).sort(), ['BUILD-IDENTITY.json', 'android-open', 'android-store', 'ios-open', 'ios-store']);
    assert.equal(existsSync(join(r.out, 'android-open', 'uncommitted-secret.txt')), false);
    const identity = parseIdentity(readFileSync(join(r.out, IDENTITY_NAME), 'utf8'));
    assert.equal(identity.tag, 'v1.4.0');
    assert.equal(identity.commit, r.commit);
    assert.equal(identity.run, '20270115T093000Z-1a2b3c4d');
    assert.deepEqual(identity.toolchain, TOOLS);
    for (const file of PIN_FILES) assert.equal(identity.pinFiles[file], createHash('sha256').update(readFileSync(join(r.root, file))).digest('hex'), file);
    assert.match(result.text, /searching the inside of every artefact/);
    assert.match(result.text, /done in \d+ s/);
  });

  it('is the real default: no tag is created in the checkout, and the uncommitted file never reaches the copy', async () => {
    const r = repo();
    const before = r.git('tag');
    const seen = join(r.base, 'seen.txt');
    const stages = standInStages({ log: r.log, extra: { 'android-store': `require('node:fs').writeFileSync(${JSON.stringify(seen)}, String(require('node:fs').existsSync('uncommitted-secret.txt')))` } });
    const result = await build(r, { stages });
    assert.equal(result.ok, true, result.text);
    assert.equal(readFileSync(seen, 'utf8'), 'false');
    assert.equal(r.git('tag'), before);
  });

  it('refuses when the folder exists, touches nothing in it and builds nothing', async () => {
    const r = repo();
    mkdirSync(r.buildDir);
    writeFileSync(join(r.buildDir, 'precious.txt'), 'owner data');
    const result = await build(r);
    assert.equal(result.ok, false);
    assert.equal(result.step, 'build');
    assert.match(result.sentence, /exists already, and this run did not make it, so it is left alone and nothing was built/);
    assert.equal(readFileSync(join(r.buildDir, 'precious.txt'), 'utf8'), 'owner data');
    assert.deepEqual(readdirSync(r.buildDir), ['precious.txt']);
    assert.deepEqual(stagesRan(r), []);
    assert.equal(existsSync(r.out), false);
  });

  it('refuses a link in place of the folder and leaves what it points to alone', async () => {
    const r = repo();
    const target = join(r.base, 'target');
    mkdirSync(target);
    writeFileSync(join(target, 'keep.txt'), 'x');
    symlinkSync(target, r.buildDir);
    const result = await build(r);
    assert.equal(result.ok, false);
    assert.deepEqual(readdirSync(target), ['keep.txt']);
    assert.equal(lstatSync(r.buildDir).isSymbolicLink(), true);
  });

  for (const failing of ['packages', 'android-store', 'android-open', 'ios-store', 'ios-open']) {
    it(`a failing stage (${failing}) stops the run, runs nothing after it, leaves no result and deletes the folder`, async () => {
      const r = repo();
      const stages = failing === 'packages'
        ? () => [{ id: 'packages', title: 't', command: process.execPath, args: ['-e', 'process.exit(3)'] }]
        : standInStages({ log: r.log, fail: failing });
      const result = await build(r, { stages });
      assert.equal(result.ok, false);
      assert.match(result.sentence, new RegExp(`the stage ${failing} .* failed with exit code (1|3)`));
      assert.match(result.text, /No build result of this run is left\./);
      const order = ['packages', 'android-store', 'android-open', 'ios-store', 'ios-open'];
      if (failing !== 'packages') assert.deepEqual(stagesRan(r), order.slice(0, order.indexOf(failing) + 1));
      assert.equal(existsSync(r.buildDir), false);
      assert.equal(existsSync(r.out), false);
    });
  }

  it('stops before any build when an installed tool differs from its pin, and names it', async () => {
    for (const [tool, value] of [['flutter', '3.49.0'], ['node', '22.1.0'], ['jdk', '21.0.1'], ['androidBuildTools', '37.0.0'], ['dart', null], ['xcode', null]]) {
      const r = repo();
      const result = await build(r, { tools: { ...TOOLS, [tool]: value } });
      assert.equal(result.ok, false, tool);
      assert.match(result.sentence, /an installed tool differs from its pin/);
      assert.ok(result.sentence.includes(tool), result.sentence);
      assert.deepEqual(stagesRan(r), []);
      assert.equal(existsSync(r.buildDir), false);
    }
  });

  it('stops before any build when a component the build needs is missing', async () => {
    const r = repo();
    const result = await build(r, { missing: ['the Android cmdline-tools (apkanalyzer) are not installed'] });
    assert.equal(result.ok, false);
    assert.match(result.sentence, /a tool the build needs is missing: the Android cmdline-tools/);
    assert.deepEqual(stagesRan(r), []);
    assert.equal(existsSync(r.buildDir), false);
  });

  it('accepts a JDK of the pinned major version and any Xcode (it has no pin)', async () => {
    const r = repo();
    const result = await build(r, { tools: { ...TOOLS, jdk: '17.0.13', xcode: '99.1' } });
    assert.equal(result.ok, true, result.text);
  });

  it('stops when a stage dirties the source, so the result is not the tagged commit alone', async () => {
    const r = repo();
    const result = await build(r, { stages: standInStages({ log: r.log, dirty: 'ios-open' }) });
    assert.equal(result.ok, false);
    assert.match(result.sentence, /not the tagged commit|not clean|not the tagged/);
    assert.equal(existsSync(r.out), false);
    assert.equal(existsSync(r.buildDir), false);
  });

  it('stops when an artefact is missing', async () => {
    const r = repo();
    const stages = standInStages({ log: r.log, extra: { 'ios-open': "require('node:fs').rmSync('build/release/ios-open/golpo-open-1.4.0.ipa')" } });
    const result = await build(r, { stages });
    assert.equal(result.ok, false);
    assert.match(result.sentence, /left no ios-open\/golpo-open-1\.4\.0\.ipa/);
  });

  it('finds the user name inside a compressed archive within an archive, stops and removes the result', async () => {
    const r = repo();
    const secret = '/Users/jdoe/Code/golpo/app/lib/main.dart';
    const inner = zipEntries([{ path: 'lib/arm64-v8a/libapp.so', mode: 0o100644, data: Buffer.from(secret.repeat(10)) }]);
    const apk = zipEntries([{ path: 'base/inner.zip', mode: 0o100644, data: inner }]);
    const hex = apk.toString('hex');
    const stages = standInStages({ log: r.log, extra: { 'android-open': `require('node:fs').writeFileSync('build/release/android-open/PLACEHOLDER-DEBUG-SIGNED-golpo-open-1.4.0-universal.apk', Buffer.from('${hex}', 'hex'))` } });
    const result = await build(r, { stages, scanNeedles: needles({ user: 'jdoe', home: '/Users/jdoe', roots: [] }) });
    assert.equal(result.ok, false);
    assert.match(result.sentence, /an artefact holds the user name "jdoe"/);
    assert.match(result.sentence, /PLACEHOLDER-DEBUG-SIGNED-golpo-open-1\.4\.0-universal\.apk!base\/inner\.zip!lib\/arm64-v8a\/libapp\.so/);
    assert.equal(existsSync(r.out), false);
    assert.equal(existsSync(r.buildDir), false);
  });

  it('a real run without the tag stops; a dry run without it builds HEAD', async () => {
    const r = repo({ tagIt: false });
    const real = await build(r);
    assert.equal(real.ok, false);
    assert.match(real.sentence, /has no tag v1\.4\.0/);
    assert.deepEqual(stagesRan(r), []);
    const dry = await build(r, { dryRun: true });
    assert.equal(dry.ok, true, dry.text);
    assert.equal(JSON.parse(readFileSync(join(r.out, IDENTITY_NAME), 'utf8')).commit, r.commit);
  });

  it('an interrupt stops the running command, deletes the folder and leaves no result', async () => {
    const r = repo();
    const result = await build(r, { stages: standInStages({ log: r.log, interrupt: 'android-open' }) });
    assert.equal(result.ok, false);
    assert.match(result.sentence, /interrupted/);
    assert.deepEqual(stagesRan(r), ['packages', 'android-store', 'android-open']);
    assert.equal(existsSync(r.buildDir), false);
    assert.equal(existsSync(r.out), false);
  });

  it('removes the result of an older run before it starts, so a failure cannot leave an old one', async () => {
    const r = repo();
    mkdirSync(r.out, { recursive: true });
    writeFileSync(join(r.out, 'old.txt'), 'old');
    const result = await build(r, { stages: standInStages({ log: r.log, fail: 'android-store' }) });
    assert.equal(result.ok, false);
    assert.equal(existsSync(r.out), false);
  });
});

describe('deleting the folder', () => {
  const folder = (name) => {
    const r = repo();
    const dir = join(r.base, name);
    mkdirSync(dir);
    return { r, dir };
  };
  it('deletes a folder that holds the marker of this run, with its contents', () => {
    const { dir } = folder('mine');
    mkdirSync(join(dir, 'deep/er'), { recursive: true });
    writeFileSync(join(dir, MARKER), 'run-1\n');
    writeFileSync(join(dir, 'deep/er/f'), 'x');
    assert.equal(removeOwnFolder(dir, 'run-1'), null);
    assert.equal(existsSync(dir), false);
  });
  it('leaves a folder with another run\'s marker, with no marker, or that is a link', () => {
    const other = folder('other');
    writeFileSync(join(other.dir, MARKER), 'run-2\n');
    assert.match(removeOwnFolder(other.dir, 'run-1'), /marker of another run/);
    assert.equal(existsSync(join(other.dir, MARKER)), true);
    const none = folder('none');
    writeFileSync(join(none.dir, 'data.txt'), 'x');
    assert.equal(removeOwnFolder(none.dir, 'run-1'), null); // nothing marks it as ours: nothing happens
    assert.equal(existsSync(join(none.dir, 'data.txt')), true);
    const real = folder('real');
    writeFileSync(join(real.dir, MARKER), 'run-1\n');
    const link = join(real.r.base, 'link');
    symlinkSync(real.dir, link);
    assert.match(removeOwnFolder(link, 'run-1'), /not a plain folder/);
    assert.equal(existsSync(join(real.dir, MARKER)), true);
  });
  it('deletes a folder with read-only parts', () => {
    const { dir } = folder('readonly');
    writeFileSync(join(dir, MARKER), 'run-1\n');
    mkdirSync(join(dir, 'ro'));
    writeFileSync(join(dir, 'ro/f'), 'x');
    chmodSync(join(dir, 'ro'), 0o555);
    assert.equal(removeOwnFolder(dir, 'run-1'), null);
    assert.equal(existsSync(dir), false);
  });
  it('makes a run id of the format the provenance reads', () => {
    assert.match(makeRunId(), /^\d{8}T\d{6}Z-[0-9a-f]{8}$/);
    assert.equal(makeRunId(new Date('2027-01-15T09:30:00.123Z'), 'abcdef01'), '20270115T093000Z-abcdef01');
  });
});

describe('the components check', () => {
  it('wants apkanalyzer in a cmdline-tools folder of the SDK', () => {
    const present = new Set(['/sdk', '/sdk/cmdline-tools', '/sdk/cmdline-tools/latest/bin/apkanalyzer']);
    const exists = (p) => present.has(p);
    const env = { ANDROID_HOME: '/sdk' };
    assert.deepEqual(missingComponents({ env, exists, list: () => ['latest'] }), []);
    present.delete('/sdk/cmdline-tools/latest/bin/apkanalyzer');
    assert.equal(missingComponents({ env, exists, list: () => ['latest'] }).length, 1);
    assert.match(missingComponents({ env: {}, exists: () => false })[0], /sdkmanager "cmdline-tools;latest"/);
  });
});

describe('the real stages', () => {
  const stages = realStages({ tag: 'v1.4.0', usesFvm: true, copy: '/Users/Shared/golpo-build', flutterVersion: '3.50.2', home: '/Users/jdoe', env: {} });
  it('are the builds in order, started with argument lists', () => {
    assert.deepEqual(stages.map((s) => s.id), ['packages', 'android-store', 'android-open', 'neutral-sdk', 'neutral-sdk-copy', 'ios-store', 'ios-open']);
    assert.deepEqual(stages[0].args, ['flutter', 'pub', 'get', '--enforce-lockfile']);
    assert.deepEqual(stages.find((s) => s.id === 'ios-store').args, ['tools/release/build-store.sh', 'archive', 'v1.4.0']);
    assert.ok(stages.every((s) => typeof s.command === 'string' && Array.isArray(s.args)));
  });
  it('give only the store archive a home and a Flutter SDK inside the neutral folder, with the slow caches pointed back', () => {
    assert.deepEqual(stages.filter((s) => s.env).map((s) => s.id), ['ios-store']);
    assert.deepEqual(stages.find((s) => s.id === 'ios-store').env, {
      HOME: '/Users/Shared/golpo-build/.home', CFFIXED_USER_HOME: '/Users/Shared/golpo-build/.home', FVM_CACHE_PATH: '/Users/Shared/golpo-build/.fvm-cache',
      CP_HOME_DIR: '/Users/jdoe/.cocoapods', CP_CACHE_DIR: '/Users/jdoe/Library/Caches/CocoaPods',
    });
    assert.deepEqual(stages.find((s) => s.id === 'neutral-sdk-copy').args, ['-c', '-R', '/Users/jdoe/fvm/versions/3.50.2', '/Users/Shared/golpo-build/.fvm-cache/versions/3.50.2']);
  });
});
