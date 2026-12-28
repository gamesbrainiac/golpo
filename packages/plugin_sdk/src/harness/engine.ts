// The harness runner: runs a
// plugin bundle in the app's own engine, compiled to WebAssembly from the
// app's sandbox sources (engine-wasm.js), under the app's limits read from
// policy/limits.json, with the app's call sequence (engine-worker.js) and
// the app's fault vocabulary (packages/golpo_plugin_host/lib/src/runtime/
// runtime_errors.dart).
//
// Threading: every HarnessEngine owns one worker_threads worker, which owns
// one engine instance and one sandbox. The worker gets a 64 MiB machine stack
// so that the shim's own stack limit (the shadow stack in linear memory)
// always trips before V8's; see engine-worker.js. Limits are enforced where
// the app enforces them:
//   - heap, stack, CPU budget, value bytes/depth/items: inside the engine, by
//     the shim's C code (counting allocator, stack anchor, interrupt handler,
//     structural serializer and strict JSON reader);
//   - wall-clock deadlines of a load and of a call (pluginLoadDeadlineMs,
//     pluginCallDeadlineMs and the per-entry-point overrides): here, by
//     terminating the worker, which stops even a stuck engine;
//   - a fault that leaves the sandbox unusable frees it and the
//     next call loads the bundle again into a fresh engine, as
//     PluginRuntime.run does in the app.
//
// The host object: the host.log.* members are always installed (as notify
// members) and delivered to `onLog`; async members named in `hostMembers`
// are installed and answered by `onHostCall`. Other harness parts (mock host,
// fixtures, permissions) plug in there.
import { Worker } from 'node:worker_threads';
import { getLimits, type Limits } from '../policy/limits.js';
import type { Clock } from './clock.js';
import type { EngineIdentity } from './engine-wasm.js';
import { engineModule } from './engine-wasm.js';
import type { Fault, FromWorker, Thrown, ToWorker, WorkerLimits } from './engine-worker.js';

/** The worker's machine stack; see engine-worker.js for why it is large. */
export const ENGINE_WORKER_STACK_MB = 64;

/** The `reason` of a `plugin-fault`, as the app names it (runtime_errors.dart PluginFaultReason). */
export type PluginFaultReason =
  | 'cpu-limit'
  | 'timeout'
  | 'memory-limit'
  | 'output-limit'
  | 'invalid-output'
  | 'exception'
  | 'missing-entry-point'
  | 'invalid-descriptor'
  | 'unsupported-cipher'
  | 'runtime-error';

/** What a plugin threw: a genuine host.PluginError has an `origin` and its record's fields. */
export type PluginThrown = Thrown;

/** A `plugin-fault` with its reason, as the app reports it. */
export class PluginFault extends Error {
  override readonly name = 'PluginFault';
  readonly code = 'plugin-fault';
  readonly reason: PluginFaultReason;
  readonly entryPoint: string | undefined;
  readonly thrown: PluginThrown | undefined;
  /** The diagnostic text alone, as the app's PluginFault.message (may hold plugin-controlled text). */
  readonly detail: string;

  constructor(reason: PluginFaultReason, detail: string, entryPoint?: string, thrown?: PluginThrown) {
    super(`plugin-fault (${reason})${entryPoint === undefined ? '' : ` in ${entryPoint}`}${detail === '' ? '' : `: ${detail}`}`);
    this.reason = reason;
    this.detail = detail;
    this.entryPoint = entryPoint;
    this.thrown = thrown;
  }

  static from(fault: Fault): PluginFault {
    return new PluginFault(fault.reason as PluginFaultReason, fault.message, fault.entryPoint, fault.thrown);
  }
}

/** The error a host member rejects the plugin's promise with (becomes a host-made host.PluginError). */
export interface HostCallError {
  readonly code: string;
  readonly message?: string;
  readonly reason?: string;
  readonly retryAfterSeconds?: number;
}

/** Throw this from `onHostCall` to reject the plugin's promise with `error`. */
export class HostCallRejection extends Error {
  override readonly name = 'HostCallRejection';
  readonly error: HostCallError;

  constructor(error: HostCallError) {
    super(error.message ?? error.code);
    this.error = error;
  }
}

/** A host.log.* entry as the shim queued it (formatting and bounds are the mock host's job). */
export interface HarnessLogEntry {
  /** `log.debug`, `log.info`, `log.warn` or `log.error`. */
  readonly member: string;
  /** QJS.HOST_FLAG_* (truncated, fields dropped, refused). */
  readonly flags: number;
  readonly args: readonly unknown[];
  /** The call it belongs to (0: the bundle load). */
  readonly callId: number;
}

export interface HarnessEngineOptions {
  /** Entry points that must be global functions after the bundle is evaluated (checked at load). */
  readonly entryPoints?: readonly string[];
  /** Async host members to install (`fetch`, `storage.get`, ...), answered by `onHostCall`. */
  readonly hostMembers?: readonly string[];
  /** Read-only string members (`auth.callbackUrl`, ...), printable ASCII, as the app defines them. */
  readonly hostValues?: Readonly<Record<string, string>>;
  /** `host.apiVersion` (default `1.0`). */
  readonly apiVersion?: string;
  /**
   * Answers an async host member; throw HostCallRejection to reject the plugin's promise. `entryPoint` is the entry
   * point whose call made the request.
   */
  readonly onHostCall?: (member: string, args: readonly unknown[], entryPoint?: string) => unknown;
  /** Receives host.log.* entries and counts of dropped ones. */
  readonly onLog?: (entry: HarnessLogEntry) => void;
  readonly onLogsDropped?: (count: number, callId: number) => void;
  /** The limits (default: the SDK's policy/limits.json). Tests may pass a modified copy. */
  readonly limits?: Limits;
  /**
   * The time the plugin's `Date` sees (a MockClock, clock.ts). Read when the load starts, when each call starts and
   * with each host answer, so it stands still while plugin code runs. Default: real time. It does not move the CPU
   * budget or the load and call deadlines, which stay real.
   */
  readonly clock?: Clock;
}

/** `{ nowMs }` when the options have a clock, for a message to the worker. */
function clockField(options: HarnessEngineOptions): { nowMs?: number } {
  return options.clock === undefined ? {} : { nowMs: options.clock.now() };
}

/** The limits the worker applies, from limits.json. */
function workerLimits(limits: Limits): WorkerLimits {
  return {
    memoryBytes: limits.sandbox.pluginHeapLimitBytes,
    stackBytes: limits.sandbox.pluginStackLimitBytes,
    cpuBudgetMs: limits.watchdog.pluginCpuBudgetMs,
    maxJobsPerRun: limits.sandbox.pluginMaxJobsPerRun,
    maxErrorChars: limits.sandbox.maxWorkerErrorChars,
  };
}

interface Pending {
  readonly id: number;
  readonly resolve: (m: FromWorker) => void;
}

/** One worker with one sandbox and the bundle evaluated in it. */
class EngineWorker {
  private readonly worker: Worker;
  private pending: Pending | undefined;
  /** The last call sent to the worker. */
  private call: { readonly id: number; readonly entryPoint: string } | undefined;
  private dead: PluginFault | undefined;
  private readonly options: HarnessEngineOptions;
  identity: EngineIdentity | undefined;

  constructor(options: HarnessEngineOptions) {
    this.options = options;
    this.worker = new Worker(new URL('./engine-worker.js', import.meta.url), {
      workerData: { engineWorker: true, module: engineModule() },
      resourceLimits: { stackSizeMb: ENGINE_WORKER_STACK_MB },
      stdout: true,
      stderr: true,
    });
    this.worker.unref();
    this.worker.on('message', (m: FromWorker) => this.onMessage(m));
    this.worker.on('error', (e) => this.lost(`the engine worker failed: ${String(e)}`));
    this.worker.on('exit', () => this.lost('the engine worker exited'));
  }

  get alive(): boolean {
    return this.dead === undefined;
  }

  private lost(message: string): void {
    this.dead ??= new PluginFault('runtime-error', message);
    const p = this.pending;
    this.pending = undefined;
    p?.resolve({ t: 'error', id: p.id, fault: { reason: this.dead.reason, message: this.dead.detail }, fatal: true });
  }

  private onMessage(m: FromWorker): void {
    switch (m.t) {
      case 'log':
        this.options.onLog?.({ member: m.member, flags: m.flags, args: JSON.parse(m.argsJson) as unknown[], callId: m.callId });
        return;
      case 'logsDropped':
        this.options.onLogsDropped?.(m.count, m.callId);
        return;
      case 'host':
        void this.answerHost(m);
        return;
      default: {
        const p = this.pending;
        if (p === undefined || (m.t !== 'loaded' && m.id !== p.id)) return;
        this.pending = undefined;
        p.resolve(m);
      }
    }
  }

  private async answerHost(m: Extract<FromWorker, { t: 'host' }>): Promise<void> {
    const send = (ok: boolean, value: unknown): void => {
      if (this.alive) this.post({ t: 'hostResult', callId: m.callId, id: m.id, ok, json: JSON.stringify([value]), ...clockField(this.options) });
    };
    const onHostCall = this.options.onHostCall;
    if (onHostCall === undefined) {
      send(false, { code: 'plugin-fault', message: `the harness has no implementation of host.${m.member}` });
      return;
    }
    try {
      const entryPoint = this.call?.id === m.callId ? this.call.entryPoint : undefined;
      send(true, await onHostCall(m.member, JSON.parse(m.argsJson) as unknown[], entryPoint));
    } catch (e) {
      if (e instanceof HostCallRejection) send(false, e.error);
      else send(false, { code: 'plugin-fault', message: `host.${m.member} failed in the harness: ${String(e)}` });
    }
  }

  private post(m: ToWorker): void {
    if (m.t === 'call') this.call = { id: m.id, entryPoint: m.entryPoint };
    this.worker.postMessage(m);
  }

  /** Sends `m` and waits for its reply, terminating the worker at `deadlineMs`. */
  request(m: ToWorker, id: number, deadlineMs: number, onTimeout: () => PluginFault): Promise<FromWorker> {
    if (this.dead !== undefined) return Promise.reject(this.dead);
    return new Promise<FromWorker>((resolve) => {
      const timer = setTimeout(() => {
        const fault = onTimeout();
        this.dead = fault;
        this.pending = undefined;
        void this.worker.terminate();
        resolve({ t: 'error', id, fault: { reason: fault.reason, message: fault.detail }, fatal: true });
      }, deadlineMs);
      this.worker.ref();
      this.pending = {
        id,
        resolve: (reply) => {
          clearTimeout(timer);
          this.worker.unref();
          resolve(reply);
        },
      };
      this.post(m);
    });
  }

  async terminate(): Promise<void> {
    this.dead ??= new PluginFault('runtime-error', 'the engine was disposed');
    await this.worker.terminate();
  }
}

/**
 * A plugin bundle loaded in the harness engine. Create with
 * HarnessEngine.load; call entry points with call(); dispose() ends it.
 */
export class HarnessEngine {
  private readonly bundle: Uint8Array;
  private readonly options: HarnessEngineOptions;
  private readonly limits: Limits;
  private current: EngineWorker | undefined;
  private nextCallId = 1;
  private disposed = false;

  private constructor(bundle: Uint8Array, options: HarnessEngineOptions) {
    this.bundle = bundle;
    this.options = options;
    this.limits = options.limits ?? getLimits();
  }

  /**
   * Evaluates `bundle` in a fresh engine and checks the entry points.
   * Throws PluginFault (as the app's load: `exception`, `cpu-limit`,
   * `memory-limit`, `missing-entry-point`, `timeout`, `runtime-error`).
   */
  static async load(bundle: string | Uint8Array, options: HarnessEngineOptions = {}): Promise<HarnessEngine> {
    const bytes = typeof bundle === 'string' ? new TextEncoder().encode(bundle) : bundle;
    const engine = new HarnessEngine(bytes, options);
    await engine.ensureLoaded();
    return engine;
  }

  /** The engine identity the worker verified (shim API and quickjs-ng versions). */
  get identity(): EngineIdentity | undefined {
    return this.current?.identity;
  }

  /** Whether a runtime is loaded (false after a fault freed it, until the next call reloads). */
  get loaded(): boolean {
    return this.current?.alive === true;
  }

  private async ensureLoaded(): Promise<EngineWorker> {
    if (this.disposed) throw new PluginFault('runtime-error', 'the harness engine was disposed');
    if (this.current?.alive === true) return this.current;
    const w = new EngineWorker(this.options);
    this.current = w;
    const deadline = this.limits.watchdog.pluginLoadDeadlineMs;
    const reply = await w.request(
      {
        t: 'load',
        bundle: this.bundle,
        entryPoints: [...(this.options.entryPoints ?? [])],
        hostMembers: [...(this.options.hostMembers ?? [])],
        hostValues: { ...this.options.hostValues },
        apiVersion: this.options.apiVersion ?? '1.0',
        limits: workerLimits(this.limits),
        ...clockField(this.options),
      },
      0,
      deadline,
      () => new PluginFault('timeout', `the load did not finish within its ${deadline} ms deadline`),
    );
    if (reply.t === 'loaded') {
      w.identity = reply.identity;
      return w;
    }
    await w.terminate();
    if (reply.t === 'error') throw PluginFault.from(reply.fault);
    throw new PluginFault('runtime-error', `unexpected ${reply.t} reply to load`);
  }

  /**
   * Calls `entryPoint` with `args` (JSON values) and returns its result as
   * the app would receive it (the structural serializer's JSON, parsed), or
   * throws PluginFault. After a fault that freed the runtime, the next call
   * loads the bundle again into a fresh engine.
   */
  async call(entryPoint: string, args: readonly unknown[] = []): Promise<unknown> {
    const argsJson = JSON.stringify(args);
    const w = await this.ensureLoaded();
    const id = this.nextCallId++;
    const deadline = this.limits.watchdog.pluginCallDeadlinesMs[entryPoint] ?? this.limits.watchdog.pluginCallDeadlineMs;
    const reply = await w.request(
      { t: 'call', id, entryPoint, argsJson, ...clockField(this.options) },
      id,
      deadline,
      () => new PluginFault('timeout', `the call did not finish within its ${deadline} ms deadline`, entryPoint),
    );
    if (reply.t === 'result') return reply.json === null ? undefined : (JSON.parse(reply.json) as unknown);
    if (reply.t === 'error') {
      if (reply.fatal) await w.terminate();
      throw PluginFault.from(reply.fault);
    }
    throw new PluginFault('runtime-error', `unexpected ${reply.t} reply to a call`, entryPoint);
  }

  /** Stops the worker and frees the engine. */
  async dispose(): Promise<void> {
    this.disposed = true;
    const w = this.current;
    this.current = undefined;
    if (w !== undefined) await w.terminate();
  }
}
