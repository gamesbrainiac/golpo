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
 *     Exceeding it marks the sandbox faulted (GOLPO_QJS_E_STACK) the moment
 *     the engine raises its error, which a local engine patch makes
 *     uncatchable (tools/quickjs/patches): no catch or finally block runs.
 *   CPU: an interrupt handler polled by the interpreter (and the regexp
 *     engine) faults the sandbox when the cancel flag is non-zero or the CPU
 *     budget is spent. Once a sandbox has faulted, the handler interrupts all
 *     further JS at the next poll, so try/catch/finally, promise jobs and
 *     async functions cannot keep running; entry points then return
 *     GOLPO_QJS_E_FAULTED and the sandbox must be freed (design D4: never
 *     resume an interrupted runtime).
 *
 * Values leaving the sandbox (results of eval, call and poll_result) are
 * converted by a structural serializer written against the engine's C API,
 * never by JSON.stringify, so that NO plugin code runs while a value is
 * read (no getter, setter, toJSON, valueOf, Symbol.toPrimitive or Proxy
 * trap):
 *   accepted: null, true/false, finite numbers, strings (well-formed
 *     UTF-16), arrays whose prototype is the realm's intrinsic
 *     Array.prototype, and objects whose prototype is the intrinsic
 *     Object.prototype or null. A top-level undefined gives json NULL.
 *   objects: only OWN, ENUMERABLE, STRING-keyed properties, read through
 *     property descriptors, in the engine's own-key order (integer keys
 *     ascending, then insertion order). Non-enumerable properties are
 *     skipped unread. A property holding undefined is omitted. A getter or setter is GOLPO_QJS_REASON_ACCESSOR;
 *     an enumerable symbol key is UNSUPPORTED_TYPE/SYMBOL_KEY.
 *   arrays: exactly the indices 0..length-1, read as own data properties;
 *     a missing index (hole) is UNSUPPORTED_TYPE/ARRAY_HOLE, undefined is
 *     UNSUPPORTED_TYPE/UNDEFINED; other own properties of an array are
 *     ignored unread. The length is checked against the item limit before
 *     any element is read.
 *   refused: Proxy objects (also revoked) before any trap can fire
 *     (PROXY); functions, symbols, BigInt, NaN and +-Infinity, every other
 *     object kind (Date, RegExp, Map, Set, WeakMap, ArrayBuffer, typed
 *     arrays, DataView, Promise, Error, boxed primitives, arguments) and
 *     objects with any other prototype (UNSUPPORTED_TYPE); an object that
 *     is its own ancestor (CYCLE; the same object reached twice without a
 *     cycle is allowed and written twice); strings with a lone surrogate
 *     (INVALID_STRING).
 *   numbers: written as ECMAScript Number::toString does (so 1.0 is "1",
 *     -0 is "0", 1e21 is "1e+21"); JSON has no integer/float distinction.
 *   limits, checked while walking and before anything is allocated for
 *     them: output at most GOLPO_QJS_MAX_VALUE_BYTES (TOO_LARGE); at most
 *     GOLPO_QJS_MAX_VALUE_DEPTH nested containers, the outermost counting 1
 *     (TOO_DEEP); at most GOLPO_QJS_MAX_VALUE_ITEMS array elements (holes
 *     included) summed over the whole value (TOO_MANY_ITEMS; object
 *     properties do not count). An object's enumerable own keys are
 *     counted before they are listed and refused as TOO_LARGE when more
 *     than (remaining output bytes - 1) / 5 (each property costs at least
 *     5 bytes; omitted undefined-valued properties are charged too). The
 *     walk also polls the cancel flag and CPU budget every 64 values and
 *     properties.
 *
 * Values entering the sandbox (golpo_qjs_call arguments) are read by the
 * shim's own strict JSON reader (RFC 8259; no BOM, no duplicate keys, no
 * lone surrogate escapes, valid UTF-8, finite numbers) and created directly
 * with define-own-property semantics on objects whose prototype is the
 * intrinsic Object.prototype and arrays from the intrinsic Array.prototype.
 * Setters or getters a plugin planted on Object.prototype or Array.prototype
 * (indices and `__proto__` included) never run; a `__proto__` key becomes an
 * own data property. The same byte, depth and array-element limits apply
 * (the arguments array itself does not count towards depth or items).
 */
#ifndef GOLPO_QJS_H
#define GOLPO_QJS_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Version of this C API; bump on any change to a signature or code. */
#define GOLPO_QJS_API_VERSION 7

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
/* The engine's stack limit was exceeded anywhere (a call, a getter, a
 * conversion, a proxy trap, JSON, the parser, the regexp compiler). Since
 * API version 6 this is uncatchable, like the memory fault: plugin code
 * cannot catch it, no finally block runs, and an overflow a builtin turns
 * into a rejection still faults the sandbox. golpo_qjs_sandbox_new's
 * max_stack_size is that limit (clamped to the thread's free stack). */
#define GOLPO_QJS_E_STACK 6
/* The sandbox faulted earlier; nothing ran. golpo_qjs_sandbox_fault tells
 * which fault. */
#define GOLPO_QJS_E_FAULTED 7
/* Caller errors; nothing ran and the sandbox is unchanged. */
#define GOLPO_QJS_E_INVALID_ARGUMENT 8
#define GOLPO_QJS_E_INVALID_HANDLE 9
/* golpo_qjs_call: no own data property of that name holding a function on
 * the global object (getters are never invoked to find out). */
#define GOLPO_QJS_E_NOT_FOUND 10
/* Wrong state: no call in flight for golpo_qjs_poll_result, the sandbox
 * is already inside an entry point (re-entry or a second thread), or the
 * host bridge is defined or installed after plugin code ran. */
#define GOLPO_QJS_E_STATE 11
/* Unexpected engine state; treat as a fault and free the sandbox. */
#define GOLPO_QJS_E_INTERNAL 12
/* The value produced by the script was refused by the structural serializer
 * (see "Values leaving the sandbox" below). NOT a fault: nothing of the value
 * was returned, no plugin code ran, and the sandbox stays usable.
 * golpo_qjs_result.reason, .detail and .error_path say why and where. */
#define GOLPO_QJS_E_REJECTED 13

/* golpo_qjs_result.reason: why a value was refused (GOLPO_QJS_E_REJECTED for
 * values leaving the sandbox, GOLPO_QJS_E_INVALID_ARGUMENT for host JSON
 * arguments). GOLPO_QJS_REASON_NONE for every other outcome. */
#define GOLPO_QJS_REASON_NONE 0
#define GOLPO_QJS_REASON_ACCESSOR 1         /* a property has a getter/setter */
#define GOLPO_QJS_REASON_PROXY 2            /* a Proxy (also a revoked one) */
#define GOLPO_QJS_REASON_UNSUPPORTED_TYPE 3 /* see golpo_qjs_result.detail */
#define GOLPO_QJS_REASON_CYCLE 4            /* an object contains itself */
#define GOLPO_QJS_REASON_TOO_DEEP 5         /* > GOLPO_QJS_MAX_VALUE_DEPTH */
#define GOLPO_QJS_REASON_TOO_MANY_ITEMS 6   /* > GOLPO_QJS_MAX_VALUE_ITEMS
                                             * array elements */
#define GOLPO_QJS_REASON_TOO_LARGE 7        /* > GOLPO_QJS_MAX_VALUE_BYTES */
#define GOLPO_QJS_REASON_INVALID_STRING 8   /* lone surrogate / bad UTF-8 */
#define GOLPO_QJS_REASON_MALFORMED_JSON 9   /* arguments only: not strict JSON */
#define GOLPO_QJS_REASON_DUPLICATE_KEY 10   /* arguments only: repeated key */

/* golpo_qjs_result.detail for GOLPO_QJS_REASON_UNSUPPORTED_TYPE: which kind
 * of value was found (error_message also names it, with the class name of
 * an exotic object). */
#define GOLPO_QJS_DETAIL_NONE 0
#define GOLPO_QJS_DETAIL_UNDEFINED 1   /* undefined as an array element */
#define GOLPO_QJS_DETAIL_FUNCTION 2    /* any callable object */
#define GOLPO_QJS_DETAIL_SYMBOL 3      /* a symbol value */
#define GOLPO_QJS_DETAIL_SYMBOL_KEY 4  /* an enumerable symbol-keyed property */
#define GOLPO_QJS_DETAIL_BIGINT 5
#define GOLPO_QJS_DETAIL_NON_FINITE 6  /* NaN, Infinity or -Infinity */
#define GOLPO_QJS_DETAIL_ARRAY_HOLE 7  /* a missing index below length */
#define GOLPO_QJS_DETAIL_EXOTIC 8      /* Date, Map, Error, typed array, ... */
#define GOLPO_QJS_DETAIL_PROTOTYPE 9   /* object or array with a foreign
                                        * prototype (class instance) */
#define GOLPO_QJS_DETAIL_UNLISTABLE 10 /* own keys could not be listed */

/* golpo_qjs_inspect_global kinds (API version 3): what an own property of
 * the global object holds, found exactly as golpo_qjs_call finds a function
 * and without running any plugin code. */
#define GOLPO_QJS_GLOBAL_ABSENT 0       /* no own property of that name */
#define GOLPO_QJS_GLOBAL_FUNCTION 1     /* a data property holding a callable
                                         * value: golpo_qjs_call can call it */
#define GOLPO_QJS_GLOBAL_ACCESSOR 2     /* a getter/setter (never invoked) */
#define GOLPO_QJS_GLOBAL_NOT_FUNCTION 3 /* a data property holding anything
                                         * else */

/* golpo_qjs_eval flags. */
#define GOLPO_QJS_EVAL_STRICT 1 /* evaluate the script in strict mode */

/* Argument bounds checked by golpo_qjs_sandbox_new and the entry points. */
#define GOLPO_QJS_MIN_MEMORY_LIMIT ((size_t)1 << 20)  /* 1 MiB */
#define GOLPO_QJS_MAX_MEMORY_LIMIT ((size_t)1 << 30)  /* 1 GiB */
#define GOLPO_QJS_MIN_STACK_SIZE ((size_t)32 << 10)   /* 32 KiB */
#define GOLPO_QJS_MAX_STACK_SIZE ((size_t)8 << 20)    /* 8 MiB */
#define GOLPO_QJS_MAX_SOURCE_BYTES ((size_t)64 << 20) /* 64 MiB */
/* Limits of a value crossing the boundary, in either direction (plugin-
 * sandbox spec "Output size limit"; mirrored in lib/src/policy.dart). */
#define GOLPO_QJS_MAX_VALUE_BYTES ((size_t)2 << 20) /* 2 MiB of JSON text */
#define GOLPO_QJS_MAX_VALUE_DEPTH 32   /* nested arrays/objects */
#define GOLPO_QJS_MAX_VALUE_ITEMS 5000 /* array elements, whole value */
#define GOLPO_QJS_MAX_ARGS_BYTES GOLPO_QJS_MAX_VALUE_BYTES
/* Longest golpo_qjs_result.error_path, in bytes (ASCII). */
#define GOLPO_QJS_MAX_PATH_BYTES 512
#define GOLPO_QJS_MAX_NAME_BYTES 256 /* function names and file names */
#define GOLPO_QJS_MAX_ARGS 64        /* elements of the arguments array */

/* Host bridge bounds (API version 4; see "Host bridge" below). */
#define GOLPO_QJS_MAX_HOST_MEMBERS 32     /* members per sandbox */
#define GOLPO_QJS_MAX_HOST_NAME_BYTES 64  /* "name" or "namespace.name" */
#define GOLPO_QJS_MAX_HOST_PENDING 64     /* async requests not yet settled */
#define GOLPO_QJS_MAX_NOTIFY_QUEUED 256   /* notify entries not yet taken */
/* JSON bytes of all requests not yet taken (async and notify). */
#define GOLPO_QJS_MAX_HOST_QUEUED_BYTES ((size_t)4 << 20)
/* One notify entry's arguments, serialised, and its message text. */
#define GOLPO_QJS_MAX_NOTIFY_BYTES ((size_t)16 << 10)
#define GOLPO_QJS_NOTIFY_TEXT_BYTES ((size_t)8 << 10)
/* The error-taxonomy record of a thrown PluginError (golpo_qjs_result.json). */
#define GOLPO_QJS_MAX_THROWN_DETAIL_BYTES ((size_t)1 << 10)

/* Host member kinds. */
#define GOLPO_QJS_HOST_ASYNC 0  /* returns a promise the host settles */
#define GOLPO_QJS_HOST_NOTIFY 1 /* fire and forget (logging); returns
                                 * undefined */
#define GOLPO_QJS_HOST_VALUE 2  /* a read-only string (API version 7;
                                 * golpo_qjs_host_define_value) */
/* Longest GOLPO_QJS_HOST_VALUE string, in bytes (printable ASCII). */
#define GOLPO_QJS_MAX_HOST_VALUE_BYTES 256

/* golpo_qjs_host_request.flags of a notify entry. */
#define GOLPO_QJS_HOST_FLAG_TRUNCATED 1      /* message cut to
                                              * GOLPO_QJS_NOTIFY_TEXT_BYTES */
#define GOLPO_QJS_HOST_FLAG_FIELDS_DROPPED 2 /* the second argument did not
                                              * fit or was refused */
#define GOLPO_QJS_HOST_FLAG_REFUSED 4        /* the message itself was
                                              * refused; args_json is [] */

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
  /* GOLPO_QJS_OK: the value as compact UTF-8 JSON, or NULL (length 0) when
   * the value is undefined. GOLPO_QJS_E_EXCEPTION (API version 5): for a
   * thrown `host.PluginError` (see "PluginError" below), a JSON object
   * with `origin` ("plugin", or "host" for an error the host created) and,
   * when present, `code` and `reason` (strings of at most 64 bytes; longer
   * ones are left out) and `retryAfterSeconds` (a finite number), and
   * (host API 1.2) `preparing` when the plugin gave that option: an object
   * with `provider` (a string of at most 160 bytes), `stage` (a string of
   * at most 64 bytes) and `progress` (a finite number), each only when
   * present and of that type (a detail that would not fit is left out
   * before any other field), read from
   * the instance's record and never from its properties; NULL for every
   * other thrown value, including Errors with their own `code`. For a
   * PluginError, error_name is "PluginError" and error_message and
   * error_stack come from the record too. */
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
  /* GOLPO_QJS_E_REJECTED and GOLPO_QJS_E_INVALID_ARGUMENT (host JSON): a
   * GOLPO_QJS_REASON_* code, a GOLPO_QJS_DETAIL_* code, and the path of the
   * offending value, e.g. `$.items[3].title` or `$["a b"]` (`$` is the
   * returned value, or the arguments array for host JSON). The path is
   * printable ASCII only: plugin-controlled keys are cut to 64 bytes and
   * every other character is escaped as \uXXXX; the whole path is cut to
   * GOLPO_QJS_MAX_PATH_BYTES, ending in "...". NULL (length 0) otherwise. */
  int32_t reason;
  int32_t detail;
  char *error_path;
  size_t error_path_len;
} golpo_qjs_result;

/* A request taken from the host bridge queue (API version 4). Buffers are
 * malloc'd; release them with golpo_qjs_host_request_free. */
typedef struct golpo_qjs_host_request {
  /* Chosen by the shim: unique per sandbox, increasing from 1. */
  uint32_t id;
  /* Index of the member in definition order (golpo_qjs_host_define). */
  int32_t member;
  int32_t kind;  /* GOLPO_QJS_HOST_ASYNC or GOLPO_QJS_HOST_NOTIFY */
  int32_t flags; /* GOLPO_QJS_HOST_FLAG_* (notify only) */
  /* The arguments as a compact UTF-8 JSON array (NUL-terminated). */
  char *args_json;
  size_t args_len;
} golpo_qjs_host_request;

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

/* golpo_qjs_sandbox_free for a Dart NativeFinalizer (API version 3): same
 * effect, the status ignored (a sandbox busy on another thread is then
 * leaked rather than freed under it). Never call it on a sandbox that was
 * already freed: detach the finalizer when freeing explicitly. */
void golpo_qjs_sandbox_finalize(void *sandbox);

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
 * holding an array of at most GOLPO_QJS_MAX_ARGS elements) as arguments.
 * The arguments are built by the shim's own strict JSON reader (see
 * "Values entering the sandbox"), never by the plugin's global `JSON`;
 * refused arguments give GOLPO_QJS_E_INVALID_ARGUMENT with a reason and a
 * path, and nothing runs. A non-promise result, or a promise already settled, is
 * returned at once; a pending promise is kept by the sandbox (replacing any
 * earlier one) and GOLPO_QJS_PENDING is returned.
 */
int32_t golpo_qjs_call(golpo_qjs_sandbox *sandbox, const char *name,
                       size_t name_len, const char *args_json, size_t args_len,
                       golpo_qjs_result *out);

/*
 * (API version 3) Stores in *out_kind a GOLPO_QJS_GLOBAL_* kind for the own
 * property `name` (`name_len` bytes of UTF-8, at most
 * GOLPO_QJS_MAX_NAME_BYTES) of the global object, looked up through its
 * property descriptor exactly as golpo_qjs_call looks up the function it
 * calls: no getter, setter, Proxy trap or other plugin code runs, and
 * `let`/`const`/`class` bindings are absent. Used by the host to check a
 * bundle's entry points after evaluation. GOLPO_QJS_OK, or a fault/caller
 * error with *out_kind left GOLPO_QJS_GLOBAL_ABSENT.
 */
int32_t golpo_qjs_inspect_global(golpo_qjs_sandbox *sandbox, const char *name,
                                 size_t name_len, int32_t *out_kind,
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

/*
 * Host bridge (API version 4). How plugin code calls host services.
 *
 * Before any plugin code runs, the host defines its members with
 * golpo_qjs_host_define and calls golpo_qjs_host_install once. This creates
 * the global `host`: a frozen object with a null prototype whose own
 * enumerable, non-writable properties are the members (a dotted name such
 * as "storage.get" creates a frozen null-prototype namespace object
 * `host.storage`). Each member is a frozen native function whose only state
 * is its index; `globalThis.host` is non-writable and non-configurable. The
 * plugin can wreck its own globals (Promise, Object.prototype, Function
 * .prototype) but cannot reach request ids, resolving functions or the
 * queue, which live in this shim outside the JS heap's reach.
 *
 * Calling an async member: the arguments are serialised as a JSON array by
 * the structural serializer (same rules and limits as values leaving the
 * sandbox; trailing undefined arguments are dropped, others become null);
 * a refusal returns a promise rejected with a host-created PluginError
 * {code: "plugin-fault", reason: "output-limit" | "invalid-output",
 * message} without reaching the host. Beyond GOLPO_QJS_MAX_HOST_PENDING outstanding
 * requests or GOLPO_QJS_MAX_HOST_QUEUED_BYTES waiting bytes the promise is
 * rejected the same way with reason "host-call-limit". Otherwise a request
 * is queued and a pending promise (the realm's intrinsic Promise) returned.
 *
 * Calling a notify member never throws for its arguments and returns
 * undefined: the first argument (a string is cut to
 * GOLPO_QJS_NOTIFY_TEXT_BYTES) and the second are serialised under
 * GOLPO_QJS_MAX_NOTIFY_BYTES, dropping the second and then the first if
 * they do not fit (see the GOLPO_QJS_HOST_FLAG_* flags). Beyond
 * GOLPO_QJS_MAX_NOTIFY_QUEUED queued entries an entry is dropped and
 * counted (golpo_qjs_host_take_dropped).
 *
 * The host drains requests with golpo_qjs_host_next after every entry
 * point, settles each async one at most once with golpo_qjs_host_settle,
 * and drops everything outstanding with golpo_qjs_abandon when a call ends
 * or is cancelled. golpo_qjs_sandbox_free drops everything too.
 *
 * PluginError (API version 5). `host.PluginError(code, message, options)`,
 * with or without `new`, is how plugin code signals a failure of the error
 * taxonomy. `code` must be a string, `message` a string or undefined, and
 * `options` undefined, null or a non-proxy object whose own DATA
 * properties `reason` (a string) and `retryAfterSeconds` (a number) are
 * read (accessors are never called); anything else throws a TypeError.
 * The own data property `preparing` (host API 1.2) is read the same way
 * when it is a non-proxy object: its own data `provider` and `stage`
 * (strings) and `progress` (a finite number) are recorded; a `preparing`
 * or member of any other type is ignored, never a TypeError (the detail is
 * advisory and the host validates it). It is not shown as a property.
 * The instance belongs to a class only the shim creates, inherits from a
 * frozen PluginError.prototype (name "PluginError") whose prototype is the
 * intrinsic Error.prototype, shows its fields as read-only own properties
 * (`code`, `message`, `reason`, `retryAfterSeconds`, `stack`) and is
 * frozen. The fields are also copied into a record outside the plugin's
 * reach when the instance is made, and that record is all the host reads
 * of a thrown PluginError: what the plugin does afterwards to Error,
 * prototypes, Symbol.hasInstance or accessors changes nothing, and a look-
 * alike (a plain object, an Error with a `code`, an object made from
 * PluginError.prototype, a proxy) is not a PluginError. The host validates
 * the code and bounds the fields when it reads them. A subclass's
 * new.target is ignored.
 */

/* Defines member `name` (`name_len` bytes: one or two segments joined by
 * '.', each an ASCII letter followed by letters or digits, at most
 * GOLPO_QJS_MAX_HOST_NAME_BYTES) of kind GOLPO_QJS_HOST_ASYNC or
 * GOLPO_QJS_HOST_NOTIFY. Its index is the number of members defined
 * before it. GOLPO_QJS_E_INVALID_ARGUMENT for a bad name or kind, a
 * duplicate, a name that is both a function and a namespace, or more than
 * GOLPO_QJS_MAX_HOST_MEMBERS, and for the names `apiVersion` and
 * `PluginError` (or namespaces of those names), which install defines
 * itself; GOLPO_QJS_E_STATE after install or once plugin code ran. Runs no
 * JS. */
int32_t golpo_qjs_host_define(golpo_qjs_sandbox *sandbox, const char *name,
                              size_t name_len, int32_t kind);

/* API version 7. Defines member `name` (the rules of golpo_qjs_host_define)
 * as a read-only string property: the `value_len` bytes of `value`, which
 * must be printable ASCII (0x20 to 0x7E) and at most
 * GOLPO_QJS_MAX_HOST_VALUE_BYTES. It counts toward
 * GOLPO_QJS_MAX_HOST_MEMBERS and takes an index like any member, but plugin
 * code can only read it: it is never a request. golpo_qjs_host_define
 * refuses the kind GOLPO_QJS_HOST_VALUE (GOLPO_QJS_E_INVALID_ARGUMENT). */
int32_t golpo_qjs_host_define_value(golpo_qjs_sandbox *sandbox,
                                    const char *name, size_t name_len,
                                    const char *value, size_t value_len);

/* Installs `host` with the defined members (possibly none) and, since API
 * version 5, `host.apiVersion` (the `api_version_len` bytes of
 * `api_version`, the plugin's negotiated API version: two groups of 1 to 5
 * ASCII digits joined by '.', else GOLPO_QJS_E_INVALID_ARGUMENT) and
 * `host.PluginError` (see "PluginError" below), all enumerable,
 * non-writable and non-configurable. Once per sandbox and before any
 * golpo_qjs_eval or golpo_qjs_call (GOLPO_QJS_E_STATE otherwise). Runs no
 * plugin code. */
int32_t golpo_qjs_host_install(golpo_qjs_sandbox *sandbox,
                               const char *api_version,
                               size_t api_version_len, golpo_qjs_result *out);

/* Takes the oldest request not yet taken: GOLPO_QJS_OK with *out filled,
 * or GOLPO_QJS_E_NOT_FOUND when there is none. A taken async request waits
 * for golpo_qjs_host_settle; a taken notify entry is finished. Runs no
 * JS. */
int32_t golpo_qjs_host_next(golpo_qjs_sandbox *sandbox,
                            golpo_qjs_host_request *out);

/* Frees the buffers of `request` and zeroes it. Safe on NULL. */
void golpo_qjs_host_request_free(golpo_qjs_host_request *request);

/* Async requests not yet settled or abandoned (taken or not), or -1 for an
 * invalid handle. */
int32_t golpo_qjs_host_outstanding(golpo_qjs_sandbox *sandbox);

/* Returns the number of notify entries dropped since the last call and
 * resets it (-1 for an invalid or busy handle). */
int64_t golpo_qjs_host_take_dropped(golpo_qjs_sandbox *sandbox);

/*
 * Settles the taken async request `id`. With `ok` 1, `json` (`len` bytes)
 * is a JSON array holding exactly the result value, and the promise is
 * resolved with it; with `ok` 0 it is a JSON array holding one object, and
 * the promise is rejected with a host-created PluginError built from that
 * object's `code` (a string, else "plugin-fault"), `message` (a string,
 * else ""), `reason` (a string) and `retryAfterSeconds` (a finite number);
 * other properties are ignored. Values are built by the strict JSON
 * reader (see "Values entering the sandbox"), so refusals give
 * GOLPO_QJS_E_INVALID_ARGUMENT with a reason and leave the request
 * waiting (settle it again, for example with an error). The request is
 * removed before any JS runs; resolving may run plugin code (a `then`
 * getter), under the limits. GOLPO_QJS_E_NOT_FOUND when no taken request
 * with that id is waiting (never taken, already settled, abandoned): then
 * nothing runs.
 */
int32_t golpo_qjs_host_settle(golpo_qjs_sandbox *sandbox, uint32_t id,
                              int32_t ok, const char *json, size_t len,
                              golpo_qjs_result *out);

/* Drops, without running any code, the promise kept by golpo_qjs_call and
 * every outstanding host request (their promises never settle; late
 * settles find nothing). Used when a call ends, is cancelled or never
 * settles. */
int32_t golpo_qjs_abandon(golpo_qjs_sandbox *sandbox);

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
