// Stand-in APKs and a stand-in Android SDK for the tests of `make release-android-open` (task 2.3): no Gradle, no real
// aapt2. An APK here is a real zip; the fake aapt2, zipalign and apksigner answer from the `fake/` files inside it.
import { chmodSync, copyFileSync, cpSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { delimiter, dirname, join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { BY_NAME_CLASSES, REQUIRED_NATIVE, SHIPPED_ABIS, UNIVERSAL } from '../android-open-check.mjs';
import { APP_KEYS_FILE, NEVER_RELEASED_FILE, OPEN_ONLY_FILE, RELEASE_DIR, STORE_LISTS, TEST_KEYS_FILE, appKeysText } from '../first-party-packages.mjs';

const here = dirname(fileURLToPath(import.meta.url));
export const REAL_ROOT = join(here, '../../..');
export const APP_ID = 'me.nafiulis.golpo.open';
export const COMPONENTS = ['me.nafiulis.golpo.MainActivity', 'me.nafiulis.golpo.ArtworkProvider', 'com.ryanheise.audioservice.AudioService'];
export const CHANNELS = ['me.nafiulis.golpo/cast', 'me.nafiulis.golpo/downloads'];
/** The plugins of a release build while the app holds the TEST ONLY key: none. */
export const NO_PLUGINS = '{"format":"golpo-bundled-plugins","version":1,"plugins":[]}\n';
const DEBUG_SIGNER = 'V2 Signer: certificate DN: C=US, O=Android, CN=Android Debug\nV2 Signer: certificate SHA-256 digest: 1a13f85953096911f077d26af80c5bdeb63590105214ba076603cdfe92c7f28f\n';

const put = (path, text) => {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, text);
};
const program = (path, text) => {
  put(path, text);
  chmodSync(path, 0o755);
};

/** What the release commands read about plugins: an app with the TEST ONLY key, so an empty release bundle, and the fixed rule. */
export function writePluginState(root) {
  const { keyId } = JSON.parse(readFileSync(join(REAL_ROOT, TEST_KEYS_FILE), 'utf8')).keys[0];
  put(join(root, APP_KEYS_FILE), appKeysText(keyId));
  for (const f of [TEST_KEYS_FILE, NEVER_RELEASED_FILE, OPEN_ONLY_FILE]) put(join(root, f), readFileSync(join(REAL_ROOT, f)));
  put(join(root, RELEASE_DIR, 'index.json'), NO_PLUGINS);
  put(join(root, STORE_LISTS[RELEASE_DIR]), `${JSON.stringify(JSON.parse(NO_PLUGINS), null, 2)}\n`);
}

/** A repository root as the checks read it: versions.env, the committed plugins, the Kotlin channel names. */
export function writeRoot(root) {
  put(join(root, 'tools/versions.env'), 'APP_ID=me.nafiulis.golpo\nAPP_ID_OPEN=me.nafiulis.golpo.open\nRELEASES_REPO=example/releases\n');
  writePluginState(root);
  // Play services listing (task 2.4 runs tools/android/check-play-services.sh): the real script and list, a Gradle file declaring the one library.
  for (const f of ['tools/android/check-play-services.sh', 'tools/android/play-services-dependencies.txt']) {
    mkdirSync(dirname(join(root, f)), { recursive: true });
    copyFileSync(join(REAL_ROOT, f), join(root, f));
  }
  put(join(root, 'app/android/app/build.gradle.kts'), 'dependencies {\n    implementation("com.google.android.gms:play-services-cast-framework:22.3.1")\n}\n');
  put(join(root, 'app/android/app/src/main/kotlin/Channels.kt'), CHANNELS.map((c, i) => `const val C${i} = "${c}"\n`).join(''));
}

/**
 * A manifest dump for check-play-services.sh (GOLPO_MANIFEST_DUMP: the script reads this text instead of running aapt on a
 * fake APK). `required` adds a required `uses-library`, `provider` a Play services content provider, `optional` an optional
 * Play services service.
 */
export function writeManifestDump(path, { required = false, provider = false, optional = true } = {}) {
  const attr = (name, v) => `      A: http://schemas.android.com/apk/res/android:${name}(0x01010003)="${v}" (Raw: "${v}")\n`;
  put(path, [
    'N: android=http://schemas.android.com/apk/res/android\n  E: manifest (line=2)\n    E: application (line=5)\n',
    optional ? `      E: service (line=9)\n${attr('name', 'com.google.android.gms.cast.framework.ReconnectionService')}` : '',
    required ? '      E: uses-library (line=12)\n      A: http://schemas.android.com/apk/res/android:name(0x01010003)="com.google.android.gms" (Raw: "com.google.android.gms")\n      A: http://schemas.android.com/apk/res/android:required(0x0101028e)=(type 0x12)0xffffffff\n' : '',
    provider ? `      E: provider (line=15)\n${attr('name', 'com.google.firebase.provider.FirebaseInitProvider')}` : '',
  ].join(''));
  return path;
}

/** A fake build-tools folder. Each tool answers from the fake/ files of the APK it is given (its last argument). */
export function writeSdk(sdk) {
  const dir = join(sdk, 'build-tools/99.0.0');
  const fake = (name) => `unzip -p "\${@: -1}" fake/${name} 2>/dev/null`;
  program(join(dir, 'aapt2'), `#!/usr/bin/env bash
case "$2" in
  badging) ${fake('badging.txt')} ;;
  xmltree) ${fake('xmltree.txt')} ;;
esac
`);
  program(join(dir, 'zipalign'), `#!/usr/bin/env bash\n[[ "$(${fake('aligned')})" == yes ]]\n`);
  program(join(dir, 'apksigner'), `#!/usr/bin/env bash\n${fake('signer.txt')}\nexit "$(${fake('signer-exit')} || echo 0)"\n`);
  return sdk;
}

/**
 * Writes a stand-in APK. Options (all optional): abis (default all), appId, name, code, minSdk, debuggable, label,
 * signer (apksigner output), signerExit, aligned, lose (class names missing from the dex), loseChannel, extraDex (text
 * planted in the dex), kernel (adds kernel_blob.bin), pluginText (changes the list of plugins), plugin (adds a plugin file).
 */
export function writeApk(path, o = {}) {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-fake-apk-'));
  try {
    const abis = o.abis ?? SHIPPED_ABIS;
    put(join(dir, 'AndroidManifest.xml'), '');
    const components = o.components ?? COMPONENTS;
    put(join(dir, 'fake/badging.txt'), [
      `package: name='${o.appId ?? APP_ID}' versionCode='${o.code ?? 101}' versionName='${o.name ?? '0.0.1-rc.1'}' platformBuildVersionName='16'`,
      `minSdkVersion:'${o.minSdk ?? 26}'`,
      `application-label:'${o.label ?? 'Golpo Open'}'`,
      "application-icon-160:'res/1a.png'",
      ...(o.debuggable ? ['application-debuggable'] : []),
      '',
    ].join('\n'));
    put(join(dir, 'fake/xmltree.txt'), components.map((c) => `    E: service (line=1)\n      A: http://schemas.android.com/apk/res/android:name(0x01010003)="${c}" (Raw: "${c}")\n`).join(''));
    put(join(dir, 'fake/aligned'), o.aligned === false ? 'no' : 'yes');
    put(join(dir, 'fake/signer.txt'), o.signer ?? DEBUG_SIGNER);
    put(join(dir, 'fake/signer-exit'), String(o.signerExit ?? 0));
    for (const abi of abis) for (const lib of REQUIRED_NATIVE) put(join(dir, 'lib', abi, lib), `${abi} ${lib}`);
    const lose = new Set(o.lose ?? []);
    const classes = [...new Set([...BY_NAME_CLASSES, ...components])].filter((c) => !lose.has(c));
    const channels = CHANNELS.filter((c) => c !== o.loseChannel);
    put(join(dir, 'classes.dex'), `dex\n035\0${classes.map((c) => `L${c.replaceAll('.', '/')};`).join('\0')}\0${channels.join('\0')}\0${o.extraDex ?? ''}`);
    put(join(dir, 'assets/flutter_assets/assets/plugins/index.json'), o.pluginText ?? NO_PLUGINS);
    if (o.plugin) put(join(dir, 'assets/flutter_assets/assets/plugins', o.plugin), 'a plugin');
    put(join(dir, 'res/1a.png'), 'a launcher icon that is not the Flutter default');
    if (o.kernel) put(join(dir, 'assets/flutter_assets/kernel_blob.bin'), 'kernel');
    mkdirSync(dirname(path), { recursive: true });
    rmSync(path, { force: true });
    const zipped = spawnSync('zip', ['-q', '-r', path, '.'], { cwd: dir, encoding: 'utf8' });
    if (zipped.status !== 0) throw new Error(`zip failed: ${zipped.stderr}`);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
  return path;
}

/** The four files of a good build in `dir` (named as the command names them), with per-file overrides by abi. */
export function writeFour(dir, { name = '0.0.1-rc.1', code = 101, overrides = {}, prefix = 'PLACEHOLDER-DEBUG-SIGNED-' } = {}) {
  const apks = [];
  for (const abi of [UNIVERSAL, ...SHIPPED_ABIS]) {
    const file = join(dir, `${prefix}golpo-open-${name}-${abi}.apk`);
    writeApk(file, { abis: abi === UNIVERSAL ? SHIPPED_ABIS : [abi], name, code, ...(overrides[abi] ?? {}) });
    apks.push({ abi, file });
  }
  return apks;
}

// (the real path: version.mjs finds out whether it is the program by comparing real paths, and macOS's /var is a link)
export const tempDir = (prefix = 'golpo-open-test-') => realpathSync(mkdtempSync(join(tmpdir(), prefix)));

/** A repository the command can run in: the scripts it sources, a stand-in SDK and a fake `flutter` on a PATH folder. */
export function createCommandFixture() {
  const base = tempDir('golpo-release-cmd-');
  const root = join(base, 'repo');
  const bin = join(base, 'bin');
  const sdk = writeSdk(join(base, 'sdk'));
  writeRoot(root);
  for (const f of [
    'tools/release/build-android-open.sh', 'tools/release/android-open-check.mjs', 'tools/release/build-record.mjs', 'tools/release/version.mjs',
    'tools/lib/toolchain.sh', 'tools/lib/flavour.sh', 'tools/android/env.sh', 'tools/build-check/verify.mjs',
    'tools/brand/default-icons.mjs', 'tools/guardrails/no-dev-trust.mjs',
    'tools/audit/zip.mjs', 'tools/release/first-party-packages.mjs', 'tools/android/check-play-services.sh', 'tools/android/play-services-dependencies.txt',
  ]) {
    mkdirSync(dirname(join(root, f)), { recursive: true });
    cpSync(join(REAL_ROOT, f), join(root, f));
  }
  put(join(root, 'tools/versions.env'), 'APP_ID=me.nafiulis.golpo\nAPP_ID_OPEN=me.nafiulis.golpo.open\nRELEASES_REPO=example/releases\n');
  put(join(root, 'app/android/app/build.gradle.kts'), 'dependencies {\n    implementation("com.google.android.gms:play-services-cast-framework:22.3.1")\n}\n');
  mkdirSync(join(root, 'app'), { recursive: true });
  const calls = join(base, 'calls.log');
  writeFileSync(calls, '');
  // fake flutter: logs its arguments and writes the stand-in APK of the target platform it was asked for.
  put(join(base, 'fake-flutter.mjs'), `import { appendFileSync } from 'node:fs';
import { join } from 'node:path';
import { writeApk } from ${JSON.stringify(join(here, 'android-open-fixture.mjs'))};
const args = process.argv.slice(2);
appendFileSync(${JSON.stringify(calls)}, args.join(' ') + '\\n');
const value = (flag) => args[args.indexOf(flag) + 1];
const platforms = value('--target-platform');
if (process.env.FAKE_FAIL_ON && platforms === process.env.FAKE_FAIL_ON) { console.error('Gradle task assembleOpenRelease failed'); process.exit(1); }
if (process.env.FAKE_NO_APK) process.exit(0);
const abis = { 'android-arm64': 'arm64-v8a', 'android-arm': 'armeabi-v7a', 'android-x64': 'x86_64' };
const list = platforms.split(',').map((p) => abis[p]);
const fault = process.env.FAKE_FAULT_ON === platforms ? JSON.parse(process.env.FAKE_FAULT) : {};
writeApk(join(process.cwd(), 'build/app/outputs/flutter-apk/app-open-release.apk'), { abis: list, name: value('--build-name'), code: value('--build-number'), ...fault });
`);
  program(join(bin, 'flutter'), `#!/usr/bin/env bash\nexec ${JSON.stringify(process.execPath)} ${JSON.stringify(join(base, 'fake-flutter.mjs'))} "$@"\n`);
  return { base, root, bin, sdk, calls, out: join(root, 'build/release/android-open'), cleanup: () => rmSync(base, { recursive: true, force: true }) };
}

/** Runs the command's script in a command fixture: { code, out } (stdout and stderr together). */
export function runCommand(f, args, env = {}) {
  const r = spawnSync('bash', [join(f.root, 'tools/release/build-android-open.sh'), ...args], {
    cwd: f.root,
    encoding: 'utf8',
    env: { ...process.env, PATH: `${f.bin}${delimiter}${process.env.PATH}`, ANDROID_HOME: f.sdk, ANDROID_SDK_ROOT: '', GOLPO_IN_CONTAINER: '', GOLPO_MANIFEST_DUMP: writeManifestDump(join(f.base, 'manifest-dump.txt')), ...env },
  });
  return { code: r.status, out: r.stdout + r.stderr };
}
