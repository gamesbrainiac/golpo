// @ts-check
// The harness engine worker (task REF-111): a worker_threads worker that owns
// exactly one EngineSandbox, as the app's plugin worker isolate
// (packages/golpo_plugin_host/lib/src/runtime/plugin_worker.dart) owns one
// native sandbox. The call sequence is the app's, step for step:
//   load: create the sandbox under the limits, define the host members (the
//     four host.log.* notify members first, then the async ones, then the
//     read-only string values such as auth.callbackUrl), install
//     `host`, evaluate the bundle once (strict, as bundle.js), drop any host
//     request top-level code made, then inspect every required entry point
//     without running code;
//   call: set a fresh CPU budget, call the entry point with JSON arguments,
//     then pump: drain host requests, run pending jobs, poll, and wait for
//     the host while async requests are outstanding; a promise with no job
//     pending and no host request outstanding can never settle (`timeout`).
// Faults map to the app's reasons (plugin_worker.dart `_faultOf`/`_settled`),
// and a fault that leaves the sandbox faulted frees it (design D4: never
// resume an interrupted runtime).
//
// Why a worker: a WebAssembly frame uses the host's machine stack as well as
// the engine's shadow stack, so with Node's default stack some native
// recursion of the engine (JSON.parse, the parser) would hit V8's "Maximum
// call stack size exceeded" before the shim's own stack limit. The worker
// runs with a 64 MiB stack (engine.ts), so the shim's limit always trips
// first, as in the app. The worker also lets the main thread enforce
// wall-clock deadlines by terminating it, which stops even a stuck engine.
//
// Messages are plain objects; the main thread (engine.ts) is trusted, the
// plugin controls only the JSON texts.
import { parentPort, workerData } from 'node:worker_threads';
import { QJS } from './engine-constants.g.js';
import { EngineSandbox } from './engine-wasm.js';

/** The host.log.* members, always installed first (indices 0..3), as in the app. */
export const LOG_MEMBERS = Object.freeze(['log.debug', 'log.info', 'log.warn', 'log.error']);

/**
 * @typedef {object} WorkerLimits
 * @property {number} memoryBytes
 * @property {number} stackBytes
 * @property {number} cpuBudgetMs
 * @property {number} maxJobsPerRun
 * @property {number} maxErrorChars
 */

/**
 * @typedef {object} Thrown
 * @property {string} name
 * @property {string} message
 * @property {string} [code]
 * @property {string} [reason]
 * @property {number} [retryAfterSeconds]
 * @property {'plugin' | 'host'} [origin]
 * @property {{ provider?: string, progress?: number, stage?: string }} [preparing] the raw `preparing` option (API 1.2)
 */

/**
 * @typedef {object} Fault
 * @property {string} reason a plugin-fault reason of the app (runtime_errors.dart)
 * @property {string} message
 * @property {string} [entryPoint]
 * @property {Thrown} [thrown]
 */

/**
 * Main thread to worker.
 * `nowMs`, when present, is the mock clock's time (clock.ts): the engine's
 * CLOCK_REALTIME (the plugin's `Date`) reads it until the next message.
 * @typedef {{ t: 'load', bundle: Uint8Array, entryPoints: string[], hostMembers: string[], hostValues: Record<string, string>, apiVersion: string, limits: WorkerLimits, nowMs?: number }
 *   | { t: 'call', id: number, entryPoint: string, argsJson: string, nowMs?: number }
 *   | { t: 'hostResult', callId: number, id: number, ok: boolean, json: string, nowMs?: number }} ToWorker
 */

/**
 * Worker to main thread.
 * @typedef {{ t: 'loaded', identity: import('./engine-wasm.js').EngineIdentity }
 *   | { t: 'result', id: number, json: string | null }
 *   | { t: 'error', id: number, fault: Fault, fatal: boolean }
 *   | { t: 'host', callId: number, id: number, member: string, argsJson: string }
 *   | { t: 'log', callId: number, member: string, flags: number, argsJson: string }
 *   | { t: 'logsDropped', callId: number, count: number }} FromWorker
 */

/** @param {number} reason */
const isLimit = (reason) =>
  reason === QJS.REASON_TOO_DEEP || reason === QJS.REASON_TOO_MANY_ITEMS || reason === QJS.REASON_TOO_LARGE;

/**
 * At most `max` UTF-16 units of `s`, never ending inside a surrogate pair.
 * @param {string} s
 * @param {number} max
 */
function prefix(s, max) {
  if (s.length <= max) return s;
  let n = max;
  const last = s.charCodeAt(n - 1);
  if (last >= 0xd800 && last <= 0xdbff) n--;
  return s.substring(0, n);
}

/**
 * The error-taxonomy record of a thrown value: only a genuine host.PluginError has one.
 * @param {import('./engine-wasm.js').ShimResult} r
 * @returns {Thrown}
 */
function thrownOf(r) {
  /** @type {Thrown} */
  const t = { name: r.name, message: r.message };
  if (r.json === null) return t;
  const d = JSON.parse(r.json);
  if (typeof d !== 'object' || d === null || Array.isArray(d)) return t;
  if (d.origin !== 'plugin' && d.origin !== 'host') return t;
  t.origin = d.origin;
  if (typeof d.code === 'string') t.code = d.code;
  if (typeof d.reason === 'string') t.reason = d.reason;
  if (typeof d.retryAfterSeconds === 'number') t.retryAfterSeconds = d.retryAfterSeconds;
  const p = d.preparing;
  if (typeof p === 'object' && p !== null && !Array.isArray(p)) {
    /** @type {{ provider?: string, progress?: number, stage?: string }} */
    const prep = {};
    if (typeof p.provider === 'string') prep.provider = p.provider;
    if (typeof p.progress === 'number' && Number.isFinite(p.progress)) prep.progress = p.progress;
    if (typeof p.stage === 'string') prep.stage = p.stage;
    t.preparing = prep;
  }
  return t;
}

/**
 * The fault for a failed shim outcome (plugin_worker.dart `_faultOf`).
 * @param {EngineSandbox} sb
 * @param {import('./engine-wasm.js').ShimResult} r
 * @param {number} maxChars
 * @param {string} [entryPoint]
 * @returns {Fault}
 */
export function faultOf(sb, r, maxChars, entryPoint) {
  const code = r.code === QJS.E_FAULTED ? sb.fault : r.code;
  const reason =
    code === QJS.E_CPU_BUDGET
      ? 'cpu-limit'
      : code === QJS.E_MEMORY || code === QJS.E_STACK
        ? 'memory-limit'
        : code === QJS.E_EXCEPTION
          ? 'exception'
          : 'runtime-error';
  const text = [r.name, r.message].filter((s) => s !== '').join(': ');
  return withEntry({ reason, message: prefix(text, maxChars) }, entryPoint);
}

/**
 * @param {Fault} fault
 * @param {string | undefined} entryPoint
 * @returns {Fault}
 */
function withEntry(fault, entryPoint) {
  if (entryPoint !== undefined) fault.entryPoint = entryPoint;
  return fault;
}

class Worker {
  /** @param {(m: FromWorker) => void} send @param {WebAssembly.Module} module */
  constructor(send, module) {
    this.send = send;
    this.module = module;
    /** @type {EngineSandbox | null} */
    this.sb = null;
    /** @type {WorkerLimits | null} */
    this.limits = null;
    /** @type {string[]} */
    this.members = [];
    /** @type {{ id: number, entryPoint: string, posted: Set<number> } | null} */
    this.active = null;
    /** @type {number | undefined} The mock clock's time, when the harness has one. */
    this.nowMs = undefined;
  }

  release() {
    const sb = this.sb;
    this.sb = null;
    this.active = null;
    if (sb !== null) sb.free();
  }

  /**
   * @param {number} id
   * @param {Fault} fault
   * @param {boolean} fatal
   */
  fail(id, fault, fatal) {
    if (fatal) this.release();
    this.send({ t: 'error', id, fault, fatal });
  }

  /** @param {Extract<ToWorker, { t: 'load' }>} req */
  load(req) {
    if (this.sb !== null) {
      this.fail(0, { reason: 'runtime-error', message: 'the worker already holds a runtime' }, false);
      return;
    }
    const limits = req.limits;
    const sb = EngineSandbox.create(limits, { module: this.module, realtimeMs: () => this.nowMs ?? Date.now() });
    this.sb = sb;
    this.limits = limits;
    this.members = [...LOG_MEMBERS, ...req.hostMembers];
    for (const [i, name] of this.members.entries()) {
      const kind = i < LOG_MEMBERS.length ? QJS.HOST_NOTIFY : QJS.HOST_ASYNC;
      if (sb.defineHost(name, kind) !== QJS.OK) {
        this.fail(0, { reason: 'runtime-error', message: `host member ${name} could not be defined` }, true);
        return;
      }
    }
    for (const [name, value] of Object.entries(req.hostValues)) {
      if (sb.defineHostValue(name, value) !== QJS.OK) {
        this.fail(0, { reason: 'runtime-error', message: `host value ${name} could not be defined` }, true);
        return;
      }
    }
    const installed = sb.installHost(req.apiVersion);
    if (installed.code !== QJS.OK) {
      this.fail(0, faultOf(sb, installed, limits.maxErrorChars), true);
      return;
    }
    const evaluated = sb.eval(req.bundle);
    // Top-level code cannot await, so a host request it made is dropped; its
    // log entries are delivered.
    this.drain(0, null);
    sb.abandon();
    this.flushDropped(0);
    // The completion value is ignored: a refused value is not a failure.
    if (evaluated.code !== QJS.OK && evaluated.code !== QJS.E_REJECTED) {
      this.fail(0, faultOf(sb, evaluated, limits.maxErrorChars), true);
      return;
    }
    for (const name of req.entryPoints) {
      const [r, kind] = sb.inspectGlobal(name);
      if (r.code !== QJS.OK) {
        this.fail(0, faultOf(sb, r, limits.maxErrorChars), true);
        return;
      }
      if (kind !== 'function') {
        const message =
          kind === 'absent'
            ? `${name} is not defined by the bundle`
            : kind === 'accessor'
              ? `${name} is an accessor, not a function`
              : `${name} is not a function`;
        this.fail(0, { reason: 'missing-entry-point', entryPoint: name, message }, true);
        return;
      }
    }
    this.send({ t: 'loaded', identity: sb.identity });
  }

  /** @param {Extract<ToWorker, { t: 'call' }>} req */
  call(req) {
    const sb = this.sb;
    const limits = this.limits;
    if (sb === null || limits === null || this.active !== null) {
      const message = this.active !== null ? 'a call is already in flight' : 'no runtime is loaded';
      this.fail(req.id, { reason: 'runtime-error', entryPoint: req.entryPoint, message }, false);
      return;
    }
    const c = { id: req.id, entryPoint: req.entryPoint, posted: new Set() };
    this.active = c;
    const budget = sb.setBudgetMs(limits.cpuBudgetMs);
    const r =
      budget === QJS.OK
        ? sb.call(req.entryPoint, req.argsJson)
        : { code: budget, json: null, name: '', message: 'budget not set', stack: '', reason: 0, detail: 0, path: null };
    this.pump(c, r);
  }

  /** @param {Extract<ToWorker, { t: 'hostResult' }>} msg */
  hostSettled(msg) {
    const c = this.active;
    const sb = this.sb;
    const limits = this.limits;
    if (c === null || sb === null || limits === null || c.id !== msg.callId || !c.posted.delete(msg.id)) return;
    let r = sb.settleHost(msg.id, msg.ok, msg.json);
    if (r.code === QJS.E_INVALID_ARGUMENT) {
      // The strict reader refused the host's value: the plugin's promise
      // rejects instead, with the reason a plugin's own value would get.
      const reason = isLimit(r.reason) ? 'output-limit' : 'invalid-output';
      const message = prefix(`the host result was refused: ${r.message} at ${r.path}`, limits.maxErrorChars);
      r = sb.settleHost(msg.id, false, JSON.stringify([{ code: 'plugin-fault', reason, message }]));
    }
    if (r.code === QJS.E_NOT_FOUND) return;
    this.pump(c, r.code === QJS.OK ? pendingResult : r);
  }

  /**
   * Runs `c` until its promise settles, it must wait for the host, or it can
   * never settle. `r` is the outcome of the last entry.
   * @param {{ id: number, entryPoint: string, posted: Set<number> }} c
   * @param {import('./engine-wasm.js').ShimResult} r
   */
  pump(c, r) {
    const sb = /** @type {EngineSandbox} */ (this.sb);
    const limits = /** @type {WorkerLimits} */ (this.limits);
    let last = r;
    for (;;) {
      this.drain(c.id, c);
      if (last.code !== QJS.PENDING) {
        this.settled(c, last);
        return;
      }
      const [jobs, executed] = sb.runJobs(limits.maxJobsPerRun);
      this.drain(c.id, c);
      if (jobs.code !== QJS.OK) {
        this.settled(c, jobs);
        return;
      }
      last = sb.poll();
      if (last.code === QJS.PENDING && executed === 0) {
        if (sb.hostOutstanding > 0) return; // wait for the host
        this.end(c, {
          t: 'error',
          id: c.id,
          fault: {
            reason: 'timeout',
            entryPoint: c.entryPoint,
            message: 'the call can never settle: no promise job is pending and no host request is outstanding',
          },
          fatal: false,
        });
        return;
      }
    }
  }

  /**
   * Ends `c` with the settled outcome `r` (plugin_worker.dart `_settled`).
   * @param {{ id: number, entryPoint: string, posted: Set<number> }} c
   * @param {import('./engine-wasm.js').ShimResult} r
   */
  settled(c, r) {
    const sb = /** @type {EngineSandbox} */ (this.sb);
    const max = /** @type {WorkerLimits} */ (this.limits).maxErrorChars;
    const entryPoint = c.entryPoint;
    /** @param {Fault} fault @param {boolean} fatal */
    const error = (fault, fatal) => this.end(c, { t: 'error', id: c.id, fault, fatal });
    switch (r.code) {
      case QJS.OK:
        this.end(c, { t: 'result', id: c.id, json: r.json });
        return;
      case QJS.E_REJECTED:
        error(
          {
            reason: isLimit(r.reason) ? 'output-limit' : 'invalid-output',
            entryPoint,
            message: prefix(`${r.message} at ${r.path}`, max),
          },
          false,
        );
        return;
      case QJS.E_NOT_FOUND:
        error({ reason: 'missing-entry-point', entryPoint, message: r.message }, false);
        return;
      case QJS.E_EXCEPTION:
        error(
          {
            reason: 'exception',
            entryPoint,
            message: prefix([r.name, r.message].filter((s) => s !== '').join(': '), max),
            thrown: thrownOf(r),
          },
          false,
        );
        return;
      case QJS.E_INVALID_ARGUMENT:
        error(
          {
            reason: 'runtime-error',
            entryPoint,
            message: prefix(`call arguments refused: ${r.message} at ${r.path}`, max),
          },
          false,
        );
        return;
      default:
        // Design D4: never resume a runtime that faulted.
        error(faultOf(sb, r, max, entryPoint), sb.fault !== QJS.OK);
    }
  }

  /**
   * Finishes `c` with `reply`: outstanding host requests and the kept promise
   * are dropped, dropped log entries are reported, and a fatal reply frees
   * the sandbox.
   * @param {{ id: number }} c
   * @param {FromWorker} reply
   */
  end(c, reply) {
    if (this.active !== c) return;
    this.active = null;
    const fatal = reply.t === 'error' && reply.fatal;
    if (this.sb !== null && !fatal) this.sb.abandon();
    this.flushDropped(c.id);
    if (fatal) this.release();
    this.send(reply);
  }

  /**
   * Takes every queued host request: async ones are posted for `call`
   * (dropped when there is none: the bundle load), log entries are
   * delivered as they are.
   * @param {number} callId
   * @param {{ posted: Set<number> } | null} call
   */
  drain(callId, call) {
    const sb = this.sb;
    if (sb === null) return;
    for (let r = sb.nextHostRequest(); r !== null; r = sb.nextHostRequest()) {
      const member = this.members[r.member];
      if (member === undefined) continue;
      if (r.kind === QJS.HOST_NOTIFY) {
        this.send({ t: 'log', callId, member, flags: r.flags, argsJson: r.argsJson });
      } else if (call !== null) {
        call.posted.add(r.id);
        this.send({ t: 'host', callId, id: r.id, member, argsJson: r.argsJson });
      }
    }
    this.dropped += sb.takeDroppedNotifications();
  }

  dropped = 0;

  /** @param {number} callId */
  flushDropped(callId) {
    if (this.sb !== null) this.dropped += this.sb.takeDroppedNotifications();
    if (this.dropped === 0) return;
    this.send({ t: 'logsDropped', callId, count: this.dropped });
    this.dropped = 0;
  }
}

/** @type {import('./engine-wasm.js').ShimResult} */
const pendingResult = { code: QJS.PENDING, json: null, name: '', message: '', stack: '', reason: 0, detail: 0, path: null };

/**
 * A WebAssembly trap or a host stack overflow inside the engine: the
 * instance's state is unknown, so the runtime is dropped.
 * @param {Worker} w
 * @param {number} id
 * @param {unknown} e
 */
function broken(w, id, e) {
  w.fail(id, { reason: 'runtime-error', message: `the engine stopped unexpectedly: ${String(e)}` }, true);
}

if (parentPort !== null && workerData?.engineWorker === true) {
  const port = parentPort;
  const w = new Worker((m) => port.postMessage(m), /** @type {WebAssembly.Module} */ (workerData.module));
  port.on('message', (/** @type {ToWorker} */ msg) => {
    const id = msg.t === 'call' ? msg.id : msg.t === 'hostResult' ? msg.callId : 0;
    if (msg.nowMs !== undefined) w.nowMs = msg.nowMs;
    try {
      if (msg.t === 'load') w.load(msg);
      else if (msg.t === 'call') w.call(msg);
      else if (msg.t === 'hostResult') w.hostSettled(msg);
    } catch (e) {
      broken(w, id, e);
    }
  });
}
