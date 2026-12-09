/*
 * golpo_qjs.h: the hardened QuickJS sandbox shim (add-plugin-runtime design
 * D1 and D4, task 2.3).
 *
 * This header is the ONLY exported surface of the native library: every
 * quickjs-ng `JS_*` symbol is hidden (see hook/build.dart and
 * tool/check_exports.sh). Dart bindings are generated from this file with
 * ffigen; regenerate with `fvm dart run tool/ffigen.dart` from the package.
 *
 * ABI rules: no JSValue ever crosses this boundary (it is a 16-byte struct on
 * 64-bit targets but a NaN-boxed uint64 on armeabi-v7a). The API uses an
 * opaque sandbox pointer, fixed-width integers, size_t lengths and byte
 * buffers only.
 *
 * Threading: a sandbox is single-threaded. Every entry point except
 * golpo_qjs_flag_store / golpo_qjs_flag_load must be called by one thread at
 * a time (a Dart worker isolate); a concurrent second entry fails with
 * GOLPO_QJS_E_STATE. The cancel flag is the only memory another thread (the
 * watchdog isolate) touches, through golpo_qjs_flag_store.
 *
 * Sandbox contents (one runtime, one context, no shared mutable state
 * between sandboxes):
 *   present: the ECMAScript built-ins of JS_AddIntrinsicBaseObjects (Object,
 *     Function, Array, Number, Boolean, String, Symbol, BigInt, Math,
 *     Reflect, Iterator, Error and the native errors, DisposableStack,
 *     AsyncDisposableStack, globalThis, eval, parseInt, ..., queueMicrotask),
 *     Date, eval, RegExp, JSON, Proxy, Map/Set/WeakMap/WeakSet, ArrayBuffer,
 *     the typed arrays and DataView, Promise.
 *   never added: WeakRef, FinalizationRegistry (GC side channel), performance
 *     (high resolution timer), DOMException, atob/btoa (not ECMAScript), the
 *     quickjs-libc std/os modules (not compiled), a module loader, Atomics
 *     and SharedArrayBuffer (deleted right after the typed arrays, which add
 *     them; nothing else references them), WebAssembly (QuickJS has none),
 *     Error.prepareStackTrace / Error.stackTraceLimit /
 *     Error.captureStackTrace (V8 extensions that would let plugin code run
 *     while the engine builds an error, including the interrupt error).
 *   static `import` is a SyntaxError (scripts only) and dynamic `import()`
 *   rejects with "ReferenceError: could not load module".
 *
 * Limits (all enforced in C, outside the plugin's heap):
 *   memory: a counting allocator refuses any allocation beyond the limit and
 *     marks the sandbox faulted (GOLPO_QJS_E_MEMORY); JS_SetMemoryLimit is set
 *     25% above it as a second line (its "out of memory" error is
 *     uncatchable in quickjs-ng and is also reported as GOLPO_QJS_E_MEMORY).
 *   stack: JS_SetMaxStackSize, re-anchored at the calling thread's stack on
 *     every entry and clamped to that thread's real remaining stack.
 *   CPU: an interrupt handler polled by the interpreter (and the regexp
 *     engine) faults the sandbox when the cancel flag is non-zero or the CPU
 *     budget is spent. Once a sandbox has faulted, the handler interrupts all
 *     further JS at the next poll, so try/catch/finally, promise jobs and
 *     async functions cannot keep running; entry points then return
 *     GOLPO_QJS_E_FAULTED and the sandbox must be freed (design D4: never
 *     resume an interrupted runtime).
 */
#ifndef GOLPO_QJS_H
#define GOLPO_QJS_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Version of this C API; bump on any change to a signature or code. */
#define GOLPO_QJS_API_VERSION 1

/* Status codes (returned by entry points and stored in golpo_qjs_result.code). */
#define GOLPO_QJS_OK 0
/* The called function returned a promise that is still pending: run
 * golpo_qjs_run_pending_jobs, then golpo_qjs_poll_result. */
#define GOLPO_QJS_PENDING 1
/* The script threw (also syntax errors and rejected promises). The sandbox
 * stays usable. error_name/message/stack describe the thrown value. */
#define GOLPO_QJS_E_EXCEPTION 2
/* Faults: the sandbox is now unusable and must be freed. */
#define GOLPO_QJS_E_CANCELLED 3  /* the cancel flag was set */
#define GOLPO_QJS_E_CPU_BUDGET 4 /* the CPU budget was spent */
#define GOLPO_QJS_E_MEMORY 5     /* an allocation was refused */
#define GOLPO_QJS_E_STACK 6      /* stack overflow reached the host */
/* The sandbox faulted earlier; nothing ran. golpo_qjs_sandbox_fault tells
 * which fault. */
#define GOLPO_QJS_E_FAULTED 7
/* Caller errors; nothing ran and the sandbox is unchanged. */
#define GOLPO_QJS_E_INVALID_ARGUMENT 8
#define GOLPO_QJS_E_INVALID_HANDLE 9
/* golpo_qjs_call: no own data property of that name holding a function on
 * the global object (getters are never invoked to find out). */
#define GOLPO_QJS_E_NOT_FOUND 10
/* Wrong state: no call in flight for golpo_qjs_poll_result, or the sandbox
 * is already inside an entry point (re-entry or a second thread). */
#define GOLPO_QJS_E_STATE 11
/* Unexpected engine state; treat as a fault and free the sandbox. */
#define GOLPO_QJS_E_INTERNAL 12

/* golpo_qjs_eval flags. */
#define GOLPO_QJS_EVAL_STRICT 1 /* evaluate the script in strict mode */

/* Argument bounds checked by golpo_qjs_sandbox_new and the entry points. */
#define GOLPO_QJS_MIN_MEMORY_LIMIT ((size_t)1 << 20)  /* 1 MiB */
#define GOLPO_QJS_MAX_MEMORY_LIMIT ((size_t)1 << 30)  /* 1 GiB */
#define GOLPO_QJS_MIN_STACK_SIZE ((size_t)32 << 10)   /* 32 KiB */
#define GOLPO_QJS_MAX_STACK_SIZE ((size_t)8 << 20)    /* 8 MiB */
#define GOLPO_QJS_MAX_SOURCE_BYTES ((size_t)64 << 20) /* 64 MiB */
#define GOLPO_QJS_MAX_ARGS_BYTES ((size_t)64 << 20)   /* 64 MiB */
#define GOLPO_QJS_MAX_NAME_BYTES 256 /* function names and file names */
#define GOLPO_QJS_MAX_ARGS 64        /* elements of the arguments array */

/* Opaque sandbox: one QuickJS runtime with exactly one context. */
typedef struct golpo_qjs_sandbox golpo_qjs_sandbox;

/*
 * Outcome of an entry point. The caller allocates it; the shim overwrites
 * every field on entry (it never reads or frees what was there) and the
 * caller releases the buffers with golpo_qjs_result_free. Buffers are
 * malloc'd, UTF-8, and also NUL-terminated (the NUL is not counted in the
 * length). Error texts are truncated (name 128, message 4096, stack 16384
 * bytes) at a UTF-8 boundary.
 */
typedef struct golpo_qjs_result {
  /* Same value the entry point returned. */
  int32_t code;
  /* GOLPO_QJS_OK: the value as JSON, or NULL (length 0) when the value has
   * no JSON form (undefined, a function, a symbol). */
  char *json;
  size_t json_len;
  /* Errors: the thrown Error's `name` ("" for non-Error values and for
   * faults), its `message` (for a thrown primitive: its string form; for a
   * fault: a fixed description) and its `stack` text (may be empty). Read
   * from own data properties only (the name through the prototype chain,
   * stopping at proxies and accessors), so no plugin code runs. */
  char *error_name;
  size_t error_name_len;
  char *error_message;
  size_t error_message_len;
  char *error_stack;
  size_t error_stack_len;
} golpo_qjs_result;

/* Returns GOLPO_QJS_API_VERSION of the compiled library. */
int32_t golpo_qjs_api_version(void);

/*
 * Creates a sandbox with a heap limit of `memory_limit` bytes and a JS stack
 * limit of `max_stack_size` bytes (both within the bounds above).
 * `cancel_flag`, if not NULL, is a 4-byte aligned int32 owned by the caller
 * that must stay valid until golpo_qjs_sandbox_free returns; any non-zero
 * value interrupts the running script (GOLPO_QJS_E_CANCELLED). The CPU
 * budget starts at 0 (spent): call golpo_qjs_set_cpu_budget before running
 * code. Returns NULL on invalid arguments or when the runtime cannot be
 * created.
 */
golpo_qjs_sandbox *golpo_qjs_sandbox_new(size_t memory_limit,
                                         size_t max_stack_size,
                                         int32_t *cancel_flag);

/* Frees the sandbox and everything in it. Returns GOLPO_QJS_OK,
 * GOLPO_QJS_E_INVALID_HANDLE, or GOLPO_QJS_E_STATE when the sandbox is
 * inside an entry point on another thread (then nothing is freed). Freeing
 * the same pointer twice is undefined behaviour (best-effort detected). */
int32_t golpo_qjs_sandbox_free(golpo_qjs_sandbox *sandbox);

/* The sticky fault of the sandbox (GOLPO_QJS_E_CANCELLED, _CPU_BUDGET,
 * _MEMORY, _STACK or _INTERNAL), GOLPO_QJS_OK while healthy, or
 * GOLPO_QJS_E_INVALID_HANDLE. */
int32_t golpo_qjs_sandbox_fault(golpo_qjs_sandbox *sandbox);

/*
 * Starts a new CPU budget of `budget_us` microseconds (> 0) and resets the
 * time used to 0. Call it once per host call. Time is charged only while an
 * entry point (eval, call, run_pending_jobs, poll_result) runs, so time the
 * caller spends between entries (awaiting host services, a sign-in sheet)
 * is never charged: the budget is paused outside the engine. Measured with
 * the calling thread's CPU clock (CLOCK_THREAD_CPUTIME_ID), or the monotonic
 * clock where that is unavailable.
 */
int32_t golpo_qjs_set_cpu_budget(golpo_qjs_sandbox *sandbox,
                                 uint64_t budget_us);

/* CPU microseconds charged since the last golpo_qjs_set_cpu_budget (0 for
 * an invalid handle). */
uint64_t golpo_qjs_cpu_used_us(golpo_qjs_sandbox *sandbox);

/*
 * Evaluates `source_len` bytes of UTF-8 `source` as a classic script (never
 * a module) in the global scope. `filename` (`filename_len` bytes, at most
 * GOLPO_QJS_MAX_NAME_BYTES) labels stack traces. `flags` is 0 or
 * GOLPO_QJS_EVAL_STRICT. On GOLPO_QJS_OK, out->json is the completion value.
 */
int32_t golpo_qjs_eval(golpo_qjs_sandbox *sandbox, const char *source,
                       size_t source_len, const char *filename,
                       size_t filename_len, int32_t flags,
                       golpo_qjs_result *out);

/*
 * Calls the global function `name` (an own data property of the global
 * object; `let`/`const`/`class` bindings are not found) with `this`
 * undefined and the elements of `args_json` (`args_len` bytes of UTF-8 JSON
 * holding an array of at most GOLPO_QJS_MAX_ARGS elements) as arguments. The
 * arguments are built by the engine's C JSON parser, never by the plugin's
 * global `JSON`. A non-promise result, or a promise already settled, is
 * returned at once; a pending promise is kept by the sandbox (replacing any
 * earlier one) and GOLPO_QJS_PENDING is returned.
 */
int32_t golpo_qjs_call(golpo_qjs_sandbox *sandbox, const char *name,
                       size_t name_len, const char *args_json, size_t args_len,
                       golpo_qjs_result *out);

/*
 * Runs at most `max_jobs` (> 0) pending promise jobs, under the same cancel
 * flag, CPU budget and limits. Stores the number of jobs run in
 * *out_executed (may be NULL). GOLPO_QJS_OK when the queue is empty or
 * max_jobs ran; GOLPO_QJS_E_EXCEPTION when a job itself failed (the queue
 * keeps its remaining jobs); or a fault.
 */
int32_t golpo_qjs_run_pending_jobs(golpo_qjs_sandbox *sandbox,
                                   int32_t max_jobs, int32_t *out_executed,
                                   golpo_qjs_result *out);

/*
 * Settles the promise kept by golpo_qjs_call: GOLPO_QJS_PENDING while it is
 * pending; GOLPO_QJS_OK with its value, or GOLPO_QJS_E_EXCEPTION with its
 * rejection reason, once settled (the promise is then released);
 * GOLPO_QJS_E_STATE when no call is in flight.
 */
int32_t golpo_qjs_poll_result(golpo_qjs_sandbox *sandbox,
                              golpo_qjs_result *out);

/* Frees the buffers of `result` and zeroes it. Safe on a zeroed result and
 * on NULL. */
void golpo_qjs_result_free(golpo_qjs_result *result);

/* Atomic (sequentially consistent) store and load of a cancel flag. Safe
 * from any thread at any time while the flag is alive; never touches a
 * sandbox. Store 1 to cancel, 0 to re-arm. NULL is ignored (load returns
 * 0). */
void golpo_qjs_flag_store(int32_t *flag, int32_t value);
int32_t golpo_qjs_flag_load(int32_t *flag);

#ifdef __cplusplus
}
#endif

#endif /* GOLPO_QJS_H */
