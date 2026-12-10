// @ts-check
// The harness engine at the C API level (task REF-111): loads
// engine/golpo_qjs.wasm, the app's own sandbox shim (golpo_qjs.c) and the
// same patched quickjs-ng, compiled to WebAssembly by scripts/build-engine.sh,
// and wraps the shim's exported functions one to one, as the app's
// QuickJsSandbox (packages/golpo_plugin_host/lib/src/runtime/
// quickjs_sandbox.dart) wraps them over FFI. No rule of the sandbox is
// implemented here: limits, the global surface, the structural serializer and
// the strict JSON reader all run inside the wasm, in the shim's C code.
//
// Plain JavaScript (type-checked by tsc through checkJs) because the engine
// worker (engine-worker.js) loads it with no TypeScript transform.
//
// Ambient authority: the module is instantiated with exactly the WASI imports
// listed in ALLOWED_IMPORTS (checked by name; a module that declares any other
// import is refused): two clocks, an empty environment and file descriptors
// that do not exist. It has no file system, network, process or Node access.
//
// One EngineSandbox owns one WebAssembly instance (fixed linear memory, no
// growth) and the one shim sandbox in it. Everything is synchronous; a call
// returns when the shim does, which the CPU budget bounds.
import { readFileSync } from 'node:fs';
import { ENGINE_VERSION, QJS, SHIM_API_VERSION } from './engine-constants.g.js';

/** The packaged engine; the same relative path works from src/ and from dist/. */
export const ENGINE_FILE = new URL('../../engine/golpo_qjs.wasm', import.meta.url);

/** The engine could not be loaded or is not the one this SDK was built for. */
export class EngineLoadError extends Error {
  /** @param {string} message */
  constructor(message) {
    super(message);
    this.name = 'EngineLoadError';
  }
}

/** Thrown when the shim cannot create a sandbox (golpo_qjs_sandbox_new returned NULL). */
export class SandboxCreateError extends Error {
  /** @param {string} message */
  constructor(message) {
    super(message);
    this.name = 'SandboxCreateError';
  }
}

/**
 * What an engine reports about itself; compared with the generated constants at load.
 * @typedef {{ readonly shimApiVersion: number, readonly engineVersion: string }} EngineIdentity
 */

/**
 * The identity this SDK requires (engine-constants.g.js, generated from the C headers).
 * @type {EngineIdentity}
 */
export const EXPECTED_IDENTITY = Object.freeze({ shimApiVersion: SHIM_API_VERSION, engineVersion: ENGINE_VERSION });

/**
 * Throws EngineLoadError unless `actual` equals `expected` exactly. The
 * message names both sides and the fix.
 * @param {EngineIdentity} actual
 * @param {EngineIdentity} [expected]
 */
export function checkEngineIdentity(actual, expected = EXPECTED_IDENTITY) {
  const problems = [];
  if (actual.shimApiVersion !== expected.shimApiVersion) {
    problems.push(`shim API version ${actual.shimApiVersion}, expected ${expected.shimApiVersion}`);
  }
  if (actual.engineVersion !== expected.engineVersion) {
    problems.push(`quickjs-ng ${actual.engineVersion}, expected ${expected.engineVersion}`);
  }
  if (problems.length > 0) {
    throw new EngineLoadError(
      `the harness engine (engine/golpo_qjs.wasm) is not the app's engine: ${problems.join('; ')}. ` +
        'Rebuild it with `npm run build:engine` in packages/plugin_sdk.',
    );
  }
}

/** The WASI imports the module may declare, and nothing else. */
export const ALLOWED_IMPORTS = Object.freeze(['clock_time_get', 'environ_get', 'environ_sizes_get', 'fd_close', 'fd_write']);

// WASI errno values and clock ids.
const ERRNO_SUCCESS = 0;
const ERRNO_BADF = 8;
const ERRNO_INVAL = 28;
const CLOCK_REALTIME = 0;
const CLOCK_MONOTONIC = 1;
const CLOCK_THREAD_CPUTIME = 3;

/** Field names of golpo_wasm_layout, by index (engine/src/golpo_qjs_wasm.c). */
const LAYOUT_FIELDS = /** @type {const} */ ([
  'resultSize',
  'code',
  'json',
  'jsonLen',
  'name',
  'nameLen',
  'message',
  'messageLen',
  'stack',
  'stackLen',
  'reason',
  'detail',
  'path',
  'pathLen',
  'requestSize',
  'reqId',
  'reqMember',
  'reqKind',
  'reqFlags',
  'reqArgs',
  'reqArgsLen',
]);

/** @typedef {Record<(typeof LAYOUT_FIELDS)[number], number>} Layout */

/**
 * The shim's exports (golpo_qjs.h) plus the glue's (golpo_qjs_wasm.c).
 * Pointers and size_t are numbers (wasm32); uint64/int64 are bigints.
 * @typedef {object} ShimExports
 * @property {WebAssembly.Memory} memory
 * @property {() => void} _initialize
 * @property {() => number} golpo_qjs_api_version
 * @property {() => number} golpo_wasm_engine_version
 * @property {(size: number) => number} golpo_wasm_alloc
 * @property {(ptr: number) => void} golpo_wasm_free
 * @property {(field: number) => number} golpo_wasm_layout
 * @property {(memoryLimit: number, maxStack: number, cancelFlag: number) => number} golpo_qjs_sandbox_new
 * @property {(sb: number) => number} golpo_qjs_sandbox_free
 * @property {(sb: number) => number} golpo_qjs_sandbox_fault
 * @property {(sb: number, budgetUs: bigint) => number} golpo_qjs_set_cpu_budget
 * @property {(sb: number) => bigint} golpo_qjs_cpu_used_us
 * @property {(sb: number, src: number, srcLen: number, file: number, fileLen: number, flags: number, out: number) => number} golpo_qjs_eval
 * @property {(sb: number, name: number, nameLen: number, args: number, argsLen: number, out: number) => number} golpo_qjs_call
 * @property {(sb: number, name: number, nameLen: number, kind: number, out: number) => number} golpo_qjs_inspect_global
 * @property {(sb: number, max: number, executed: number, out: number) => number} golpo_qjs_run_pending_jobs
 * @property {(sb: number, out: number) => number} golpo_qjs_poll_result
 * @property {(out: number) => void} golpo_qjs_result_free
 * @property {(sb: number, name: number, nameLen: number, kind: number) => number} golpo_qjs_host_define
 * @property {(sb: number, name: number, nameLen: number, value: number, valueLen: number) => number} golpo_qjs_host_define_value
 * @property {(sb: number, version: number, versionLen: number, out: number) => number} golpo_qjs_host_install
 * @property {(sb: number, out: number) => number} golpo_qjs_host_next
 * @property {(out: number) => void} golpo_qjs_host_request_free
 * @property {(sb: number) => number} golpo_qjs_host_outstanding
 * @property {(sb: number) => bigint} golpo_qjs_host_take_dropped
 * @property {(sb: number, id: number, ok: number, json: number, len: number, out: number) => number} golpo_qjs_host_settle
 * @property {(sb: number) => number} golpo_qjs_abandon
 * @property {(flag: number, value: number) => void} golpo_qjs_flag_store
 */

/** @type {WebAssembly.Module | undefined} */
let compiled;

/**
 * Compiles the engine and checks its import list. Compiled once per thread;
 * a compiled module can be passed to a worker (it is cloneable).
 * @returns {WebAssembly.Module}
 */
export function engineModule() {
  if (compiled !== undefined) return compiled;
  let bytes;
  try {
    bytes = readFileSync(ENGINE_FILE);
  } catch {
    throw new EngineLoadError(`cannot read the harness engine at ${ENGINE_FILE.pathname}`);
  }
  const module = new WebAssembly.Module(bytes);
  checkImports(module);
  compiled = module;
  return module;
}

/**
 * Refuses a module that imports anything but ALLOWED_IMPORTS.
 * @param {WebAssembly.Module} module
 */
export function checkImports(module) {
  for (const imp of WebAssembly.Module.imports(module)) {
    if (imp.module !== 'wasi_snapshot_preview1' || imp.kind !== 'function' || !ALLOWED_IMPORTS.includes(imp.name)) {
      throw new EngineLoadError(`the harness engine imports ${imp.module}.${imp.name} (${imp.kind}), which is not allowed`);
    }
  }
}

/**
 * Outcome of one shim entry point (golpo_qjs_result), as SandboxResult in the app.
 * @typedef {object} ShimResult
 * @property {number} code a QJS.* status code
 * @property {string | null} json JSON text of the value on OK (null when it has no JSON form)
 * @property {string} name the thrown error's name ('' when absent)
 * @property {string} message
 * @property {string} stack
 * @property {number} reason QJS.REASON_* of a refused value
 * @property {number} detail QJS.DETAIL_* of an unsupported value
 * @property {string | null} path where the refused value was found
 */

/**
 * A request taken from the host bridge queue (golpo_qjs_host_request).
 * @typedef {object} HostRequestRecord
 * @property {number} id
 * @property {number} member index in definition order
 * @property {number} kind QJS.HOST_ASYNC or QJS.HOST_NOTIFY
 * @property {number} flags QJS.HOST_FLAG_* of a notify entry
 * @property {string} argsJson the arguments as a JSON array
 */

/** @typedef {'absent' | 'function' | 'accessor' | 'not-function'} GlobalKind */

/**
 * @typedef {object} SandboxLimitsInput
 * @property {number} memoryBytes heap limit (golpo_qjs_sandbox_new memory_limit)
 * @property {number} stackBytes JS stack limit (max_stack_size)
 * @property {number} cpuBudgetMs the first CPU budget
 */

const decoder = new TextDecoder('utf-8', { fatal: false });
const encoder = new TextEncoder();

/**
 * This thread's CPU time in microseconds where Node has a thread CPU clock
 * (process.threadCpuUsage, Node 23.9 and later), else undefined.
 * @returns {bigint | undefined}
 */
function threadCpuMicros() {
  const fn = /** @type {{ threadCpuUsage?: () => { user: number, system: number } }} */ (
    /** @type {unknown} */ (process)
  ).threadCpuUsage;
  if (typeof fn !== 'function') return undefined;
  const u = fn.call(process);
  return BigInt(Math.trunc(u.user + u.system));
}

/**
 * @param {Uint8Array} bytes
 * @param {number} ptr
 */
function readCString(bytes, ptr) {
  let end = ptr;
  while (end < bytes.length && bytes[end] !== 0) end++;
  return decoder.decode(bytes.subarray(ptr, end));
}

/**
 * One shim sandbox in its own WebAssembly instance. Free it with free();
 * after a WebAssembly trap or a host stack overflow inside the engine the
 * instance is broken and only free() may be called.
 */
export class EngineSandbox {
  /** @type {ShimExports} */ #x;
  /** @type {Layout} */ #layout;
  /** @type {number} */ #handle;
  /** @type {number} */ #cancelFlag;
  #freed = false;
  /** @type {unknown} */ #broken = undefined;

  /**
   * @param {ShimExports} x
   * @param {Layout} layout
   * @param {EngineIdentity} identity
   * @param {number} handle
   * @param {number} flag
   */
  constructor(x, layout, identity, handle, flag) {
    this.#x = x;
    this.#layout = layout;
    this.identity = identity;
    this.#handle = handle;
    this.#cancelFlag = flag;
  }

  /**
   * Instantiates the engine, checks its identity (shim API and quickjs-ng
   * versions) and creates a sandbox with `limits`. `options.expected`
   * exists for the version check's own test; `options.module` passes a
   * module compiled elsewhere (a worker receives the main thread's).
   * Throws EngineLoadError or SandboxCreateError.
   * @param {SandboxLimitsInput} limits
   * `options.realtimeMs` answers the engine's CLOCK_REALTIME (the plugin's
   * `Date`) in epoch milliseconds; the default is real time. The monotonic
   * and CPU clocks (watchdog, CPU budget) are always real.
   * @param {{ expected?: EngineIdentity, module?: WebAssembly.Module, realtimeMs?: () => number }} [options]
   * @returns {EngineSandbox}
   */
  static create(limits, options = {}) {
    const module = options.module ?? engineModule();
    const realtimeMs = options.realtimeMs ?? Date.now;
    checkImports(module);
    /** @type {WebAssembly.Memory | undefined} */
    let memory;
    const mem = () => {
      if (memory === undefined) throw new EngineLoadError('engine memory used before instantiation');
      return new DataView(memory.buffer);
    };
    const wasi = {
      /** @param {number} id @param {bigint} _precision @param {number} out */
      clock_time_get(id, _precision, out) {
        let ns;
        if (id === CLOCK_REALTIME) ns = BigInt(Math.trunc(realtimeMs())) * 1_000_000n;
        else if (id === CLOCK_MONOTONIC) ns = process.hrtime.bigint();
        else if (id === CLOCK_THREAD_CPUTIME) {
          // The shim's CPU budget clock. Where Node has no thread CPU clock
          // the shim falls back to the monotonic clock (golpo_qjs.h).
          const us = threadCpuMicros();
          if (us === undefined) return ERRNO_INVAL;
          ns = us * 1000n;
        } else return ERRNO_INVAL;
        mem().setBigUint64(out, ns, true);
        return ERRNO_SUCCESS;
      },
      /** @param {number} count @param {number} size */
      environ_sizes_get(count, size) {
        mem().setUint32(count, 0, true);
        mem().setUint32(size, 0, true);
        return ERRNO_SUCCESS;
      },
      environ_get() {
        return ERRNO_SUCCESS;
      },
      fd_write() {
        return ERRNO_BADF;
      },
      fd_close() {
        return ERRNO_BADF;
      },
    };
    const instance = new WebAssembly.Instance(module, { wasi_snapshot_preview1: wasi });
    const x = /** @type {ShimExports} */ (/** @type {unknown} */ (instance.exports));
    memory = x.memory;
    x._initialize();

    /** @type {EngineIdentity} */
    const identity = {
      shimApiVersion: x.golpo_qjs_api_version(),
      engineVersion: readCString(new Uint8Array(memory.buffer), x.golpo_wasm_engine_version()),
    };
    checkEngineIdentity(identity, options.expected);

    /** @type {Record<string, number>} */
    const layout = {};
    LAYOUT_FIELDS.forEach((name, i) => {
      layout[name] = x.golpo_wasm_layout(i);
    });
    const flag = x.golpo_wasm_alloc(4);
    new DataView(memory.buffer).setInt32(flag, 0, true);
    const handle = x.golpo_qjs_sandbox_new(limits.memoryBytes, limits.stackBytes, flag);
    if (handle === 0) throw new SandboxCreateError('golpo_qjs_sandbox_new failed (limits out of bounds?)');
    const sb = new EngineSandbox(x, /** @type {Layout} */ (layout), identity, handle, flag);
    if (sb.setBudgetMs(limits.cpuBudgetMs) !== QJS.OK) {
      sb.free();
      throw new SandboxCreateError('golpo_qjs_set_cpu_budget failed');
    }
    return sb;
  }

  /** Bytes of the instance's (fixed) linear memory. */
  get linearMemoryBytes() {
    return this.#x.memory.buffer.byteLength;
  }

  /** Why the instance cannot be used any more (a trap), or undefined. */
  get broken() {
    return this.#broken;
  }

  get isFreed() {
    return this.#freed;
  }

  /**
   * Runs a wasm call; a trap or host stack overflow marks the instance
   * broken (its state is unknown, so it is never entered again) and rethrows.
   * @template T
   * @param {() => T} fn
   * @returns {T}
   */
  #guard(fn) {
    if (this.#freed) throw new Error('the sandbox was freed');
    if (this.#broken !== undefined) throw new Error('the engine instance trapped and cannot be used');
    try {
      return fn();
    } catch (e) {
      this.#broken = e;
      throw e;
    }
  }

  #bytes() {
    return new Uint8Array(this.#x.memory.buffer);
  }

  #view() {
    return new DataView(this.#x.memory.buffer);
  }

  /** @param {number} size */
  #alloc(size) {
    const ptr = this.#x.golpo_wasm_alloc(size);
    if (ptr === 0) throw new Error('the engine has no memory left for a host buffer');
    return ptr;
  }

  /** @param {number} ptr @param {number} len @returns {string | null} */
  #text(ptr, len) {
    if (ptr === 0) return null;
    return decoder.decode(this.#bytes().subarray(ptr, ptr + len));
  }

  /**
   * @param {(out: number) => number} entry
   * @returns {ShimResult}
   */
  #run(entry) {
    const L = this.#layout;
    const out = this.#alloc(L.resultSize);
    this.#bytes().fill(0, out, out + L.resultSize);
    try {
      const code = entry(out);
      const v = this.#view();
      /** @param {number} off */
      const u32 = (off) => v.getUint32(out + off, true);
      /** @param {number} off */
      const i32 = (off) => v.getInt32(out + off, true);
      if (i32(L.code) !== code) throw new Error(`result code ${i32(L.code)} != returned ${code}`);
      return {
        code,
        json: this.#text(u32(L.json), u32(L.jsonLen)),
        name: this.#text(u32(L.name), u32(L.nameLen)) ?? '',
        message: this.#text(u32(L.message), u32(L.messageLen)) ?? '',
        stack: this.#text(u32(L.stack), u32(L.stackLen)) ?? '',
        reason: i32(L.reason),
        detail: i32(L.detail),
        path: this.#text(u32(L.path), u32(L.pathLen)),
      };
    } finally {
      this.#x.golpo_qjs_result_free(out);
      this.#x.golpo_wasm_free(out);
    }
  }

  /**
   * Runs `entry` with UTF-8 copies of `strings` in engine memory, passed as
   * pointer, length pairs.
   * @template T
   * @param {readonly (string | Uint8Array)[]} strings
   * @param {(args: number[]) => T} entry
   * @returns {T}
   */
  #withStrings(strings, entry) {
    /** @type {number[]} */
    const ptrs = [];
    /** @type {number[]} */
    const flat = [];
    try {
      for (const s of strings) {
        const data = typeof s === 'string' ? encoder.encode(s) : s;
        const ptr = this.#alloc(data.length === 0 ? 1 : data.length);
        this.#bytes().set(data, ptr);
        ptrs.push(ptr);
        flat.push(ptr, data.length);
      }
      return entry(flat);
    } finally {
      for (const p of ptrs) this.#x.golpo_wasm_free(p);
    }
  }

  /**
   * Starts a new CPU budget of `ms` milliseconds (status code).
   * @param {number} ms
   */
  setBudgetMs(ms) {
    return this.#guard(() =>
      this.#x.golpo_qjs_set_cpu_budget(this.#handle, BigInt(Math.max(1, Math.round(ms * 1000)))),
    );
  }

  /** CPU microseconds charged since the last budget was set. */
  get cpuUsedUs() {
    return this.#guard(() => Number(this.#x.golpo_qjs_cpu_used_us(this.#handle)));
  }

  /** The sticky fault (QJS.OK while healthy). */
  get fault() {
    return this.#guard(() => this.#x.golpo_qjs_sandbox_fault(this.#handle));
  }

  /**
   * Evaluates `source` as a classic script (strict by default, as the app
   * loads bundles; file name `bundle.js` as in the app).
   * @param {string | Uint8Array} source
   * @param {{ file?: string, strict?: boolean }} [options]
   * @returns {ShimResult}
   */
  eval(source, options = {}) {
    const file = options.file ?? 'bundle.js';
    const flags = (options.strict ?? true) ? QJS.EVAL_STRICT : 0;
    return this.#guard(() =>
      this.#withStrings([source, file], ([s = 0, sl = 0, f = 0, fl = 0]) =>
        this.#run((out) => this.#x.golpo_qjs_eval(this.#handle, s, sl, f, fl, flags, out)),
      ),
    );
  }

  /**
   * Calls the global function `name` with a JSON array of arguments.
   * @param {string} name
   * @param {string} [argsJson]
   * @returns {ShimResult}
   */
  call(name, argsJson = '[]') {
    return this.#guard(() =>
      this.#withStrings([name, argsJson], ([n = 0, nl = 0, a = 0, al = 0]) =>
        this.#run((out) => this.#x.golpo_qjs_call(this.#handle, n, nl, a, al, out)),
      ),
    );
  }

  /**
   * Classifies the global `name` without running plugin code.
   * @param {string} name
   * @returns {[ShimResult, GlobalKind]}
   */
  inspectGlobal(name) {
    return this.#guard(() =>
      this.#withStrings([name], ([n = 0, nl = 0]) => {
        const kindPtr = this.#alloc(4);
        try {
          this.#view().setInt32(kindPtr, QJS.GLOBAL_ABSENT, true);
          const r = this.#run((out) => this.#x.golpo_qjs_inspect_global(this.#handle, n, nl, kindPtr, out));
          const k = this.#view().getInt32(kindPtr, true);
          /** @type {GlobalKind} */
          const kind =
            k === QJS.GLOBAL_FUNCTION
              ? 'function'
              : k === QJS.GLOBAL_ACCESSOR
                ? 'accessor'
                : k === QJS.GLOBAL_NOT_FUNCTION
                  ? 'not-function'
                  : 'absent';
          return /** @type {[ShimResult, GlobalKind]} */ ([r, kind]);
        } finally {
          this.#x.golpo_wasm_free(kindPtr);
        }
      }),
    );
  }

  /**
   * Runs up to `max` pending jobs; returns the result and the count run.
   * @param {number} max
   * @returns {[ShimResult, number]}
   */
  runJobs(max) {
    return this.#guard(() => {
      const executed = this.#alloc(4);
      try {
        this.#view().setInt32(executed, 0, true);
        const r = this.#run((out) => this.#x.golpo_qjs_run_pending_jobs(this.#handle, max, executed, out));
        return /** @type {[ShimResult, number]} */ ([r, this.#view().getInt32(executed, true)]);
      } finally {
        this.#x.golpo_wasm_free(executed);
      }
    });
  }

  /**
   * Settles the promise kept by call().
   * @returns {ShimResult}
   */
  poll() {
    return this.#guard(() => this.#run((out) => this.#x.golpo_qjs_poll_result(this.#handle, out)));
  }

  /**
   * Defines host member `name` of `kind` (QJS.HOST_ASYNC or QJS.HOST_NOTIFY)
   * before installHost (status code).
   * @param {string} name
   * @param {number} kind
   * @returns {number}
   */
  defineHost(name, kind) {
    return this.#guard(() =>
      this.#withStrings([name], ([n = 0, nl = 0]) => this.#x.golpo_qjs_host_define(this.#handle, n, nl, kind)),
    );
  }

  /**
   * Defines the read-only string member `name` (such as `auth.callbackUrl`)
   * with `value` (printable ASCII) before installHost (status code).
   * @param {string} name
   * @param {string} value
   * @returns {number}
   */
  defineHostValue(name, value) {
    return this.#guard(() =>
      this.#withStrings([name, value], ([n = 0, nl = 0, v = 0, vl = 0]) =>
        this.#x.golpo_qjs_host_define_value(this.#handle, n, nl, v, vl),
      ),
    );
  }

  /**
   * Installs the frozen `host` global with the defined members,
   * `host.apiVersion` and `host.PluginError`, before any plugin code runs.
   * @param {string} apiVersion
   * @returns {ShimResult}
   */
  installHost(apiVersion) {
    return this.#guard(() =>
      this.#withStrings([apiVersion], ([v = 0, vl = 0]) =>
        this.#run((out) => this.#x.golpo_qjs_host_install(this.#handle, v, vl, out)),
      ),
    );
  }

  /**
   * Takes the oldest queued host request, or null when there is none.
   * @returns {HostRequestRecord | null}
   */
  nextHostRequest() {
    return this.#guard(() => {
      const L = this.#layout;
      const out = this.#alloc(L.requestSize);
      this.#bytes().fill(0, out, out + L.requestSize);
      try {
        if (this.#x.golpo_qjs_host_next(this.#handle, out) !== QJS.OK) return null;
        const v = this.#view();
        return {
          id: v.getUint32(out + L.reqId, true),
          member: v.getInt32(out + L.reqMember, true),
          kind: v.getInt32(out + L.reqKind, true),
          flags: v.getInt32(out + L.reqFlags, true),
          argsJson: this.#text(v.getUint32(out + L.reqArgs, true), v.getUint32(out + L.reqArgsLen, true)) ?? '[]',
        };
      } finally {
        this.#x.golpo_qjs_host_request_free(out);
        this.#x.golpo_wasm_free(out);
      }
    });
  }

  /** Async host requests not yet settled or abandoned. */
  get hostOutstanding() {
    return this.#guard(() => this.#x.golpo_qjs_host_outstanding(this.#handle));
  }

  /** Notify entries dropped since the last read (resets the count). */
  takeDroppedNotifications() {
    return this.#guard(() => {
      const n = Number(this.#x.golpo_qjs_host_take_dropped(this.#handle));
      return n < 0 ? 0 : n;
    });
  }

  /**
   * Settles taken host request `id`: resolves with the single value of the
   * JSON array `json` when `ok`, else rejects with an error built from the
   * single object in it.
   * @param {number} id
   * @param {boolean} ok
   * @param {string} json
   * @returns {ShimResult}
   */
  settleHost(id, ok, json) {
    return this.#guard(() =>
      this.#withStrings([json], ([j = 0, jl = 0]) =>
        this.#run((out) => this.#x.golpo_qjs_host_settle(this.#handle, id, ok ? 1 : 0, j, jl, out)),
      ),
    );
  }

  /** Drops the kept call promise and every outstanding host request (status code). */
  abandon() {
    return this.#guard(() => this.#x.golpo_qjs_abandon(this.#handle));
  }

  /** Sets the cancel flag: running code is interrupted at its next poll. */
  cancel() {
    this.#guard(() => this.#x.golpo_qjs_flag_store(this.#cancelFlag, 1));
  }

  /** Frees the sandbox (once). A broken instance is simply dropped. */
  free() {
    if (this.#freed) return QJS.OK;
    this.#freed = true;
    if (this.#broken !== undefined) return QJS.OK;
    return this.#x.golpo_qjs_sandbox_free(this.#handle);
  }
}
