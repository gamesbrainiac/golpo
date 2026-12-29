// The tools of a release build, as they REPORT themselves, held against the pins of tools/versions.env
// (add-open-distribution task 4.6). The build step of make release-prepare records the result as the `toolchain` of
// BUILD-IDENTITY.json (format at the top of provenance.mjs) and stops when an installed tool differs from its pin.
//
//   flutter and dart  `fvm flutter --version --machine` (frameworkVersion, dartSdkVersion), run in the folder that is built
//   node              `node --version`
//   jdk               `java -version` of $JAVA_HOME or the PATH (the pin is the major version, 17 accepts 17.0.5)
//   androidBuildTools the Pkg.Revision in source.properties of the build-tools folder NAMED BY THE PIN (not the newest one)
//   xcode             `xcodebuild -version` (the repository pins no version; it is recorded only)
// A tool that cannot be run or says nothing usable is null and counts as a difference. No shell is ever used.
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { TOOLCHAIN } from './provenance.mjs';

const firstVersion = (text) => /\d+(?:\.\d+)+/.exec(text ?? '')?.[0] ?? null;

/** `run(command, args, { cwd })` -> { status, stdout, stderr }; the real one starts the command with an argument list. */
export const realRun = (command, args, { cwd, env = process.env } = {}) => {
  const r = spawnSync(command, args, { cwd, env, encoding: 'utf8', timeout: 120000, maxBuffer: 1 << 24 });
  return { status: r.status, stdout: r.stdout ?? '', stderr: r.stderr ?? '' };
};

/** The pins of tools/versions.env text: { FLUTTER_VERSION: '3.50.2', ... }. */
export function parsePins(text) {
  const pins = {};
  for (const line of text.split('\n')) {
    const m = /^([A-Z_]+)=(\S+)/.exec(line);
    if (m) pins[m[1]] = m[2];
  }
  return pins;
}

function androidHomes(env) {
  return [env.ANDROID_HOME, env.ANDROID_SDK_ROOT, join(homedir(), 'Library/Android/sdk'), join(homedir(), 'Android/Sdk')].filter(Boolean);
}

/** The versions the tools report: { flutter, dart, node, jdk, androidBuildTools, xcode }, each a string or null. */
export function readToolchain({ cwd, pins, env = process.env, run = realRun, exists = existsSync, read = (p) => readFileSync(p, 'utf8') }) {
  const out = Object.fromEntries(Object.keys(TOOLCHAIN).map((k) => [k, null]));
  const fvm = run('fvm', ['flutter', '--version', '--machine'], { cwd, env });
  const flutter = fvm.status === 0 ? fvm : run('flutter', ['--version', '--machine'], { cwd, env });
  if (flutter.status === 0) {
    try {
      const j = JSON.parse(flutter.stdout.slice(flutter.stdout.indexOf('{')));
      out.flutter = firstVersion(j.frameworkVersion);
      out.dart = firstVersion(j.dartSdkVersion);
    } catch {
      // stays null
    }
  }
  const node = run('node', ['--version'], { cwd, env });
  if (node.status === 0) out.node = firstVersion(node.stdout);
  const java = env.JAVA_HOME ? join(env.JAVA_HOME, 'bin', 'java') : 'java';
  const jv = run(java, ['-version'], { cwd, env });
  if (jv.status === 0) out.jdk = firstVersion(`${jv.stderr}\n${jv.stdout}`.split('\n').find((l) => /version/i.test(l)) ?? '') ?? null;
  const pinTools = pins.ANDROID_BUILD_TOOLS;
  if (pinTools) {
    for (const home of androidHomes(env)) {
      const file = join(home, 'build-tools', pinTools, 'source.properties');
      if (!exists(file)) continue;
      out.androidBuildTools = /^Pkg\.Revision=(\d+(?:\.\d+)*)/m.exec(read(file))?.[1] ?? null;
      break;
    }
  }
  const xcode = run('xcodebuild', ['-version'], { cwd, env });
  if (xcode.status === 0) out.xcode = firstVersion(xcode.stdout.split('\n')[0]);
  return out;
}

/** What differs from the pins, one sentence-part each; empty when every tool is the pinned one (xcode has no pin). */
export function pinProblems(toolchain, pins) {
  const problems = [];
  for (const [tool, name] of Object.entries(TOOLCHAIN)) {
    const found = toolchain[tool];
    if (found === null || found === undefined) {
      problems.push(`${tool} could not be run or reported no version${name ? ` (pin ${pins[name] ?? '?'})` : ''}`);
      continue;
    }
    if (name === null) continue;
    const pin = pins[name];
    if (!pin) problems.push(`tools/versions.env pins no ${name}`);
    // (the JDK is pinned by its major version)
    else if (found !== pin && !(tool === 'jdk' && found.startsWith(`${pin}.`))) problems.push(`${tool} is ${found}, the pin is ${pin}`);
  }
  return problems;
}

/**
 * What a build needs besides the pinned versions. `flutter build appbundle` ends with a check of the finished AAB that
 * runs `apkanalyzer` of the Android cmdline-tools; without it the build fails after ~3 minutes with "failed to strip debug
 * symbols", though the bundle was made. So its absence is reported at the start, with the way out.
 */
export function missingComponents({ env = process.env, exists = existsSync, list = (d) => readdirSync(d) } = {}) {
  const homes = androidHomes(env).filter((h) => exists(h));
  const found = homes.some((home) => {
    const dir = join(home, 'cmdline-tools');
    if (!exists(dir)) return false;
    return list(dir).some((v) => exists(join(dir, v, 'bin', 'apkanalyzer')));
  });
  return found ? [] : ['the Android cmdline-tools (apkanalyzer) are not installed in the Android SDK, and `flutter build appbundle` needs them (install "Android SDK Command-line Tools (latest)" in the SDK Manager of Android Studio, or, where an sdkmanager is there already: sdkmanager "cmdline-tools;latest")'];
}
