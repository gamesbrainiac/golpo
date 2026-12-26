// The one way `make e2e-ios` talks to `xcrun simctl`. The Mac also has the simulators its owner made, perhaps with
// one open, so:
//
//  - the run makes a simulator of its own, named `Golpo test e2e-ios <process> <random>`, and deletes exactly that
//    one, by the id simctl gave it;
//  - every call goes through `Simulator.#run`, which refuses whatever `isAllowed` does not know. A call that names a
//    simulator must name one of `mine`: the one this run made or, for the clean-up command, those with such a name.
//    `booted`, `all` and `unavailable`, simctl's words for several simulators at once, are never accepted.
import { copyFileSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { randomBytes } from 'node:crypto';
import { join, sep } from 'node:path';
import { E2eError, POLL_MS, run, say } from '../e2e-android/runner.mjs';

/** The test copy, the same id as on Android (tools/e2e-ios/build.sh). */
export const TEST_ID = 'me.nafiulis.golpo.e2e';
const NAME = /^Golpo test e2e-ios ([1-9][0-9]*) [0-9a-f]{12}$/;
const UDID = /^[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}$/;
const FOLDER = join('Documents', 'e2e');

/** Whether `args` (after `xcrun simctl`) is a call this tool may make, for the simulators `mine` and the app `app`. */
export function isAllowed(args, { mine = new Set(), name, app } = {}) {
  if (args.some((a) => typeof a !== 'string')) return false;
  const [verb, first, ...rest] = args;
  const is = (...want) => rest.length === want.length && want.every((w, i) => rest[i] === w);
  if (verb === 'list') return first === '-j' && (is('runtimes') || is('devices'));
  if (verb === 'create') {
    return NAME.test(first) && first === name && rest.length === 2 && rest[0].startsWith('com.apple.CoreSimulator.SimDeviceType.') && rest[1].startsWith('com.apple.CoreSimulator.SimRuntime.iOS-');
  }
  if (!UDID.test(first) || !mine.has(first)) return false;
  switch (verb) {
    case 'boot':
    case 'bootstatus':
    case 'shutdown':
    case 'delete':
      return is();
    case 'install':
      return app !== undefined && is(app);
    case 'get_app_container':
      return is(TEST_ID, 'data');
    case 'launch':
    case 'terminate':
      return is(TEST_ID);
    case 'spawn':
      return rest.length === 8 && rest.slice(0, 7).join(' ') === 'log show --style compact --last 30m --predicate' && /^processID == [1-9][0-9]*$/.test(rest[7]);
    default:
      return false;
  }
}

const newer = (a, b) => b.localeCompare(a, 'en', { numeric: true });

/**
 * The newest iOS that can be used here and a plain iPhone for it: { runtime, type, label }, or null. An iOS that
 * exists for one special model only comes after one with a plain "iPhone <number>".
 */
export function pickModel(runtimes, minimum) {
  const found = [];
  for (const r of runtimes) {
    if (!r.isAvailable || !String(r.identifier).startsWith('com.apple.CoreSimulator.SimRuntime.iOS-') || newer(r.version, minimum) > 0) continue;
    const phones = (r.supportedDeviceTypes ?? []).filter((t) => t.productFamily === 'iPhone').sort((a, b) => newer(a.name, b.name));
    const plain = phones.find((t) => /^iPhone \d+$/.test(t.name));
    const type = plain ?? phones[0];
    if (type) found.push({ runtime: r.identifier, type: type.identifier, label: `${type.name}, iOS ${r.version}`, plain: plain !== undefined, version: r.version });
  }
  found.sort((a, b) => Number(b.plain) - Number(a.plain) || newer(a.version, b.version));
  return found[0] ?? null;
}

const alive = (pid) => {
  try {
    process.kill(pid, 0);
    return true;
  } catch (e) {
    return e.code === 'EPERM';
  }
};

export class Simulator {
  #mine = new Set();
  #name;
  #udid;
  #app;
  #data;
  #pid = null;
  /** Ends calls in progress; the calls of the clean-up ignore it. */
  signal;

  constructor({ signal }) {
    this.signal = signal;
  }

  /** Nothing here is private: a simulator has no serial number. */
  redact(text) {
    return String(text);
  }

  /** THE wrapper: no other line of this tool runs simctl. */
  async #run(args, { cleanup = false, timeout = 60_000 } = {}) {
    if (!isAllowed(args, { mine: this.#mine, name: this.#name, app: this.#app })) throw new E2eError(`refused: "simctl ${args.join(' ')}" is not a call this tool may make`, 2);
    const r = await run('xcrun', ['simctl', ...args], { signal: cleanup ? undefined : this.signal, timeout });
    return { ...r, text: r.bytes.toString('utf8'), why: r.timedOut ? 'no answer in time' : r.stderr.trim() || `exit status ${r.status}` };
  }

  async #must(what, args, options) {
    const r = await this.#run(args, options);
    if (r.status !== 0) throw new E2eError(`${what}: ${r.why}`);
    return r.text;
  }

  /** Refuses without Xcode or without an iOS runtime; answers the model to make. */
  async model(minimum) {
    let r;
    try {
      r = await this.#run(['list', '-j', 'runtimes'], { timeout: 120_000 });
    } catch (e) {
      if (!/could not run xcrun/.test(e.message)) throw e;
      r = { status: 127, why: 'xcrun not found' };
    }
    if (r.status !== 0) {
      throw new E2eError(
        /licen[cs]e/i.test(r.why)
          ? 'refused: the Xcode licence is not accepted; run: sudo xcodebuild -license accept'
          : `refused: Xcode is not installed or not selected; install Xcode, then run: sudo xcode-select -s /Applications/Xcode.app (${r.why})`,
        2,
      );
    }
    const model = pickModel(JSON.parse(r.text).runtimes ?? [], minimum);
    if (!model) throw new E2eError(`refused: no iOS simulator runtime (iOS ${minimum} or newer) is installed; run: xcodebuild -downloadPlatform iOS`, 2);
    return model;
  }

  /** Every simulator with a name of this tool: [{ udid, name, pid }], where `pid` is the run that made it. */
  async #named(options) {
    const lists = JSON.parse(await this.#must('the simulators could not be listed', ['list', '-j', 'devices'], options)).devices ?? {};
    return Object.values(lists)
      .flat()
      .filter((d) => NAME.test(d.name) && UDID.test(d.udid))
      .map((d) => ({ udid: d.udid, name: d.name, pid: Number(NAME.exec(d.name)[1]) }));
  }

  /** Makes this run's simulator. Not interrupted: a Ctrl-C now takes effect after simctl has given the id. */
  async create({ type, runtime }) {
    this.#name = `Golpo test e2e-ios ${process.pid} ${randomBytes(6).toString('hex')}`;
    const udid = (await this.#must('the simulator could not be made', ['create', this.#name, type, runtime], { cleanup: true, timeout: 120_000 })).trim();
    if (!UDID.test(udid)) throw new E2eError(`simctl gave no simulator id: ${udid}`);
    this.#udid = udid;
    this.#mine.add(udid);
    return this.#name;
  }

  /** Whether this run has a simulator. */
  get made() {
    return this.#udid !== undefined;
  }

  async boot() {
    await this.#must('the simulator did not start', ['boot', this.#udid], { timeout: 180_000 });
    await this.#must('the simulator did not finish starting', ['bootstatus', this.#udid], { timeout: 600_000 });
  }

  /** Installs `app` after reading its id again, and gives it the journeys' files. */
  async install(app, fixtures) {
    await requireTestApp(app, this.signal);
    this.#app = app;
    await this.#must('the test copy could not be installed', ['install', this.#udid, app], { timeout: 300_000 });
    const data = (await this.#must("the test copy's folder was not found", ['get_app_container', this.#udid, TEST_ID, 'data'])).trim();
    if (!data.includes(`${sep}${this.#udid}${sep}`) || !existsSync(data)) throw new E2eError(`the test copy's folder is not in this run's simulator: ${data}`);
    this.#data = join(data, FOLDER);
    mkdirSync(this.#data, { recursive: true });
    copyFileSync(fixtures, join(this.#data, 'fixtures.json'));
  }

  async stop(options) {
    await this.#run(['terminate', this.#udid, TEST_ID], options);
    this.#pid = null;
  }

  /** Starts the test copy on `journey`. */
  async start(journey) {
    rmSync(join(this.#data, `${journey}.json`), { force: true });
    writeFileSync(join(this.#data, 'journey'), journey);
    const text = await this.#must('the test copy did not start', ['launch', this.#udid, TEST_ID], { timeout: 120_000 });
    const pid = new RegExp(`^${TEST_ID.replaceAll('.', '\\.')}: ([1-9][0-9]*)$`, 'm').exec(text);
    if (!pid) throw new E2eError(`the test copy did not start: ${text.trim()}`);
    this.#pid = Number(pid[1]);
  }

  /** The process number of the test copy, or null: a simulator's processes are processes of this Mac. */
  pid() {
    return this.#pid !== null && alive(this.#pid) ? this.#pid : null;
  }

  /** A file the test copy wrote, or null. */
  read(file) {
    const path = join(this.#data, file);
    return existsSync(path) ? readFileSync(path) : null;
  }

  /** The simulator's log lines of the process `pid`, which was the test copy's. */
  async log(pid) {
    const r = await this.#run(['spawn', this.#udid, 'log', 'show', '--style', 'compact', '--last', '30m', '--predicate', `processID == ${pid}`], { timeout: 120_000 });
    return r.status === 0 ? r.text : `the simulator's log could not be read: ${r.why}\n`;
  }

  async #delete(udid) {
    const options = { cleanup: true, timeout: 120_000 };
    // One that an interrupted call left half started refuses at first.
    for (let i = 0; i < 5; i++) {
      await this.#run(['shutdown', udid], options);
      await this.#run(['delete', udid], options);
      if (!(await this.#named(options)).some((d) => d.udid === udid)) return;
      await new Promise((resolve) => setTimeout(resolve, POLL_MS));
    }
    throw new E2eError('simctl does not delete it');
  }

  /** Shuts down and deletes this run's simulator; answers its name, or null when none was made. */
  async remove() {
    if (!this.#name) return null;
    // No id when `create` failed or did not answer: then the random name says whether there is one after all.
    const ids = this.#udid ? [this.#udid] : (await this.#named({ cleanup: true })).filter((d) => d.name === this.#name).map((d) => d.udid);
    for (const udid of ids) {
      this.#mine.add(udid);
      await this.#delete(udid);
    }
    return ids.length > 0 ? this.#name : null;
  }

  /** The names of simulators that ended runs left behind (killed, or KEEP=1). */
  async left() {
    return (await this.#named()).filter((d) => !alive(d.pid)).map((d) => d.name);
  }

  /** `make e2e-ios-clean`: deletes the simulators of ended runs, and only those. */
  async clean() {
    let removed = 0;
    for (const d of await this.#named()) {
      if (alive(d.pid)) {
        say(`left alone: "${d.name}" belongs to a run that is still going (process ${d.pid})`);
        continue;
      }
      this.#mine.add(d.udid);
      await this.#delete(d.udid);
      removed++;
      say(`removed the simulator "${d.name}"`);
    }
    if (removed === 0) say('no simulator of an ended make e2e-ios; nothing to remove');
  }
}

/** Throws unless the app bundle is exactly the test copy, by its own Info.plist. */
export async function requireTestApp(app, signal) {
  const r = await run('plutil', ['-extract', 'CFBundleIdentifier', 'raw', '-o', '-', join(app, 'Info.plist')], { signal, timeout: 60_000 });
  const id = r.bytes.toString('utf8').trim();
  if (r.status !== 0 || !id) throw new E2eError('refused: the bundle id of the built app could not be read', 2);
  if (id !== TEST_ID) throw new E2eError(`refused: the built app is ${id}, not the test copy ${TEST_ID}`, 2);
}
