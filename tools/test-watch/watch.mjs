#!/usr/bin/env node
// Test-run watchdog (bootstrap-foundation task 7.17, FND-717).
//
// Runs a `dart test` / `flutter test` command that uses `--reporter json`, keeps the output compact
// (failures with their errors, test prints, a progress line about every 30 s naming the oldest
// running test, and the usual "All tests passed!" / "Some tests failed." end line), and tracks
// which tests are running. When no test event arrives for the idle limit (default 5 minutes) it
// prints every test still running with its file, what it can see of the process tree and memory,
// kills the process group it started (only that group, by the pid it spawned) and exits 124.
// Otherwise it exits with the command's own exit code.
//
// Why: on CircleCI the app's `flutter test` once printed nothing for 30 minutes and the compact
// reporter named only the oldest running test, so neither the stuck test nor the cause could be told.
//
// Usage: node tools/test-watch/watch.mjs [--idle-limit <seconds>] [--progress <seconds>]
//          [--label <text>] [--json-out <file>] -- <command> [args...]
// --json-out also writes every reporter event, as received, to <file> (tools/bdd/run.mjs reads it).
// GOLPO_TEST_IDLE_LIMIT (seconds) sets the idle limit when --idle-limit is not given.
import { spawn, spawnSync } from 'node:child_process';
import { appendFileSync, existsSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { relative } from 'node:path';
import { createInterface } from 'node:readline';
import { fileURLToPath } from 'node:url';

export const DEFAULT_IDLE_LIMIT_SECONDS = 300;
export const DEFAULT_PROGRESS_SECONDS = 30;
// Time between SIGTERM and SIGKILL to the process group once the watchdog fires.
const KILL_GRACE_MS = 3000;
export const WATCHDOG_EXIT_CODE = 124;

/** Formats milliseconds as mm:ss, like the compact reporter. */
export function clock(ms) {
  const s = Math.floor(ms / 1000);
  return `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;
}

/**
 * Tracks the JSON reporter's events: suites, open tests, counts and failures. Pure: no timers, no I/O.
 * `handle` returns the lines to print for that event (possibly none).
 */
export class TestTracker {
  constructor({ cwd = process.cwd() } = {}) {
    this.cwd = cwd;
    this.suites = new Map(); // suite id -> path
    this.open = new Map(); // test id -> { name, path, startedAt }
    this.names = new Map(); // test id -> { name, path }
    this.passed = 0;
    this.skipped = 0;
    this.failed = 0;
    this.failures = []; // 'path: name'
    this.failedIds = new Set();
    this.done = null; // { success } once the 'done' event arrives
    this.lastPrinted = null; // test id whose header was printed last
  }

  path(suiteID) {
    const p = this.suites.get(suiteID);
    if (!p) return '(unknown file)';
    if (!p.startsWith('/')) return p;
    const rel = relative(this.cwd, p);
    return rel && !rel.startsWith('..') ? rel : p;
  }

  label(id) {
    const t = this.names.get(id);
    return t ? `${t.path}: ${t.name}` : `test ${id}`;
  }

  /** @returns {string[]} lines to print */
  handle(event, now = 0) {
    switch (event.type) {
      case 'suite':
        this.suites.set(event.suite.id, event.suite.path ?? '(unknown file)');
        return [];
      case 'testStart': {
        const t = { name: event.test.name, path: this.path(event.test.suiteID), startedAt: now };
        this.names.set(event.test.id, t);
        this.open.set(event.test.id, t);
        return [];
      }
      case 'testDone': {
        this.open.delete(event.testID);
        if (event.skipped) this.skipped++;
        else if (event.result === 'success') {
          if (!event.hidden) this.passed++;
        } else if (!this.failedIds.has(event.testID)) {
          this.failedIds.add(event.testID);
          this.failed++;
          this.failures.push(this.label(event.testID));
        }
        return [];
      }
      case 'error': {
        const lines = [];
        if (!this.failedIds.has(event.testID)) {
          this.failedIds.add(event.testID);
          this.failed++;
          this.failures.push(this.label(event.testID));
          lines.push(`${clock(now)} FAIL ${this.label(event.testID)}`);
        } else {
          lines.push(`${clock(now)} (more) ${this.label(event.testID)}`);
        }
        this.lastPrinted = null;
        lines.push(...indent(String(event.error ?? '')), ...indent(String(event.stackTrace ?? '')));
        return lines;
      }
      case 'print': {
        const lines = [];
        if (this.lastPrinted !== event.testID) {
          lines.push(`${clock(now)} ${this.label(event.testID)}`);
          this.lastPrinted = event.testID;
        }
        lines.push(String(event.message ?? ''));
        return lines;
      }
      case 'done':
        this.done = { success: event.success === true };
        return [];
      default:
        return [];
    }
  }

  counts() {
    return `+${this.passed}${this.skipped ? ` ~${this.skipped}` : ''}${this.failed ? ` -${this.failed}` : ''}`;
  }

  /** Open tests, oldest first, as 'path: name (running for mm:ss)'. */
  running(now) {
    return [...this.open.values()]
      .sort((a, b) => a.startedAt - b.startedAt)
      .map((t) => `${t.path}: ${t.name} (running for ${clock(now - t.startedAt)})`);
  }

  progress(now, extra = '') {
    const oldest = this.running(now)[0];
    const what = oldest ? `${this.open.size} running, oldest ${oldest}` : 'nothing running';
    return `${clock(now)} ${this.counts()}: ${what}${extra}`;
  }

  summary(now, exitCode) {
    const lines = [];
    if (this.failures.length) {
      lines.push('Failed tests:', ...this.failures.map((f) => `  ${f}`));
    }
    const ok = exitCode === 0 && this.failed === 0;
    lines.push(`${clock(now)} ${this.counts()}: ${ok ? 'All tests passed!' : 'Some tests failed.'}`);
    return lines;
  }
}

function indent(text) {
  return text
    .split('\n')
    .filter((l, i, all) => l.length > 0 || i < all.length - 1)
    .map((l) => `  ${l}`);
}

/** cgroup v2 memory use, when readable (Linux containers): ' mem 5.1/8.0 GB'. */
export function memoryNote() {
  try {
    const current = Number(readFileSync('/sys/fs/cgroup/memory.current', 'utf8'));
    const maxText = readFileSync('/sys/fs/cgroup/memory.max', 'utf8').trim();
    const gb = (n) => (n / 2 ** 30).toFixed(1);
    return ` (mem ${gb(current)}/${maxText === 'max' ? 'max' : `${gb(Number(maxText))} GB`})`;
  } catch {
    return '';
  }
}

/** What the watchdog can see when it fires: processes of the group, memory, load. */
export function diagnostics(pgid) {
  const lines = [];
  if (existsSync('/proc')) {
    try {
      const rows = [];
      for (const pid of readdirSync('/proc').filter((d) => /^\d+$/.test(d))) {
        try {
          const stat = readFileSync(`/proc/${pid}/stat`, 'utf8');
          const rest = stat.slice(stat.lastIndexOf(')') + 2).split(' ');
          if (Number(rest[2]) !== pgid) continue;
          const rssPages = Number(rest[21]);
          const cmd = readFileSync(`/proc/${pid}/cmdline`, 'utf8').replaceAll('\0', ' ').trim();
          rows.push(`  pid ${pid} state ${rest[0]} rss ${Math.round((rssPages * 4096) / 2 ** 20)} MB: ${cmd.slice(0, 160)}`);
        } catch {
          // The process ended while being read.
        }
      }
      if (rows.length) lines.push('processes in the test process group:', ...rows);
    } catch {
      // /proc not listable.
    }
    for (const file of ['/proc/loadavg', '/sys/fs/cgroup/memory.events', '/sys/fs/cgroup/memory.pressure']) {
      try {
        lines.push(`${file}: ${readFileSync(file, 'utf8').trim().replaceAll('\n', '; ')}`);
      } catch {
        // Not present on this system.
      }
    }
    const mem = memoryNote();
    if (mem) lines.push(`memory${mem}`);
  } else {
    const ps = spawnSync('ps', ['-o', 'pid=,stat=,rss=,command=', '-g', String(pgid)], { encoding: 'utf8' });
    if (ps.status === 0 && ps.stdout.trim()) {
      lines.push('processes in the test process group:', ...ps.stdout.trimEnd().split('\n').map((l) => `  ${l.slice(0, 180)}`));
    }
  }
  return lines;
}

export function parseArgs(argv, env = process.env) {
  const sep = argv.indexOf('--');
  if (sep < 0 || sep === argv.length - 1) throw new Error('usage: watch.mjs [options] -- <command> [args...]');
  const opts = argv.slice(0, sep);
  const out = {
    idleLimitSeconds: Number(env.GOLPO_TEST_IDLE_LIMIT || DEFAULT_IDLE_LIMIT_SECONDS),
    progressSeconds: DEFAULT_PROGRESS_SECONDS,
    label: '',
    jsonOut: null,
    command: argv.slice(sep + 1),
  };
  for (let i = 0; i < opts.length; i++) {
    const value = opts[i + 1];
    if (opts[i] === '--idle-limit') out.idleLimitSeconds = Number(value);
    else if (opts[i] === '--progress') out.progressSeconds = Number(value);
    else if (opts[i] === '--label') out.label = value;
    else if (opts[i] === '--json-out') out.jsonOut = value;
    else throw new Error(`unknown option ${opts[i]}`);
    i++;
  }
  if (!(out.idleLimitSeconds > 0) || !(out.progressSeconds > 0)) throw new Error('limits must be positive numbers');
  return out;
}

/** Runs the command under the watchdog; resolves to the exit code to use. */
export function run({ command, idleLimitSeconds, progressSeconds, label, jsonOut = null, write = (l) => process.stdout.write(`${l}\n`) }) {
  return new Promise((resolve) => {
    const started = Date.now();
    const now = () => Date.now() - started;
    const tracker = new TestTracker();
    const name = label ? `${label}: ` : '';
    if (jsonOut) writeFileSync(jsonOut, '');
    // detached: the command leads a new process group, so the watchdog can kill exactly that tree.
    const child = spawn(command[0], command.slice(1), { stdio: ['ignore', 'pipe', 'inherit'], detached: true });
    let lastEvent = now();
    let lastProgress = '';
    let lastProgressAt = 0;
    let firedAt = null;
    let finished = false;

    const killGroup = (signal) => {
      try {
        process.kill(-child.pid, signal);
      } catch {
        // The group is already gone.
      }
    };
    const forward = (signal) => () => {
      killGroup(signal);
      setTimeout(() => killGroup('SIGKILL'), KILL_GRACE_MS).unref();
    };
    const onInt = forward('SIGINT');
    const onTerm = forward('SIGTERM');
    process.on('SIGINT', onInt);
    process.on('SIGTERM', onTerm);

    const rl = createInterface({ input: child.stdout });
    rl.on('line', (line) => {
      let event = null;
      if (line.startsWith('{')) {
        try {
          event = JSON.parse(line);
        } catch {
          event = null;
        }
      }
      if (!event || typeof event.type !== 'string') {
        write(line);
        return;
      }
      lastEvent = now();
      if (jsonOut) appendFileSync(jsonOut, `${line}\n`);
      for (const l of tracker.handle(event, now())) write(l);
    });

    const tick = setInterval(() => {
      if (firedAt !== null) return;
      const t = now();
      if (t - lastEvent >= idleLimitSeconds * 1000) {
        firedAt = t;
        write(`${clock(t)} ${name}WATCHDOG: no test event for ${idleLimitSeconds} s; stopping the run.`);
        const running = tracker.running(t);
        write(running.length ? 'Tests still running:' : 'Tests still running: none (stuck between tests or while loading)');
        for (const r of running) write(`  ${r}`);
        for (const d of diagnostics(child.pid)) write(d);
        write(`${clock(t)} ${name}WATCHDOG: killing process group ${child.pid}.`);
        killGroup('SIGTERM');
        setTimeout(() => killGroup('SIGKILL'), KILL_GRACE_MS).unref();
        return;
      }
      const line = tracker.progress(t, memoryNote());
      const key = `${tracker.counts()}|${tracker.open.size}`;
      if (key !== lastProgress && t - lastProgressAt >= progressSeconds * 1000) {
        lastProgress = key;
        lastProgressAt = t;
        write(`${name}${line}`);
      }
    }, 1000);

    const finish = (code, signal) => {
      if (finished) return;
      finished = true;
      clearInterval(tick);
      process.off('SIGINT', onInt);
      process.off('SIGTERM', onTerm);
      // Anything the command left behind in its group goes too.
      killGroup('SIGKILL');
      if (firedAt !== null) {
        for (const l of tracker.summary(now(), 1)) write(l);
        write(`${name}WATCHDOG: the run was stopped after ${idleLimitSeconds} s without a test event.`);
        resolve(WATCHDOG_EXIT_CODE);
        return;
      }
      const exitCode = code ?? (signal ? 128 : 1);
      for (const l of tracker.summary(now(), exitCode)) write(l);
      resolve(exitCode);
    };
    // Wait for stdout to drain as well as for the exit, so no event is lost.
    let exited = null;
    let closed = false;
    rl.on('close', () => {
      closed = true;
      if (exited) finish(...exited);
    });
    child.on('exit', (code, signal) => {
      exited = [code, signal];
      if (closed || firedAt !== null) finish(code, signal);
    });
    child.on('error', (err) => {
      write(`${name}could not start ${command[0]}: ${err.message}`);
      finish(127, null);
    });
  });
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  let opts;
  try {
    opts = parseArgs(process.argv.slice(2));
  } catch (e) {
    process.stderr.write(`${e.message}\n`);
    process.exit(2);
  }
  run(opts).then((code) => process.exit(code));
}
