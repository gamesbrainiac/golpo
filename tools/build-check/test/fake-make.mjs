// A stand-in for `make <target>` in the build-check tests: writes a pretend artefact for the target into the working
// directory (the fixture repository) and exits with the status the test asked for. No Flutter, Gradle or Xcode.
// FAKE is JSON: { "<target>": { status, noArtefact, id, label, plugins: "same"|"different"|"missing"|"extra"|"openOnly",
// devCa, devSubject, minOs, label, extMinOs, bundleId, extension: false|"ok"|"wrongId" } }. FAKE_STATE/calls gets one line per call.
import { appendFileSync, copyFileSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { spawnSync } from 'node:child_process';

const target = process.argv[2];
const cwd = process.cwd();
const spec = JSON.parse(process.env.FAKE || '{}')[target] ?? {};
if (process.env.FAKE_STATE) appendFileSync(join(process.env.FAKE_STATE, 'calls'), `${target}\n`);
console.log(`pretend build of ${target}`);
if (spec.status) {
  console.error(`pretend failure of ${target}: Execution failed for task ':app:compileFlavourDebug'`);
  process.exit(spec.status);
}
if (spec.noArtefact) process.exit(0);

const versions = Object.fromEntries(
  readFileSync(join(cwd, 'tools/versions.env'), 'utf8').split('\n').map((l) => l.match(/^([A-Z0-9_]+)=(.*)$/)).filter(Boolean).map((m) => [m[1], m[2]]),
);
const plugins = join(cwd, 'app/assets/plugins');
const copyPlugins = (dest) => {
  mkdirSync(dest, { recursive: true });
  // as the real builds do: a store build has its own list, and no package that only the open edition has
  const store = !target.endsWith('-open');
  const list = join(cwd, 'app/store_plugins/development.json');
  const listed = JSON.parse(readFileSync(list, 'utf8')).plugins.map((p) => `${p.id}.golpo`);
  const names = readdirSync(plugins).filter((n) => !store || spec.plugins === 'openOnly' || n === 'index.json' || listed.includes(n)).sort();
  names.forEach((n, i) => {
    if (spec.plugins === 'missing' && i === 0) return;
    if (spec.plugins === 'different' && i === 0) writeFileSync(join(dest, n), 'tampered');
    else copyFileSync(store && n === 'index.json' ? list : join(plugins, n), join(dest, n));
  });
  if (spec.plugins === 'extra') writeFileSync(join(dest, 'org.example.stray.golpo'), 'stray');
};
const icon = () => Buffer.from('golpo icon, not the Flutter one');

if (target.startsWith('build-android-')) {
  const flavour = target.slice('build-android-'.length);
  const apk = join(cwd, flavour === 'open' ? versions.APK_DEBUG_PATH_OPEN : versions.APK_DEBUG_PATH_STORE);
  const dir = mkdtempSync(join(tmpdir(), 'fake-apk-'));
  const id = spec.id ?? (flavour === 'open' ? versions.APP_ID_OPEN : versions.APP_ID);
  const label = spec.label ?? (flavour === 'open' ? 'Golpo Open' : 'Golpo');
  writeFileSync(join(dir, 'AndroidManifest.xml'), `package: name='${id}' versionCode='1'\napplication-label:'${label}'\n`);
  writeFileSync(join(dir, 'classes.dex'), spec.devSubject ? 'dex Golpo Development CA dex' : 'dex');
  mkdirSync(join(dir, 'res/mipmap-hdpi'), { recursive: true });
  writeFileSync(join(dir, 'res/mipmap-hdpi/ic_launcher.png'), icon());
  mkdirSync(join(dir, 'res/raw'), { recursive: true });
  writeFileSync(join(dir, 'res/raw/golpo_dev_ca.pem'), spec.devCa ? '-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n' : '');
  copyPlugins(join(dir, 'assets/flutter_assets/assets/plugins'));
  mkdirSync(dirname(apk), { recursive: true });
  rmSync(apk, { force: true });
  const z = spawnSync('zip', ['-q', '-r', '-X', apk, '.'], { cwd: dir, encoding: 'utf8' });
  rmSync(dir, { recursive: true, force: true });
  if (z.status !== 0) {
    console.error(z.stderr);
    process.exit(3);
  }
} else if (target === 'build-ios-store' || target === 'build-ios-open') {
  const open = target === 'build-ios-open';
  const appId = open ? versions.APP_ID_OPEN : versions.APP_ID;
  const app = join(cwd, versions.IOS_SIM_APP_PATH);
  rmSync(app, { recursive: true, force: true });
  mkdirSync(app, { recursive: true });
  const plist = (id, minOs, name) =>
    `<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0"><dict>` +
    `<key>CFBundleIdentifier</key><string>${id}</string><key>CFBundleDisplayName</key><string>${name}</string>` +
    `<key>MinimumOSVersion</key><string>${minOs}</string></dict></plist>\n`;
  writeFileSync(join(app, 'Info.plist'), plist(spec.bundleId ?? appId, spec.minOs ?? versions.IOS_MIN_VERSION, spec.label ?? (open ? 'Golpo Open' : 'Golpo')));
  writeFileSync(join(app, 'Assets.car'), 'car');
  writeFileSync(join(app, 'AppIcon60x60@2x.png'), icon());
  writeFileSync(join(app, 'Runner.debug.dylib'), spec.devSubject ? 'Golpo Development CA' : 'dylib');
  copyPlugins(join(app, 'Frameworks/App.framework/flutter_assets/assets/plugins'));
  if (spec.extension) {
    const ext = join(app, 'PlugIns/Downloads.appex');
    mkdirSync(ext, { recursive: true });
    writeFileSync(join(ext, 'Info.plist'), plist(spec.extension === 'wrongId' ? 'com.example.other' : `${appId}.Downloads`, spec.extMinOs ?? versions.IOS_MIN_VERSION, 'Downloads'));
  }
} else if (target === 'guard-flavours' || target === 'flavour-parity') {
  // judged by exit status only: nothing is built here
} else {
  console.error(`unknown target ${target}`);
  process.exit(2);
}
