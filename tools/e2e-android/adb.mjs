// The one way `make e2e-android` talks to a device. The tablet on the other end holds the listener's real
// Golpo, library and keys, so:
//
//  - every adb call goes through `Device.#run`, which refuses whatever is not, word for word, one of the
//    calls in `isAllowed`. There is no general `shell`: a new command needs a new line there;
//  - each of those names the test copy's id, except two that only read: the installed version of the
//    listener's Golpo (`dumpsys package <id>`) and the Android version;
//  - an APK is installed only if its own manifest says it is the test copy, read just before the install;
//  - the serial number never leaves this file: it is taken out of everything adb prints.
import { spawn, spawnSync } from 'node:child_process';
import { JOURNEYS } from './journeys.mjs';

/** The test copy (flavour `e2e` in app/android/app/build.gradle.kts). */
export const TEST_ID = 'me.nafiulis.golpo.e2e';
/** The listener's own Golpo: the store and the open edition. Read, never touched. */
export const LISTENER_IDS = ['me.nafiulis.golpo', 'me.nafiulis.golpo.open'];

const ACTIVITY = `${TEST_ID}/me.nafiulis.golpo.MainActivity`;
const FOLDER = 'files/e2e';
const OUTPUT_FILE = /^[a-z0-9]+(-[a-z0-9]+)*\.(json|log|png)$/;
const NOTIFICATIONS = 'android.permission.POST_NOTIFICATIONS';

const prepare = (journey) =>
  `run-as ${TEST_ID} sh -c 'mkdir -p ${FOLDER} && rm -f ${FOLDER}/${journey}.json && echo ${journey} > ${FOLDER}/journey'`;

const SHELL = new Set([
  'getprop ro.build.version.sdk',
  ...[TEST_ID, ...LISTENER_IDS].map((id) => `dumpsys package ${id}`),
  `pm grant ${TEST_ID} ${NOTIFICATIONS}`,
  `am force-stop ${TEST_ID}`,
  `am start -W -n ${ACTIVITY}`,
  `pidof ${TEST_ID}`,
  ...JOURNEYS.map((j) => prepare(j.name)),
]);

/** Whether `args` (without the leading `-s <serial>`) is a call this tool may make. */
export function isAllowed(args, apk) {
  const [command, ...rest] = args;
  if (rest.some((a) => typeof a !== 'string')) return false;
  switch (command) {
    case 'devices':
      return rest.length === 0;
    case 'install':
      return rest.length === 1 && apk !== undefined && rest[0] === apk;
    case 'uninstall':
      return rest.length === 1 && rest[0] === TEST_ID;
    case 'logcat':
      return rest.length === 2 && rest[0] === '-d' && /^--pid=[1-9][0-9]*$/.test(rest[1]);
    case 'shell': {
      if (rest.length !== 1) return false;
      const read = `run-as ${TEST_ID} cat ${FOLDER}/`;
      return SHELL.has(rest[0]) || (rest[0].startsWith(read) && OUTPUT_FILE.test(rest[0].slice(read.length)));
    }
    default:
      return false;
  }
}

/** A problem to show as it is, without a stack. `code` is the exit status. */
export class E2eError extends Error {
  constructor(message, code = 1) {
    super(message);
    this.code = code;
  }
}
export class Interrupted extends E2eError {
  constructor() {
    super('interrupted', 130);
  }
}

/** The application id in the APK's own manifest, read with aapt2. */
export function readApkId(aapt2, apk) {
  const out = spawnSync(aapt2, ['dump', 'badging', apk], { encoding: 'utf8', timeout: 60_000, maxBuffer: 64 << 20 });
  const names = [...(out.stdout ?? '').matchAll(/^package: name='([^']*)'/gm)].map((m) => m[1]);
  if (out.status !== 0 || names.length !== 1) throw new E2eError('refused: the application id of the built APK could not be read', 2);
  return names[0];
}

/** Throws unless the APK is exactly the test copy. */
export function requireTestApk(aapt2, apk) {
  const id = readApkId(aapt2, apk);
  if (id === TEST_ID) return;
  const whose = LISTENER_IDS.includes(id) ? " That is the listener's own Golpo: installing over it could cost the library." : '';
  throw new E2eError(`refused: the built APK is ${id}, not the test copy ${TEST_ID}.${whose}`, 2);
}

/**
 * Runs a program in a process group of its own, so a Ctrl-C in the terminal reaches this tool only, which then
 * ends the child (`signal`) and cleans up. Never rejects for an exit status.
 */
export function run(program, args, { signal, timeout, inherit = false, env } = {}) {
  return new Promise((resolve, reject) => {
    if (signal?.aborted) return reject(new Interrupted());
    const child = spawn(program, args, { detached: true, env: env ?? process.env, stdio: ['ignore', inherit ? 'inherit' : 'pipe', inherit ? 'inherit' : 'pipe'] });
    const out = [];
    const err = [];
    child.stdout?.on('data', (d) => out.push(d));
    child.stderr?.on('data', (d) => err.push(d));
    let timedOut = false;
    const end = () => {
      try {
        process.kill(-child.pid, 'SIGTERM');
      } catch {
        // Already gone.
      }
    };
    const timer = timeout && setTimeout(() => ((timedOut = true), end()), timeout);
    signal?.addEventListener('abort', end, { once: true });
    const done = () => {
      clearTimeout(timer);
      signal?.removeEventListener('abort', end);
    };
    child.on('error', (e) => (done(), reject(new E2eError(`could not run ${program}: ${e.code}`))));
    child.on('close', (status) => {
      done();
      if (signal?.aborted) return reject(new Interrupted());
      resolve({ status: timedOut ? null : status, timedOut, bytes: Buffer.concat(out), stderr: Buffer.concat(err).toString('utf8') });
    });
  });
}

export class Device {
  #adb;
  #aapt2;
  #serial;
  #secrets = [];
  #apk;
  /** Ends calls in progress; the calls of the clean-up ignore it. */
  signal;

  constructor({ adb, aapt2, signal }) {
    this.#adb = adb;
    this.#aapt2 = aapt2;
    this.signal = signal;
  }

  /** `text` without any serial number. */
  redact(text) {
    return this.#secrets.reduce((t, s) => t.replaceAll(s, '<device>'), String(text));
  }

  /** THE wrapper: no other line of this tool runs adb. */
  async #run(args, { cleanup = false, timeout = 60_000 } = {}) {
    if (!isAllowed(args, this.#apk)) throw new E2eError(`refused: "adb ${this.redact(args.join(' '))}" is not a call this tool may make`, 2);
    if (args[0] !== 'devices' && !this.#serial) throw new E2eError('refused: no device chosen', 2);
    const target = args[0] === 'devices' ? [] : ['-s', this.#serial];
    const r = await run(this.#adb, [...target, ...args], { signal: cleanup ? undefined : this.signal, timeout });
    return { ...r, text: this.redact(r.bytes.toString('utf8')).replaceAll('\r', ''), stderr: this.redact(r.stderr).trim() };
  }

  /** Chooses the one attached device, or the one with the serial `wanted`. */
  async choose(wanted) {
    if (wanted) this.#secrets.push(wanted);
    const { bytes, status } = await this.#run(['devices']);
    if (status !== 0) throw new E2eError('adb devices failed; is another adb version running?');
    const attached = bytes
      .toString('utf8')
      .split(/\r?\n/)
      .map((l) => l.split('\t'))
      .filter((l) => l.length === 2)
      .map(([serial, state]) => ({ serial, state: state.trim() }));
    // Longest first, so a serial inside another one leaves nothing behind.
    this.#secrets = [...new Set([...this.#secrets, ...attached.map((d) => d.serial)])].sort((a, b) => b.length - a.length);
    const found = wanted ? attached.filter((d) => d.serial === wanted) : attached;
    if (found.length === 0) {
      throw new E2eError(
        wanted
          ? 'refused: the device named by DEVICE is not attached (check adb devices)'
          : 'refused: no device attached; connect the tablet by USB and turn on USB debugging',
        2,
      );
    }
    if (found.length > 1) throw new E2eError(`refused: ${found.length} devices attached; name one with DEVICE=<serial> (see adb devices)`, 2);
    if (found[0].state === 'unauthorized') {
      throw new E2eError("refused: the device has not authorised this computer; accept 'Allow USB debugging' on it and run again", 2);
    }
    if (found[0].state !== 'device') throw new E2eError(`refused: the device is not ready (${found[0].state}); unplug and replug it`, 2);
    this.#serial = found[0].serial;
  }

  /**
   * What the package manager says is installed under `id`: null, or its version and install times as text.
   * Throws when the answer is neither.
   */
  async installed(id, options) {
    const { status, text } = await this.#run(['shell', `dumpsys package ${id}`], options);
    const start = text.indexOf(`Package [${id}] (`);
    if (status === 0 && start >= 0) {
      const rest = text.slice(start + 1);
      const next = rest.search(/^\s*Package \[/m);
      const block = next < 0 ? rest : rest.slice(0, next);
      const facts = block.match(/\b(versionCode=\d+|versionName=\S+|firstInstallTime=.+|lastUpdateTime=.+)/g) ?? [];
      if (facts.some((f) => f.startsWith('lastUpdateTime='))) return facts.map((f) => f.trim()).join(', ');
    } else if (status === 0 && text.includes(`Unable to find package: ${id}`)) {
      return null;
    }
    throw new E2eError(`could not read which version of ${id} is installed`);
  }

  async sdk() {
    const { text } = await this.#run(['shell', 'getprop ro.build.version.sdk']);
    return Number.parseInt(text, 10) || 0;
  }

  /** Installs `apk` after reading its id again. */
  async install(apk) {
    requireTestApk(this.#aapt2, apk);
    this.#apk = apk;
    const r = await this.#run(['install', apk], { timeout: 300_000 });
    if (r.status !== 0) throw new E2eError(`the test copy could not be installed: ${r.timedOut ? 'no answer in 5 minutes' : `${r.text} ${r.stderr}`.trim()}`);
  }

  /** Removes the test copy; true when it is gone. */
  async uninstall(options) {
    await this.#run(['uninstall', TEST_ID], options);
    return (await this.installed(TEST_ID, options)) === null;
  }

  async allowNotifications() {
    const r = await this.#run(['shell', `pm grant ${TEST_ID} ${NOTIFICATIONS}`]);
    if (r.status !== 0) throw new E2eError(`the test copy could not be given its notification permission: ${r.text} ${r.stderr}`.trim());
  }

  stop(options) {
    return this.#run(['shell', `am force-stop ${TEST_ID}`], options);
  }

  /** Starts the test copy on `journey`. */
  async start(journey) {
    const written = await this.#run(['shell', prepare(journey)]);
    if (written.status !== 0) throw new E2eError(`the test copy's folder could not be written: ${written.text} ${written.stderr}`.trim());
    const r = await this.#run(['shell', `am start -W -n ${ACTIVITY}`]);
    if (r.status !== 0 || /^Error/m.test(r.text + r.stderr)) throw new E2eError(`the test copy did not start: ${r.text} ${r.stderr}`.trim());
  }

  /** The process number of the test copy, or null. */
  async pid() {
    const { status, text } = await this.#run(['shell', `pidof ${TEST_ID}`]);
    return status === 0 ? (/^[1-9][0-9]*/.exec(text)?.[0] ?? null) : null;
  }

  /** A file the test copy wrote, or null. */
  async read(file) {
    const { status, bytes } = await this.#run(['shell', `run-as ${TEST_ID} cat ${FOLDER}/${file}`]);
    return status === 0 ? bytes : null;
  }

  /** The device log lines of the process `pid`, which was the test copy's. */
  async log(pid) {
    return (await this.#run(['logcat', '-d', `--pid=${pid}`])).text;
  }
}
