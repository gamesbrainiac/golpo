// A fixture repository for the build-check tests and scenarios: a tiny Golpo-shaped tree with a base commit on `main` and a
// pretend `make`, `aapt2` and `xcodebuild`. Nothing here builds anything.
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { OPEN_ONLY_FILE, writeStoreLists } from '../../release/first-party-packages.mjs';

const here = dirname(fileURLToPath(import.meta.url));
export const RUN = join(here, '../run.mjs');

export const VERSIONS = `FLUTTER_VERSION=3.50.2
IOS_MIN_VERSION=16.1
APP_ID=me.nafiulis.golpo
APP_ID_OPEN=me.nafiulis.golpo.open
APK_DEBUG_PATH_STORE=app/build/app/outputs/flutter-apk/app-store-debug.apk
APK_DEBUG_PATH_OPEN=app/build/app/outputs/flutter-apk/app-open-debug.apk
IOS_SIM_APP_PATH=app/build/ios/iphonesimulator/Runner.app
`;

export const git = (cwd, ...args) => {
  const r = spawnSync('git', ['-c', 'user.name=t', '-c', 'user.email=t@example.com', '-c', 'commit.gpgsign=false', ...args], { cwd, encoding: 'utf8' });
  if (r.status !== 0) throw new Error(`git ${args.join(' ')}: ${r.stderr}`);
  return r.stdout;
};

const program = (path, text) => {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, text);
  chmodSync(path, 0o755);
};

/** A fixture: { root, tools, write(rel, text), commit(msg), run(env), calls(), cleanup() }. HEAD is a commit after `main`. */
export function createFixture() {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-build-check-'));
  const root = join(dir, 'repo');
  const tools = join(dir, 'tools');
  const state = join(dir, 'state');
  mkdirSync(root);
  mkdirSync(state);
  writeFileSync(join(state, 'calls'), '');
  const write = (rel, text) => {
    mkdirSync(dirname(join(root, rel)), { recursive: true });
    writeFileSync(join(root, rel), text);
  };
  write('tools/versions.env', VERSIONS);
  // org.golpo.open is the one plugin that only the open edition has
  write('app/assets/plugins/index.json', `${JSON.stringify({ plugins: ['one', 'open', 'two'].map((n) => ({ id: `org.golpo.${n}` })) }, null, 2)}\n`);
  write('app/assets/plugins/org.golpo.open.golpo', 'plugin open');
  write('app/release_plugins/index.json', '{"plugins":[]}\n');
  write(OPEN_ONLY_FILE, "const openEditionOnlyPluginIds = <String>{'org.golpo.open'};\n");
  write('app/assets/plugins/org.golpo.one.golpo', 'plugin one');
  write('app/assets/plugins/org.golpo.two.golpo', 'plugin two');
  write('app/lib/main.dart', 'void main() {}\n');
  write('app/ios/Runner/AppDelegate.swift', '// ios\n');
  write('app/android/app/build.gradle.kts', '// android\n');
  write('docs/ci.md', '# CI\n');
  write('tools/android/build.sh', '#!/bin/sh\n');
  write('tools/ios/build.sh', '#!/bin/sh\n');
  write('plugins/org.golpo.one/src/index.ts', '// one\n');
  writeStoreLists(root);
  git(root, 'init', '-q', '-b', 'main');
  git(root, 'add', '-A');
  git(root, 'commit', '-q', '-m', 'base');
  git(root, 'checkout', '-q', '-b', 'change');

  const sdk = join(dir, 'sdk');
  program(join(sdk, 'build-tools/36.0.0/aapt2'), '#!/bin/sh\nunzip -p "$3" AndroidManifest.xml\n');
  program(join(tools, 'make'), `#!/bin/sh\nexec "${process.execPath}" "${join(here, 'fake-make.mjs')}" "$@"\n`);
  program(join(tools, 'xcodebuild'), '#!/bin/sh\nexit 0\n');

  return {
    root,
    state,
    write,
    commit(message = 'change') {
      git(root, 'add', '-A');
      git(root, 'commit', '-q', '-m', message);
    },
    /** Runs `make build-check` logic against the fixture. `fake` says how each pretend build behaves. */
    run(env = {}, fake = {}) {
      const base = { ...process.env };
      for (const k of ['BASE', 'ALL', 'SKIP_IOS', 'BUILD_CHECK_ROOT', 'ANDROID_HOME', 'ANDROID_SDK_ROOT']) delete base[k];
      const r = spawnSync(process.execPath, [RUN], {
        encoding: 'utf8',
        env: {
          ...base,
          BASE: 'main',
          BUILD_CHECK_ROOT: root,
          BUILD_CHECK_MAKE: join(tools, 'make'),
          BUILD_CHECK_XCODEBUILD: join(tools, 'xcodebuild'),
          BUILD_CHECK_STATE: join(dir, 'build-check'),
          ANDROID_HOME: sdk,
          FAKE_STATE: state,
          FAKE: JSON.stringify(fake),
          ...env,
        },
      });
      const out = (r.stdout ?? '') + (r.stderr ?? '');
      return { code: r.status ?? -1, out, lines: out.split('\n') };
    },
    calls: () => readFileSync(join(state, 'calls'), 'utf8').split('\n').filter(Boolean),
    cleanup: () => rmSync(dir, { recursive: true, force: true }),
  };
}
