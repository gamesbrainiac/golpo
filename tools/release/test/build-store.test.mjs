// tools/release/build-store.sh against a fake flutter: each finished store file, the AAB and the archive, goes through the
// scan for development trust, and a finding leaves no result. No real build; those are made by `make release-prepare`.
import assert from 'node:assert/strict';
import { cpSync, existsSync, mkdirSync, readdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { after, describe, it } from 'node:test';
import { DEV_CA_SUBJECT, DEV_HOSTS_MARKER, DEV_MOCK_STORE_HOST } from '../../guardrails/no-dev-trust.mjs';
import { createIpaCommandFixture, REAL_ROOT } from './make-ipa-fixture.mjs';

const f = createIpaCommandFixture();
after(() => f.cleanup());
mkdirSync(join(f.root, 'tools/android'), { recursive: true });
cpSync(join(REAL_ROOT, 'tools/android/env.sh'), join(f.root, 'tools/android/env.sh'));
// A fake flutter that writes the output of `build appbundle` or `build ipa`, with PLANT inside its compiled code.
writeFileSync(join(f.base, 'fake-flutter.mjs'), `import { mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { dirname, join } from 'node:path';
const put = (path, data) => { mkdirSync(dirname(path), { recursive: true }); writeFileSync(path, data); };
const code = 'compiled code ' + (process.env.PLANT ?? '');
const plugins = (dir) => {
  put(join(dir, 'flutter_assets/assets/plugins/index.json'), readFileSync('store_plugins/release.json'));
  if (process.env.PLANT_PLUGIN) put(join(dir, 'flutter_assets/assets/plugins', process.env.PLANT_PLUGIN), 'a plugin');
};
if (process.argv[3] === 'appbundle') {
  put('stage/base/lib/arm64-v8a/libapp.so', process.env.NO_CODE ? 'x' : code);
  if (process.env.NO_CODE) rmSync('stage/base/lib', { recursive: true });
  put('stage/base/manifest/AndroidManifest.xml', 'manifest');
  rmSync('stage/base/assets', { recursive: true, force: true });
  plugins('stage/base/assets');
  put('stage/base/resources.pb', process.env.PLANT_RESOURCE ?? 'resources');
  const out = join(process.cwd(), 'build/app/outputs/bundle/storeRelease/app-store-release.aab');
  mkdirSync(dirname(out), { recursive: true });
  process.exit(spawnSync('zip', ['-q', '-r', '-X', out, '.'], { cwd: 'stage' }).status);
}
const archive = 'build/ios/archive/Runner.xcarchive';
put(join(archive, 'Info.plist'), '<plist/>');
put(join(archive, 'Products/Applications/Runner.app/Frameworks/App.framework/App'), code);
plugins(join(archive, 'Products/Applications/Runner.app/Frameworks/App.framework'));
`);

const KINDS = { aab: ['android-store', 'golpo-store-1.4.0.aab'], archive: ['ios-store', 'golpo-store-1.4.0.xcarchive'] };
function build(kind, env = {}) {
  const r = spawnSync('bash', [join(f.root, 'tools/release/build-store.sh'), kind, 'v1.4.0'], {
    cwd: f.root,
    encoding: 'utf8',
    env: { ...process.env, PATH: `${f.bin}:${process.env.PATH}`, ANDROID_HOME: f.base, GOLPO_IN_CONTAINER: '', FAKE_UNAME: 'Darwin', ...env },
  });
  const out = join(f.root, 'build/release', KINDS[kind][0]);
  return { code: r.status, out: r.stdout + r.stderr, files: existsSync(out) ? readdirSync(out) : [] };
}

for (const kind of Object.keys(KINDS)) {
  describe(`build-store.sh ${kind}`, () => {
    it('a clean build is scanned and kept', () => {
      const r = build(kind);
      assert.equal(r.code, 0, r.out);
      assert.match(r.out, new RegExp(`no-dev-trust: ok .*${KINDS[kind][1].replaceAll('.', '\\.')} `));
      assert.deepEqual(r.files, [KINDS[kind][1]]);
    });
    it('Audnexus in it: the build fails and leaves nothing', () => {
      const r = build(kind, { PLANT_PLUGIN: 'org.golpo.audnexus.golpo' });
      assert.equal(r.code, 1, r.out);
      assert.match(r.out, /org\.golpo\.audnexus\.golpo is in the store build, and only the open edition has it/);
      assert.match(r.out, /does not hold the plugins of a store build/);
      assert.deepEqual(r.files, []);
    });
    for (const marker of [DEV_HOSTS_MARKER, DEV_MOCK_STORE_HOST, DEV_CA_SUBJECT]) {
      it(`"${marker}" in it: the build fails and leaves nothing`, () => {
        const r = build(kind, { PLANT: marker });
        assert.equal(r.code, 1, r.out);
        assert.match(r.out, /no-dev-trust: FAIL .*libapp\.so|no-dev-trust: FAIL .*App\.framework\/App/);
        assert.match(r.out, /holds development trust/);
        assert.deepEqual(r.files, []);
      });
    }
  });
}

it('an AAB without compiled code cannot be checked, so it fails', () => {
  const r = build('aab', { NO_CODE: '1' });
  assert.equal(r.code, 1, r.out);
  assert.deepEqual(r.files, []);
});

it("an AAB's resource table counts as resources", () => {
  const r = build('aab', { PLANT_RESOURCE: 'network_security_config_no_dev_ca' });
  assert.equal(r.code, 1, r.out);
  assert.match(r.out, /resources\.pb: .*\[nsc-debug-resource\]/);
});
