/*
 * golpo_qjs.c: the hardened QuickJS sandbox shim (add-plugin-runtime design
 * D1 and D4, task 2.3). The API and the sandbox contents are documented in
 * golpo_qjs.h; this file explains how each property is enforced.
 *
 * Rules kept throughout:
 * - No global mutable state: everything lives in a golpo_qjs_sandbox.
 * - No JSValue crosses the API; results leave as malloc'd UTF-8 buffers.
 * - Lengths come only from the host caller and are bounded; the script
 *   controls JS values only, never a length or pointer the shim trusts.
 * - The shim never runs plugin code outside an entry point, so every byte of
 *   plugin execution happens under the interrupt handler, the CPU budget and
 *   the stack anchor of the current thread. Error records are read from own
 *   data properties only, so producing them runs no plugin code at all.
 */
#if !defined(_GNU_SOURCE)
#define _GNU_SOURCE /* pthread_getattr_np on glibc */
#endif

#include "golpo_qjs.h"

#include <limits.h>
#include <math.h>
#include <pthread.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "quickjs.h"

#if defined(__EMSCRIPTEN__)
/* WebAssembly build for the plugin SDK harness only
 * (packages/plugin_sdk/scripts/build-engine.sh); see thread_stack_low. */
#include <emscripten/stack.h>
#endif

#define GOLPO_QJS_EXPORT __attribute__((visibility("default")))

/* Stack kept free below the JS stack limit for native frames that QuickJS
 * does not check (C helpers between two checks, libc, the allocator). The
 * sanitizers inflate frames, so they get more. */
#if defined(__has_feature)
#if __has_feature(address_sanitizer)
#define GOLPO_QJS_SANITIZED 1
#endif
#endif
#if defined(__SANITIZE_ADDRESS__)
#define GOLPO_QJS_SANITIZED 1
#endif
#if defined(GOLPO_QJS_SANITIZED)
#define STACK_MARGIN ((size_t)512 << 10)
#else
#define STACK_MARGIN ((size_t)128 << 10)
#endif

#define SANDBOX_MAGIC UINT64_C(0x474f4c504f514a53) /* "GOLPOQJS" */

#define ERROR_NAME_CAP 128
#define ERROR_MESSAGE_CAP 4096
#define ERROR_STACK_CAP 16384
#define PROTO_WALK_MAX 32
/* JS_ARENA_SIZE of the vendored quickjs-ng (quickjs-amalgam.c): the largest
 * single allocation its arena allocator makes for small blocks. */
#define ENGINE_ARENA_BYTES ((size_t)4096)

/* ------------------------------------------------------------------------ */
/* Sandbox */

/* A host member defined with golpo_qjs_host_define or, for a
 * GOLPO_QJS_HOST_VALUE member, golpo_qjs_host_define_value (`value`). */
typedef struct host_member {
  char name[GOLPO_QJS_MAX_HOST_NAME_BYTES + 1];
  int32_t kind;
  char value[GOLPO_QJS_MAX_HOST_VALUE_BYTES + 1];
  size_t value_len;
} host_member;

/* One host request made by plugin code and not yet finished. An async
 * request keeps the resolving functions of the promise it returned until it
 * is settled or abandoned; `json` is owned until the request is taken. */
typedef struct host_entry {
  uint32_t id;
  int32_t member;
  int32_t flags;
  bool notify;
  bool posted;
  char *json;
  size_t len;
  JSValue resolve, reject;
} host_entry;

#define HOST_ENTRY_CAP (GOLPO_QJS_MAX_HOST_PENDING + GOLPO_QJS_MAX_NOTIFY_QUEUED)

struct golpo_qjs_sandbox {
  uint64_t magic;
  JSRuntime *rt;
  JSContext *ctx;
  /* Caller-owned; read with an atomic load by the interrupt handler. */
  int32_t *cancel_flag;

  /* Counting allocator (opaque of the runtime's JSMallocFunctions). */
  size_t mem_limit;
  size_t mem_used;

  size_t max_stack;

  /* Sticky fault code (GOLPO_QJS_OK while healthy). Written only by the
   * thread that is inside an entry point. */
  int32_t fault;
  /* 1 while a thread is inside an entry point (atomic). */
  int busy;

  /* CPU budget, nanoseconds. */
  uint64_t budget_ns;
  uint64_t used_ns;
  bool in_segment;
  clockid_t seg_clock;
  uint64_t seg_start_ns;

  /* Promise returned by golpo_qjs_call that is still pending. */
  bool has_pending;
  JSValue pending;

  /* The intrinsic Error.prototype.stack getter, captured before any plugin
   * code runs. It is a C function returning the [[ErrorData]] stack text,
   * so reading a stack through it runs no plugin code even if the plugin
   * replaces Error.prototype.stack. */
  JSValue stack_getter;

  /* Intrinsics captured at creation, before any plugin code runs, for the
   * value boundary (task 2.4): the realm's Object.prototype and
   * Array.prototype (the only prototypes a plain value may have, and the
   * prototype of every argument object), the class ids of ordinary objects
   * and arrays, and the `length` atom. */
  JSValue object_proto;
  JSValue array_proto;
  JSClassID class_object;
  JSClassID class_array;
  JSAtom atom_length;

  /* Soft allocation cap (0 = off): while set, the first single allocation
   * larger than it is refused WITHOUT faulting the sandbox and
   * soft_refused is set. Used only around one engine call of the
   * serializer, whose refusal is then an ordinary rejection. */
  size_t soft_cap;
  bool soft_refused;

  /* Host bridge (API version 4, see "Host bridge" below). */
  host_member members[GOLPO_QJS_MAX_HOST_MEMBERS];
  int member_count;
  bool host_installed;
  /* Set once plugin code may have run (eval or call): `host` must be
   * installed before, so no plugin binding can pre-empt or shadow it. */
  bool ran_code;
  /* Outstanding requests in creation order (fixed array of HOST_ENTRY_CAP,
   * allocated with plain malloc on first use, outside the JS heap). */
  host_entry *host;
  int host_len;
  int host_async;  /* async requests, queued or posted */
  int host_notify; /* notify entries queued */
  size_t host_bytes; /* JSON bytes of queued (not yet taken) entries */
  uint32_t host_last_id;
  uint32_t host_dropped;

  /* Class of `host.PluginError` instances (API version 5), registered by
   * golpo_qjs_host_install; 0 before. Only the shim creates objects of this
   * class, so the class id is the brand the host reads thrown values by. */
  JSClassID class_plugin_error;
};

/* The fields of one `host.PluginError` instance (API version 5), kept as
 * the object's opaque data, outside anything plugin code can reach or
 * change. Allocated with the runtime's (counting) allocator; the values are
 * strings or JS_UNDEFINED, which need no GC marking. */
typedef struct plugin_error_rec {
  JSValue code;
  JSValue message;
  JSValue reason;
  JSValue stack;
  bool has_retry;
  double retry;
  /* The `preparing` option (host API 1.2, add-librivox-debrid design D15):
   * `provider` and `stage` strings (JS_UNDEFINED when absent or refused)
   * and a finite `progress`. Copied from own DATA properties at
   * construction, like every other field; the host validates them. */
  JSValue prep_provider;
  JSValue prep_stage;
  bool has_prep;
  bool has_prep_progress;
  double prep_progress;
  /* Created by the host (a rejected host call or a shim refusal), never by
   * plugin code. */
  bool from_host;
} plugin_error_rec;

/* The record of `v` when it is a PluginError created by this shim (never
 * through a proxy), else NULL. Runs no JS. */
static plugin_error_rec *plugin_error_of(const golpo_qjs_sandbox *sb,
                                         JSValueConst v) {
  if (sb->class_plugin_error == 0 || !JS_IsObject(v)) return NULL;
  return JS_GetOpaque(v, sb->class_plugin_error);
}

static void host_clear(golpo_qjs_sandbox *sb);

static bool sandbox_valid(const golpo_qjs_sandbox *sb) {
  return sb != NULL && sb->magic == SANDBOX_MAGIC;
}

static void set_fault(golpo_qjs_sandbox *sb, int32_t code) {
  if (sb->fault == GOLPO_QJS_OK) sb->fault = code;
}

/* ------------------------------------------------------------------------ */
/* Counting allocator. Every block carries a header with its size so frees
 * and reallocs are accounted exactly. A refused allocation (limit or real
 * malloc failure) faults the sandbox with GOLPO_QJS_E_MEMORY: the engine
 * still unwinds with its usual "out of memory" error, but the interrupt
 * handler now stops every further instruction, so a script cannot catch the
 * error and carry on. */

typedef union alloc_header {
  size_t size;
  max_align_t align;
} alloc_header;

#define HDR sizeof(alloc_header)

static bool soft_refuse(golpo_qjs_sandbox *sb, size_t size) {
  if (sb->soft_cap == 0 || size <= sb->soft_cap) return false;
  sb->soft_cap = 0;
  sb->soft_refused = true;
  return true;
}

static void *sb_malloc(void *opaque, size_t size) {
  golpo_qjs_sandbox *sb = opaque;
  if (soft_refuse(sb, size)) return NULL;
  if (size > SIZE_MAX - HDR || size + HDR > sb->mem_limit - sb->mem_used) {
    set_fault(sb, GOLPO_QJS_E_MEMORY);
    return NULL;
  }
  alloc_header *h = malloc(HDR + size);
  if (h == NULL) {
    set_fault(sb, GOLPO_QJS_E_MEMORY);
    return NULL;
  }
  h->size = size;
  sb->mem_used += HDR + size;
  return (char *)h + HDR;
}

static void *sb_calloc(void *opaque, size_t count, size_t size) {
  golpo_qjs_sandbox *sb = opaque;
  if (size != 0 && count > SIZE_MAX / size) {
    set_fault(sb, GOLPO_QJS_E_MEMORY);
    return NULL;
  }
  void *p = sb_malloc(opaque, count * size);
  if (p != NULL) memset(p, 0, count * size);
  return p;
}

static void sb_free(void *opaque, void *ptr) {
  golpo_qjs_sandbox *sb = opaque;
  if (ptr == NULL) return;
  alloc_header *h = (alloc_header *)((char *)ptr - HDR);
  sb->mem_used -= HDR + h->size;
  free(h);
}

static void *sb_realloc(void *opaque, void *ptr, size_t size) {
  golpo_qjs_sandbox *sb = opaque;
  if (ptr == NULL) return sb_malloc(opaque, size);
  if (size == 0) {
    sb_free(opaque, ptr);
    return NULL;
  }
  alloc_header *h = (alloc_header *)((char *)ptr - HDR);
  size_t old = h->size;
  if (size > old) {
    size_t grow = size - old;
    if (soft_refuse(sb, size)) return NULL;
    if (size > SIZE_MAX - HDR || grow > sb->mem_limit - sb->mem_used) {
      set_fault(sb, GOLPO_QJS_E_MEMORY);
      return NULL;
    }
  }
  alloc_header *n = realloc(h, HDR + size);
  if (n == NULL) {
    set_fault(sb, GOLPO_QJS_E_MEMORY);
    return NULL;
  }
  n->size = size;
  sb->mem_used = sb->mem_used - old + size;
  return (char *)n + HDR;
}

static size_t sb_usable_size(const void *ptr) {
  if (ptr == NULL) return 0;
  const alloc_header *h = (const alloc_header *)((const char *)ptr - HDR);
  return h->size;
}

static const JSMallocFunctions sandbox_malloc_functions = {
    sb_calloc, sb_malloc, sb_free, sb_realloc, sb_usable_size,
};

/* ------------------------------------------------------------------------ */
/* CPU budget. Time is charged per segment (one entry point); between entry
 * points nothing is charged, which is how waiting for host services is kept
 * off the budget. A segment never spans two threads (an FFI call blocks its
 * thread), so a thread CPU clock is valid within it. */

static bool read_clock(clockid_t id, uint64_t *out) {
  struct timespec ts;
  if (clock_gettime(id, &ts) != 0) return false;
  *out = (uint64_t)ts.tv_sec * UINT64_C(1000000000) + (uint64_t)ts.tv_nsec;
  return true;
}

static void segment_start(golpo_qjs_sandbox *sb) {
#if defined(CLOCK_THREAD_CPUTIME_ID)
  if (read_clock(CLOCK_THREAD_CPUTIME_ID, &sb->seg_start_ns)) {
    sb->seg_clock = CLOCK_THREAD_CPUTIME_ID;
    sb->in_segment = true;
    return;
  }
#endif
  sb->seg_clock = CLOCK_MONOTONIC;
  if (!read_clock(CLOCK_MONOTONIC, &sb->seg_start_ns)) sb->seg_start_ns = 0;
  sb->in_segment = true;
}

static uint64_t segment_elapsed(const golpo_qjs_sandbox *sb) {
  uint64_t now;
  if (!sb->in_segment || !read_clock(sb->seg_clock, &now)) return 0;
  return now > sb->seg_start_ns ? now - sb->seg_start_ns : 0;
}

static void segment_end(golpo_qjs_sandbox *sb) {
  uint64_t e = segment_elapsed(sb);
  sb->used_ns = (UINT64_MAX - sb->used_ns < e) ? UINT64_MAX : sb->used_ns + e;
  sb->in_segment = false;
}

static uint64_t cpu_used_ns(const golpo_qjs_sandbox *sb) {
  uint64_t e = segment_elapsed(sb);
  return (UINT64_MAX - sb->used_ns < e) ? UINT64_MAX : sb->used_ns + e;
}

/* Returns true (and records the fault) when execution must stop. */
static bool limits_tripped(golpo_qjs_sandbox *sb) {
  if (sb->fault != GOLPO_QJS_OK) return true;
  if (sb->cancel_flag != NULL &&
      __atomic_load_n(sb->cancel_flag, __ATOMIC_SEQ_CST) != 0) {
    set_fault(sb, GOLPO_QJS_E_CANCELLED);
    return true;
  }
  if (cpu_used_ns(sb) >= sb->budget_ns) {
    set_fault(sb, GOLPO_QJS_E_CPU_BUDGET);
    return true;
  }
  return false;
}

/* Polled by the interpreter every few thousand instructions and by the
 * regexp engine. Returning non-zero makes QuickJS throw an uncatchable
 * "interrupted" error; because the fault is sticky, any code that still
 * runs (a finally block, an error constructor, a promise job) is
 * interrupted again at its next poll. */
static int interrupt_handler(JSContext *ctx, void *opaque) {
  (void)ctx;
  return limits_tripped(opaque) ? 1 : 0;
}

/* Called by the (locally patched, see tools/quickjs/patches) engine each
 * time it raises its stack-overflow error, wherever that happens: a JS call,
 * a getter, toString or valueOf, a proxy trap, JSON, the parser at load,
 * the regexp compiler or any builtin that recurses natively. The engine has
 * already made the error uncatchable (no catch or finally block runs) and
 * asked for an interrupt poll at the next call or loop iteration; the
 * sticky fault set here makes that poll stop the script, so code resumed by
 * a builtin that turns exceptions into rejections (a promise executor, an
 * async function) cannot carry on, and every host member refuses. Exceeding
 * the stack limit is therefore the same uncatchable fault as exceeding the
 * heap limit. */
static void stack_overflow_handler(JSContext *ctx, void *opaque) {
  (void)ctx;
  set_fault(opaque, GOLPO_QJS_E_STACK);
}

/* ------------------------------------------------------------------------ */
/* Stack anchoring. QuickJS measures its stack limit from the stack pointer
 * recorded by JS_UpdateStackTop. A Dart isolate may run successive FFI calls
 * on different OS threads, so the anchor is renewed on every entry, and the
 * limit is clamped to what the current thread really has left (minus
 * STACK_MARGIN) so that no limit given by the caller can let the engine run
 * off the end of a small native stack. */

static bool thread_stack_low(uintptr_t *low) {
#if defined(__APPLE__)
  pthread_t self = pthread_self();
  uintptr_t high = (uintptr_t)pthread_get_stackaddr_np(self);
  size_t size = pthread_get_stacksize_np(self);
  if (high == 0 || size == 0 || size > high) return false;
  *low = high - size;
  return true;
#elif defined(__linux__) || defined(__ANDROID__)
  pthread_attr_t attr;
  void *addr = NULL;
  size_t size = 0;
  if (pthread_getattr_np(pthread_self(), &attr) != 0) return false;
  int r = pthread_attr_getstack(&attr, &addr, &size);
  pthread_attr_destroy(&attr);
  if (r != 0 || addr == NULL) return false;
  *low = (uintptr_t)addr;
  return true;
#elif defined(__EMSCRIPTEN__)
  /* The SDK harness's WebAssembly build: QuickJS's stack is the shadow stack
   * in linear memory (it grows down to emscripten_stack_get_end()), so the
   * limit is clamped exactly as on a native thread. */
  uintptr_t end = emscripten_stack_get_end();
  if (end == 0) return false;
  *low = end;
  return true;
#else
  (void)low;
  return false;
#endif
}

static bool anchor_stack(golpo_qjs_sandbox *sb) {
  JS_UpdateStackTop(sb->rt);
  size_t size = sb->max_stack;
  uintptr_t low;
  if (thread_stack_low(&low)) {
    uintptr_t sp = (uintptr_t)__builtin_frame_address(0);
    if (sp <= low || sp - low <= STACK_MARGIN + GOLPO_QJS_MIN_STACK_SIZE) {
      return false;
    }
    size_t avail = (size_t)(sp - low) - STACK_MARGIN;
    if (size > avail) size = avail;
  }
  JS_SetMaxStackSize(sb->rt, size);
  return true;
}

/* ------------------------------------------------------------------------ */
/* Result buffers (plain malloc: they belong to the caller, not the JS heap,
 * and outlive nothing of the sandbox). */

static size_t utf8_cut(const char *s, size_t len, size_t cap) {
  if (len <= cap) return len;
  size_t n = cap;
  /* Never end inside a multi-byte sequence. */
  while (n > 0 && ((unsigned char)s[n] & 0xC0) == 0x80) n--;
  return n;
}

static bool copy_bytes(const char *s, size_t len, size_t cap, char **dst,
                       size_t *dst_len) {
  size_t n = utf8_cut(s, len, cap);
  char *b = malloc(n + 1);
  if (b == NULL) return false;
  if (n > 0) memcpy(b, s, n);
  b[n] = '\0';
  free(*dst);
  *dst = b;
  *dst_len = n;
  return true;
}

static void copy_text(const char *s, char **dst, size_t *dst_len) {
  copy_bytes(s, strlen(s), ERROR_MESSAGE_CAP, dst, dst_len);
}

static void result_init(golpo_qjs_result *out) {
  memset(out, 0, sizeof(*out));
}

/* Records `code` (and, for codes without a script error, a fixed message). */
static int32_t result_code(golpo_qjs_result *out, int32_t code,
                           const char *message) {
  out->code = code;
  if (message != NULL) {
    copy_text(message, &out->error_message, &out->error_message_len);
  }
  return code;
}

static const char *fault_message(int32_t code) {
  switch (code) {
    case GOLPO_QJS_E_CANCELLED:
      return "cancelled by the host";
    case GOLPO_QJS_E_CPU_BUDGET:
      return "CPU budget exceeded";
    case GOLPO_QJS_E_MEMORY:
      return "memory limit exceeded";
    case GOLPO_QJS_E_STACK:
      return "stack limit exceeded";
    default:
      return "internal engine error";
  }
}

/* ------------------------------------------------------------------------ */
/* Reading thrown values without running plugin code. */

static void clear_exception(JSContext *ctx) {
  JS_FreeValue(ctx, JS_GetException(ctx));
}

/* Copies a JS string value. Converting a string runs no JS. */
static bool copy_js_string(JSContext *ctx, JSValueConst v, size_t cap,
                           char **dst, size_t *dst_len) {
  size_t len = 0;
  const char *s = JS_ToCStringLen(ctx, &len, v);
  if (s == NULL) {
    clear_exception(ctx);
    return false;
  }
  bool ok = copy_bytes(s, len, cap, dst, dst_len);
  JS_FreeCString(ctx, s);
  return ok;
}

/* Looks up an OWN property of a non-proxy object without invoking getters.
 * Returns 1 and copies the value when it is a string data property, 0 when
 * the property is absent, -1 when present but unusable (accessor, not a
 * string, proxy, error). */
static int own_string(JSContext *ctx, JSValueConst obj, const char *name,
                      size_t cap, char **dst, size_t *dst_len) {
  if (!JS_IsObject(obj) || JS_IsProxy(obj)) return -1;
  JSAtom atom = JS_NewAtom(ctx, name);
  if (atom == JS_ATOM_NULL) {
    clear_exception(ctx);
    return -1;
  }
  JSPropertyDescriptor d;
  int r = JS_GetOwnProperty(ctx, &d, obj, atom);
  JS_FreeAtom(ctx, atom);
  if (r < 0) {
    clear_exception(ctx);
    return -1;
  }
  if (r == 0) return 0;
  int found = -1;
  if (!(d.flags & JS_PROP_GETSET) && JS_IsString(d.value) &&
      copy_js_string(ctx, d.value, cap, dst, dst_len)) {
    found = 1;
  }
  JS_FreeValue(ctx, d.value);
  JS_FreeValue(ctx, d.getter);
  JS_FreeValue(ctx, d.setter);
  return found;
}

/* `name` of an Error: first own-or-inherited property, walking prototypes
 * by internal slot (never through a proxy, never calling a getter). */
static void error_name(JSContext *ctx, JSValueConst err, char **dst,
                       size_t *dst_len) {
  JSValue obj = JS_DupValue(ctx, err);
  for (int i = 0; i < PROTO_WALK_MAX; i++) {
    if (!JS_IsObject(obj) || JS_IsProxy(obj)) break;
    int r = own_string(ctx, obj, "name", ERROR_NAME_CAP, dst, dst_len);
    if (r != 0) break;
    JSValue proto = JS_GetPrototype(ctx, obj);
    JS_FreeValue(ctx, obj);
    obj = proto;
    if (JS_IsException(obj)) {
      clear_exception(ctx);
      obj = JS_UNDEFINED;
      break;
    }
  }
  JS_FreeValue(ctx, obj);
}

static bool is_engine_error(JSContext *ctx, JSValueConst exc, const char *name,
                            const char *message) {
  char *n = NULL, *m = NULL;
  size_t nl = 0, ml = 0;
  error_name(ctx, exc, &n, &nl);
  own_string(ctx, exc, "message", ERROR_MESSAGE_CAP, &m, &ml);
  bool match = n != NULL && m != NULL && strcmp(n, name) == 0 &&
               strcmp(m, message) == 0;
  free(n);
  free(m);
  return match;
}

static void thrown_details(golpo_qjs_sandbox *sb, JSValueConst exc,
                           golpo_qjs_result *out);

/* Describes a thrown value in `out` (code GOLPO_QJS_E_EXCEPTION), or turns
 * it into a fault when it is the engine's out-of-memory error or a limit
 * already faulted the sandbox. Consumes `exc`. */
static int32_t finish_thrown(golpo_qjs_sandbox *sb, JSValue exc,
                             golpo_qjs_result *out) {
  JSContext *ctx = sb->ctx;
  if (sb->fault == GOLPO_QJS_OK && JS_IsError(exc)) {
    /* The engine reports its own memory limit (the second line behind the
     * counting allocator) as an InternalError, which quickjs-ng makes
     * uncatchable like every InternalError. A script can forge these texts,
     * but only to fault itself. Any other uncatchable error (a script can
     * `throw new InternalError()`) is reported as an ordinary exception.
     * A stack overflow needs no text match: stack_overflow_handler has
     * already faulted the sandbox when the engine raised it, so a forged
     * "Maximum call stack size exceeded" RangeError is an ordinary
     * exception. */
    if (is_engine_error(ctx, exc, "InternalError", "out of memory") ||
        is_engine_error(ctx, exc, "InternalError",
                        "out of memory in regexp execution")) {
      set_fault(sb, GOLPO_QJS_E_MEMORY);
    }
  }
  if (sb->fault != GOLPO_QJS_OK) {
    JS_FreeValue(ctx, exc);
    return result_code(out, sb->fault, fault_message(sb->fault));
  }

  plugin_error_rec *rec = plugin_error_of(sb, exc);
  if (rec != NULL) {
    /* Everything from the record fixed at construction: no property of the
     * object (or of a prototype the plugin may have changed) is read. */
    copy_text("PluginError", &out->error_name, &out->error_name_len);
    if (JS_IsString(rec->message)) {
      copy_js_string(ctx, rec->message, ERROR_MESSAGE_CAP, &out->error_message,
                     &out->error_message_len);
    }
    if (JS_IsString(rec->stack)) {
      copy_js_string(ctx, rec->stack, ERROR_STACK_CAP, &out->error_stack,
                     &out->error_stack_len);
    }
    thrown_details(sb, exc, out);
  } else if (JS_IsError(exc)) {
    error_name(ctx, exc, &out->error_name, &out->error_name_len);
    own_string(ctx, exc, "message", ERROR_MESSAGE_CAP, &out->error_message,
               &out->error_message_len);
    if (own_string(ctx, exc, "stack", ERROR_STACK_CAP, &out->error_stack,
                   &out->error_stack_len) == 0) {
      JSValue st = JS_Call(ctx, sb->stack_getter, exc, 0, NULL);
      if (JS_IsException(st)) {
        clear_exception(ctx);
      } else if (JS_IsString(st)) {
        copy_js_string(ctx, st, ERROR_STACK_CAP, &out->error_stack,
                       &out->error_stack_len);
      }
      JS_FreeValue(ctx, st);
    }
  } else if (JS_IsString(exc) || JS_IsNumber(exc) || JS_IsBool(exc) ||
             JS_IsNull(exc) || JS_IsUndefined(exc) || JS_IsBigInt(exc)) {
    /* Primitives convert without running JS. */
    copy_js_string(ctx, exc, ERROR_MESSAGE_CAP, &out->error_message,
                   &out->error_message_len);
  } else if (JS_IsSymbol(exc)) {
    copy_text("uncaught symbol", &out->error_message, &out->error_message_len);
  } else if (JS_IsFunction(ctx, exc)) {
    copy_text("uncaught non-error value (function)", &out->error_message,
              &out->error_message_len);
  } else {
    copy_text("uncaught non-error value (object)", &out->error_message,
              &out->error_message_len);
  }
  JS_FreeValue(ctx, exc);
  /* Reading the record may have hit the memory limit. */
  if (sb->fault != GOLPO_QJS_OK) {
    return result_code(out, sb->fault, fault_message(sb->fault));
  }
  return result_code(out, GOLPO_QJS_E_EXCEPTION, NULL);
}

/* Takes the pending exception of the context and describes it. */
static int32_t finish_exception(golpo_qjs_sandbox *sb, golpo_qjs_result *out) {
  return finish_thrown(sb, JS_GetException(sb->ctx), out);
}

/* ------------------------------------------------------------------------ */
/* Values crossing the boundary (task 2.4). The rules are documented in
 * golpo_qjs.h ("Values leaving the sandbox" / "Values entering the
 * sandbox"); this section explains how each is enforced.
 *
 * Leaving: a structural serializer. It never calls JS_GetProperty,
 * JS_ToString on an object, JS_JSONStringify or anything else that can
 * reach plugin code. Objects are classified by the engine's own internal
 * slots first (JS_IsProxy reads the class id, so no trap fires; then the
 * class id and the [[Prototype]] slot, which JS_GetPrototype reads directly
 * for a non-proxy), and properties are read with JS_GetOwnProperty, which
 * returns a descriptor: a getter or setter is reported, never called. Only
 * primitives (strings, numbers) are converted to text, which runs no JS.
 * The walk recurses at most GOLPO_QJS_MAX_VALUE_DEPTH + 1 frames, every
 * array length and key count is checked against the item limit before the
 * elements are read, and every append is checked against the byte limit
 * before the output buffer grows, so an oversized value is never
 * materialised.
 *
 * Entering: a strict JSON reader that builds values with JS_NewObjectProto
 * (on the intrinsic Object.prototype captured at creation), JS_NewArray
 * and define-own-property calls only; it never looks up anything on the
 * global object or a prototype, so no plugin code runs while arguments are
 * created. */

/* One step of a path: an array index, an object key (atom) or a symbol
 * key. */
enum { SEG_INDEX, SEG_ATOM, SEG_SYMBOL, SEG_TEXT };

/* Key bytes kept per path step (plugin-controlled keys are cut here). */
#define PATH_KEY_CAP 64
/* Keys longer than this (in UTF-16 units) are not converted for a path. */
#define PATH_KEY_CONVERT_MAX 4096
/* How often (in values visited) the walk and the reader poll the limits. */
#define POLL_EVERY 64

typedef struct path_seg {
  int kind;
  uint32_t index;
  JSAtom atom;                    /* SEG_ATOM (owned by the caller) */
  char text[PATH_KEY_CAP + 1];    /* SEG_TEXT: first bytes of the key */
  size_t text_len;
  bool text_cut;
} path_seg;

typedef struct path_buf {
  char s[GOLPO_QJS_MAX_PATH_BYTES + 1];
  size_t len;
  bool cut;
} path_buf;

static void path_put(path_buf *p, const char *s, size_t n) {
  /* Room for the "..." that marks a cut path. */
  const size_t room = GOLPO_QJS_MAX_PATH_BYTES - 3;
  if (p->cut) return;
  if (n > room - p->len) {
    n = room - p->len;
    p->cut = true;
  }
  memcpy(p->s + p->len, s, n);
  p->len += n;
}

/* Decodes one code point of (possibly WTF-8) text; invalid bytes give
 * U+FFFD. Returns the bytes consumed (>= 1). */
static size_t utf8_decode(const unsigned char *s, size_t n, uint32_t *cp) {
  unsigned c = s[0];
  size_t need;
  uint32_t v;
  if (c < 0x80) {
    *cp = c;
    return 1;
  } else if (c >= 0xC2 && c <= 0xDF) {
    need = 1;
    v = c & 0x1F;
  } else if (c >= 0xE0 && c <= 0xEF) {
    need = 2;
    v = c & 0x0F;
  } else if (c >= 0xF0 && c <= 0xF4) {
    need = 3;
    v = c & 0x07;
  } else {
    *cp = 0xFFFD;
    return 1;
  }
  if (n < need + 1) {
    *cp = 0xFFFD;
    return 1;
  }
  for (size_t i = 1; i <= need; i++) {
    if ((s[i] & 0xC0) != 0x80) {
      *cp = 0xFFFD;
      return 1;
    }
    v = (v << 6) | (s[i] & 0x3F);
  }
  *cp = v;
  return need + 1;
}

/* Appends a key as `.name` (ASCII identifier) or `["..."]` with every
 * character outside printable ASCII, `"` and `\` escaped. */
static void path_put_key(path_buf *p, const char *key, size_t len, bool cut) {
  bool ident = len > 0 && !cut;
  for (size_t i = 0; ident && i < len; i++) {
    unsigned char c = (unsigned char)key[i];
    bool alpha = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                 c == '_' || c == '$';
    ident = alpha || (i > 0 && c >= '0' && c <= '9');
  }
  if (ident) {
    path_put(p, ".", 1);
    path_put(p, key, len);
    return;
  }
  path_put(p, "[\"", 2);
  const unsigned char *s = (const unsigned char *)key;
  size_t i = 0;
  while (i < len) {
    uint32_t cp;
    i += utf8_decode(s + i, len - i, &cp);
    char esc[16];
    if (cp == '"' || cp == '\\') {
      esc[0] = '\\';
      esc[1] = (char)cp;
      path_put(p, esc, 2);
    } else if (cp >= 0x20 && cp < 0x7F) {
      esc[0] = (char)cp;
      path_put(p, esc, 1);
    } else if (cp < 0x10000) {
      snprintf(esc, sizeof esc, "\\u%04x", (unsigned)cp);
      path_put(p, esc, 6);
    } else {
      uint32_t v = cp - 0x10000;
      snprintf(esc, sizeof esc, "\\u%04x\\u%04x", 0xD800u + (v >> 10),
               0xDC00u + (v & 0x3FF));
      path_put(p, esc, 12);
    }
  }
  if (cut) path_put(p, "...", 3);
  path_put(p, "\"]", 2);
}

/* Copies at most PATH_KEY_CAP bytes of `key`, cut at a UTF-8 boundary. */
static void seg_set_text(path_seg *seg, const char *key, size_t len) {
  size_t n = utf8_cut(key, len, PATH_KEY_CAP);
  memcpy(seg->text, key, n);
  seg->text[n] = '\0';
  seg->text_len = n;
  seg->text_cut = n < len;
}

/* Renders `segs` as a path. Converting an atom key runs no JS (atoms are
 * strings or symbols); a very long key is not converted at all. */
static void path_render(JSContext *ctx, const path_seg *segs, int n,
                        path_buf *p) {
  p->len = 0;
  p->cut = false;
  path_put(p, "$", 1);
  for (int i = 0; i < n; i++) {
    const path_seg *seg = &segs[i];
    char tmp[32];
    switch (seg->kind) {
      case SEG_INDEX:
        snprintf(tmp, sizeof tmp, "[%u]", (unsigned)seg->index);
        path_put(p, tmp, strlen(tmp));
        break;
      case SEG_SYMBOL:
        path_put(p, "[symbol]", 8);
        break;
      case SEG_TEXT:
        path_put_key(p, seg->text, seg->text_len, seg->text_cut);
        break;
      case SEG_ATOM: {
        JSValue k = JS_AtomToString(ctx, seg->atom);
        int64_t klen = -1;
        if (JS_IsException(k)) {
          clear_exception(ctx);
        } else if (JS_GetLength(ctx, k, &klen) < 0) {
          clear_exception(ctx);
          klen = -1;
        }
        bool done = false;
        if (klen >= 0 && klen <= PATH_KEY_CONVERT_MAX) {
          size_t len = 0;
          const char *c = JS_ToCStringLen(ctx, &len, k);
          if (c != NULL) {
            path_seg t;
            seg_set_text(&t, c, len);
            JS_FreeCString(ctx, c);
            path_put_key(p, t.text, t.text_len, t.text_cut);
            done = true;
          } else {
            clear_exception(ctx);
          }
        }
        if (!done) path_put(p, "[\"...\"]", 7);
        JS_FreeValue(ctx, k);
        break;
      }
    }
  }
  if (p->cut) {
    memcpy(p->s + p->len, "...", 3);
    p->len += 3;
  }
  p->s[p->len] = '\0';
}

/* Records a refusal (reason, detail, message, path) in `out`. */
static void result_reason(golpo_qjs_result *out, int32_t reason,
                          int32_t detail, const char *message,
                          const path_buf *path) {
  out->reason = reason;
  out->detail = detail;
  copy_text(message, &out->error_message, &out->error_message_len);
  copy_bytes(path->s, path->len, GOLPO_QJS_MAX_PATH_BYTES, &out->error_path,
             &out->error_path_len);
}

/* Walk status. */
enum { ST_OK = 0, ST_REJECT, ST_FAULT, ST_HOST_OOM };

typedef struct ser {
  golpo_qjs_sandbox *sb;
  JSContext *ctx;
  char *buf;
  size_t len, cap;
  /* Output byte limit (GOLPO_QJS_MAX_VALUE_BYTES, smaller for log entries,
   * API version 4). */
  size_t limit;
  size_t items;
  unsigned visits;
  int depth; /* containers currently open */
  void *ancestors[GOLPO_QJS_MAX_VALUE_DEPTH];
  path_seg *path; /* GOLPO_QJS_MAX_VALUE_DEPTH + 1 steps */
  int path_len;
  int32_t reason, detail;
  char message[192];
  path_buf where;
} ser;

static int ser_reject(ser *s, int32_t reason, int32_t detail,
                      const char *message) {
  /* A refusal noticed after a fault (an engine call hit a limit) is the
   * fault. */
  if (s->sb->fault != GOLPO_QJS_OK) return ST_FAULT;
  s->reason = reason;
  s->detail = detail;
  snprintf(s->message, sizeof s->message, "%s", message);
  path_render(s->ctx, s->path, s->path_len, &s->where);
  return ST_REJECT;
}

/* An engine call failed: a limit fault, or an engine error (cleared). */
static int ser_engine_error(ser *s, const char *what) {
  if (s->sb->fault != GOLPO_QJS_OK) return ST_FAULT;
  clear_exception(s->ctx);
  if (s->sb->fault != GOLPO_QJS_OK) return ST_FAULT;
  return ser_reject(s, GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
                    GOLPO_QJS_DETAIL_UNLISTABLE, what);
}

static int ser_poll(ser *s) {
  if (++s->visits % POLL_EVERY == 0 && limits_tripped(s->sb)) return ST_FAULT;
  return ST_OK;
}

/* Checks that `n` more bytes fit the output limit and the buffer holds
 * them. */
static int ser_reserve(ser *s, size_t n) {
  if (n > s->limit - s->len) {
    return ser_reject(s, GOLPO_QJS_REASON_TOO_LARGE, GOLPO_QJS_DETAIL_NONE,
                      "value larger than the output limit");
  }
  if (s->len + n > s->cap) {
    size_t cap = s->cap < 256 ? 256 : s->cap;
    while (cap < s->len + n) cap *= 2;
    if (cap > s->limit) cap = s->limit;
    char *b = realloc(s->buf, cap + 1);
    if (b == NULL) return ST_HOST_OOM;
    s->buf = b;
    s->cap = cap;
  }
  return ST_OK;
}

static int ser_put(ser *s, const char *p, size_t n) {
  int st = ser_reserve(s, n);
  if (st != ST_OK) return st;
  memcpy(s->buf + s->len, p, n);
  s->len += n;
  return ST_OK;
}

/* Writes a JS string (primitive) as a JSON string. */
static int ser_string(ser *s, JSValueConst str) {
  JSContext *ctx = s->ctx;
  int64_t units = 0;
  /* The length of a string primitive is read from the string itself. */
  if (JS_GetLength(ctx, str, &units) < 0) {
    return ser_engine_error(s, "string length unavailable");
  }
  /* Every UTF-16 unit needs at least one byte, plus the quotes: refuse
   * before converting (which would allocate up to 3 bytes per unit). */
  if ((uint64_t)units > s->limit ||
      (size_t)units + 2 > s->limit - s->len) {
    return ser_reject(s, GOLPO_QJS_REASON_TOO_LARGE, GOLPO_QJS_DETAIL_NONE,
                      "value larger than the output limit");
  }
  size_t len = 0;
  /* cesu8 = false: a surrogate pair becomes one 4-byte sequence, a lone
   * surrogate stays a 3-byte ED A0..BF xx sequence, detected below. */
  const char *c = JS_ToCStringLen2(ctx, &len, str, false);
  if (c == NULL) return ser_engine_error(s, "string conversion failed");
  int st = ser_put(s, "\"", 1);
  const unsigned char *u = (const unsigned char *)c;
  size_t run = 0; /* start of the pending run of bytes copied as-is */
  for (size_t i = 0; st == ST_OK && i < len; i++) {
    unsigned char b = u[i];
    if (b == 0xED && i + 1 < len && u[i + 1] >= 0xA0) {
      st = ser_reject(s, GOLPO_QJS_REASON_INVALID_STRING,
                      GOLPO_QJS_DETAIL_NONE,
                      "string contains a lone surrogate");
      break;
    }
    if (b >= 0x20 && b != '"' && b != '\\') continue;
    if (i > run) st = ser_put(s, c + run, i - run);
    if (st != ST_OK) break;
    char esc[8];
    size_t n = 2;
    esc[0] = '\\';
    switch (b) {
      case '"': esc[1] = '"'; break;
      case '\\': esc[1] = '\\'; break;
      case '\b': esc[1] = 'b'; break;
      case '\f': esc[1] = 'f'; break;
      case '\n': esc[1] = 'n'; break;
      case '\r': esc[1] = 'r'; break;
      case '\t': esc[1] = 't'; break;
      default:
        snprintf(esc, sizeof esc, "\\u%04x", (unsigned)b);
        n = 6;
    }
    st = ser_put(s, esc, n);
    run = i + 1;
  }
  if (st == ST_OK && len > run) st = ser_put(s, c + run, len - run);
  if (st == ST_OK) st = ser_put(s, "\"", 1);
  JS_FreeCString(ctx, c);
  return st;
}

static int ser_number(ser *s, JSValueConst v) {
  char tmp[32];
  if (JS_VALUE_GET_TAG(v) == JS_TAG_INT) {
    int n = snprintf(tmp, sizeof tmp, "%d", (int)JS_VALUE_GET_INT(v));
    return ser_put(s, tmp, (size_t)n);
  }
  double d = 0;
  if (JS_ToFloat64(s->ctx, &d, v) < 0) {
    return ser_engine_error(s, "number conversion failed");
  }
  if (!isfinite(d)) {
    return ser_reject(s, GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
                      GOLPO_QJS_DETAIL_NON_FINITE,
                      "unsupported value: non-finite number");
  }
  /* Integral values below 2^53 print as their digits (Number::toString
   * does the same; -0 prints as "0"). Others use the engine's own
   * Number::toString, which is locale-independent and runs no JS. */
  if (d == trunc(d) && fabs(d) < 9007199254740992.0) {
    int n = snprintf(tmp, sizeof tmp, "%lld", (long long)d);
    return ser_put(s, tmp, (size_t)n);
  }
  size_t len = 0;
  const char *c = JS_ToCStringLen(s->ctx, &len, v);
  if (c == NULL) return ser_engine_error(s, "number conversion failed");
  int st = ser_put(s, c, len);
  JS_FreeCString(s->ctx, c);
  return st;
}

static int ser_value(ser *s, JSValueConst v);

static int ser_array(ser *s, JSValueConst arr) {
  JSContext *ctx = s->ctx;
  JSPropertyDescriptor d;
  int r = JS_GetOwnProperty(ctx, &d, arr, s->sb->atom_length);
  if (r <= 0) return ser_engine_error(s, "array length unavailable");
  double len = -1;
  if (!(d.flags & JS_PROP_GETSET) && JS_IsNumber(d.value)) {
    JS_ToFloat64(ctx, &len, d.value);
  }
  JS_FreeValue(ctx, d.value);
  JS_FreeValue(ctx, d.getter);
  JS_FreeValue(ctx, d.setter);
  if (!(len >= 0)) return ser_engine_error(s, "array length unavailable");
  if (len > (double)(GOLPO_QJS_MAX_VALUE_ITEMS - s->items)) {
    return ser_reject(s, GOLPO_QJS_REASON_TOO_MANY_ITEMS,
                      GOLPO_QJS_DETAIL_NONE, "more than 5000 array elements");
  }
  uint32_t n = (uint32_t)len;
  s->items += n;
  int st = ser_put(s, "[", 1);
  for (uint32_t i = 0; st == ST_OK && i < n; i++) {
    if (i > 0 && (st = ser_put(s, ",", 1)) != ST_OK) break;
    path_seg *seg = &s->path[s->path_len++];
    seg->kind = SEG_INDEX;
    seg->index = i;
    /* Indices below 2^31 are tagged-integer atoms: no allocation. */
    JSAtom atom = JS_NewAtomUInt32(ctx, i);
    if (atom == JS_ATOM_NULL) {
      st = ser_engine_error(s, "array index unavailable");
    } else {
      r = JS_GetOwnProperty(ctx, &d, arr, atom);
      JS_FreeAtom(ctx, atom);
      if (r < 0) {
        st = ser_engine_error(s, "array element unavailable");
      } else if (r == 0) {
        st = ser_reject(s, GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
                        GOLPO_QJS_DETAIL_ARRAY_HOLE,
                        "unsupported value: array hole");
      } else {
        if (d.flags & JS_PROP_GETSET) {
          st = ser_reject(s, GOLPO_QJS_REASON_ACCESSOR, GOLPO_QJS_DETAIL_NONE,
                          "accessor property (getter or setter)");
        } else if (JS_IsUndefined(d.value)) {
          st = ser_reject(s, GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
                          GOLPO_QJS_DETAIL_UNDEFINED,
                          "unsupported value: undefined in an array");
        } else {
          st = ser_value(s, d.value);
        }
        JS_FreeValue(ctx, d.value);
        JS_FreeValue(ctx, d.getter);
        JS_FreeValue(ctx, d.setter);
      }
    }
    s->path_len--;
  }
  if (st == ST_OK) st = ser_put(s, "]", 1);
  return st;
}

static int ser_object(ser *s, JSValueConst obj) {
  JSContext *ctx = s->ctx;
  golpo_qjs_sandbox *sb = s->sb;
  JSPropertyEnum *tab = NULL;
  uint32_t n = 0;
  /* Object properties do not count as items; they are bounded by bytes.
   * Every property costs at least 5 bytes of output (`"":0` plus a comma,
   * the braces paying for the last comma), so an object with n properties
   * needs at least 5n + 1 bytes and at most (remaining - 1) / 5 can fit.
   * This is checked BEFORE the keys are listed: listing allocates one table
   * of (keys * sizeof(JSPropertyEnum)) bytes after counting them natively,
   * and a table larger than that bound is refused softly (no fault, see
   * sb_malloc), so an object with a million keys is rejected without
   * materialising its key list. The bound is conservative: properties
   * holding undefined (omitted from the output) are charged too. */
  size_t remaining = s->limit - s->len;
  size_t left = remaining >= 1 ? (remaining - 1) / 5 : 0;
  /* Never below one engine arena chunk: quickjs-ng serves small
   * allocations from arenas of ENGINE_ARENA_BYTES and allocates a new chunk
   * whenever one fills up, which can happen inside the key listing (task
   * 3.2 found such a spurious refusal). A table that size or smaller is
   * harmless to build; the count check below still refuses it. */
  size_t cap = (left + 1) * sizeof(JSPropertyEnum);
  sb->soft_cap = cap > ENGINE_ARENA_BYTES ? cap : ENGINE_ARENA_BYTES;
  sb->soft_refused = false;
  int r = JS_GetOwnPropertyNames(
      ctx, &tab, &n, obj,
      JS_GPN_STRING_MASK | JS_GPN_SYMBOL_MASK | JS_GPN_ENUM_ONLY);
  sb->soft_cap = 0;
  if (r < 0) {
    if (sb->soft_refused && sb->fault == GOLPO_QJS_OK) {
      clear_exception(ctx);
      return ser_reject(s, GOLPO_QJS_REASON_TOO_LARGE, GOLPO_QJS_DETAIL_NONE,
                        "too many properties for the output limit");
    }
    return ser_engine_error(s, "object keys could not be listed");
  }
  if (n > left) {
    JS_FreePropertyEnum(ctx, tab, n);
    return ser_reject(s, GOLPO_QJS_REASON_TOO_LARGE, GOLPO_QJS_DETAIL_NONE,
                      "too many properties for the output limit");
  }
  int st = ser_put(s, "{", 1);
  bool first = true;
  for (uint32_t i = 0; st == ST_OK && i < n; i++) {
    /* Omitted (undefined) properties visit no value: poll here too. */
    if ((st = ser_poll(s)) != ST_OK) break;
    JSAtom atom = tab[i].atom;
    path_seg *seg = &s->path[s->path_len++];
    seg->kind = SEG_ATOM;
    seg->atom = atom;
    JSValue key = JS_AtomToValue(ctx, atom);
    if (JS_IsException(key)) {
      st = ser_engine_error(s, "property key unavailable");
    } else if (!JS_IsString(key)) {
      seg->kind = SEG_SYMBOL;
      st = ser_reject(s, GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
                      GOLPO_QJS_DETAIL_SYMBOL_KEY,
                      "unsupported value: symbol-keyed property");
    } else {
      JSPropertyDescriptor d;
      r = JS_GetOwnProperty(ctx, &d, obj, atom);
      if (r < 0) {
        st = ser_engine_error(s, "property unavailable");
      } else if (r > 0) {
        if (d.flags & JS_PROP_GETSET) {
          st = ser_reject(s, GOLPO_QJS_REASON_ACCESSOR, GOLPO_QJS_DETAIL_NONE,
                          "accessor property (getter or setter)");
        } else if (!JS_IsUndefined(d.value)) {
          /* undefined-valued properties are omitted, as in JSON. */
          if (!first) st = ser_put(s, ",", 1);
          first = false;
          if (st == ST_OK) st = ser_string(s, key);
          if (st == ST_OK) st = ser_put(s, ":", 1);
          if (st == ST_OK) st = ser_value(s, d.value);
        }
        JS_FreeValue(ctx, d.value);
        JS_FreeValue(ctx, d.getter);
        JS_FreeValue(ctx, d.setter);
      }
      /* r == 0 cannot happen (no JS ran since the keys were listed); the
       * key is skipped. */
    }
    JS_FreeValue(ctx, key);
    s->path_len--;
  }
  JS_FreePropertyEnum(ctx, tab, n);
  if (st == ST_OK) st = ser_put(s, "}", 1);
  return st;
}

static int ser_container(ser *s, JSValueConst v) {
  JSContext *ctx = s->ctx;
  golpo_qjs_sandbox *sb = s->sb;
  /* The class id, read directly: no trap of a proxy (live or revoked) can
   * fire before this. */
  if (JS_IsProxy(v)) {
    return ser_reject(s, GOLPO_QJS_REASON_PROXY, GOLPO_QJS_DETAIL_NONE,
                      "proxy object");
  }
  void *self = JS_VALUE_GET_PTR(v);
  for (int i = 0; i < s->depth; i++) {
    if (s->ancestors[i] == self) {
      return ser_reject(s, GOLPO_QJS_REASON_CYCLE, GOLPO_QJS_DETAIL_NONE,
                        "cyclic value (an object contains itself)");
    }
  }
  if (s->depth + 1 > GOLPO_QJS_MAX_VALUE_DEPTH) {
    return ser_reject(s, GOLPO_QJS_REASON_TOO_DEEP, GOLPO_QJS_DETAIL_NONE,
                      "nested deeper than 32 levels");
  }
  JSClassID cls = JS_GetClassID(v);
  if (JS_IsFunction(ctx, v)) {
    return ser_reject(s, GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
                      GOLPO_QJS_DETAIL_FUNCTION,
                      "unsupported value: function");
  }
  if (cls != sb->class_array && cls != sb->class_object) {
    char msg[128];
    JSAtom name = JS_GetClassName(sb->rt, cls);
    const char *cname = name != JS_ATOM_NULL ? JS_AtomToCString(ctx, name)
                                             : NULL;
    snprintf(msg, sizeof msg, "unsupported value: %.64s object",
             cname != NULL ? cname : "exotic");
    if (cname != NULL) JS_FreeCString(ctx, cname);
    if (name != JS_ATOM_NULL) JS_FreeAtom(ctx, name);
    clear_exception(ctx);
    return ser_reject(s, GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
                      GOLPO_QJS_DETAIL_EXOTIC, msg);
  }
  /* The [[Prototype]] slot, read directly for a non-proxy. */
  JSValue proto = JS_GetPrototype(ctx, v);
  if (JS_IsException(proto)) return ser_engine_error(s, "prototype unavailable");
  bool plain;
  if (cls == sb->class_array) {
    plain = JS_IsObject(proto) &&
            JS_VALUE_GET_PTR(proto) == JS_VALUE_GET_PTR(sb->array_proto);
  } else {
    plain = JS_IsNull(proto) ||
            (JS_IsObject(proto) &&
             JS_VALUE_GET_PTR(proto) == JS_VALUE_GET_PTR(sb->object_proto));
  }
  JS_FreeValue(ctx, proto);
  if (!plain) {
    return ser_reject(s, GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
                      GOLPO_QJS_DETAIL_PROTOTYPE,
                      "unsupported value: object with a non-plain prototype");
  }
  s->ancestors[s->depth++] = self;
  int st = cls == sb->class_array ? ser_array(s, v) : ser_object(s, v);
  s->depth--;
  return st;
}

static int ser_value(ser *s, JSValueConst v) {
  int st = ser_poll(s);
  if (st != ST_OK) return st;
  switch (JS_VALUE_GET_NORM_TAG(v)) {
    case JS_TAG_NULL:
      return ser_put(s, "null", 4);
    case JS_TAG_BOOL:
      return JS_VALUE_GET_BOOL(v) ? ser_put(s, "true", 4)
                                  : ser_put(s, "false", 5);
    case JS_TAG_INT:
    case JS_TAG_FLOAT64:
      return ser_number(s, v);
    case JS_TAG_STRING:
    case JS_TAG_STRING_ROPE:
      return ser_string(s, v);
    case JS_TAG_OBJECT:
      return ser_container(s, v);
    case JS_TAG_SYMBOL:
      return ser_reject(s, GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
                        GOLPO_QJS_DETAIL_SYMBOL, "unsupported value: symbol");
    case JS_TAG_BIG_INT:
    case JS_TAG_SHORT_BIG_INT:
      return ser_reject(s, GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
                        GOLPO_QJS_DETAIL_BIGINT, "unsupported value: BigInt");
    case JS_TAG_UNDEFINED:
      return ser_reject(s, GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
                        GOLPO_QJS_DETAIL_UNDEFINED,
                        "unsupported value: undefined");
    default:
      return ser_reject(s, GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
                        GOLPO_QJS_DETAIL_NONE, "unsupported value");
  }
}

/* Converts a value leaving the sandbox to JSON with the structural
 * serializer. A top-level undefined has no JSON (json stays NULL).
 * Consumes `v`. */
static int32_t value_to_json(golpo_qjs_sandbox *sb, JSValue v,
                             golpo_qjs_result *out) {
  JSContext *ctx = sb->ctx;
  if (JS_IsUndefined(v)) return result_code(out, GOLPO_QJS_OK, NULL);
  path_seg path[GOLPO_QJS_MAX_VALUE_DEPTH + 1];
  ser s;
  memset(&s, 0, sizeof s);
  s.sb = sb;
  s.ctx = ctx;
  s.path = path;
  s.limit = GOLPO_QJS_MAX_VALUE_BYTES;
  int st = ser_value(&s, v);
  JS_FreeValue(ctx, v);
  if (sb->fault != GOLPO_QJS_OK) st = ST_FAULT;
  switch (st) {
    case ST_OK:
      s.buf[s.len] = '\0'; /* cap + 1 bytes were allocated */
      out->json = s.buf;
      out->json_len = s.len;
      return result_code(out, GOLPO_QJS_OK, NULL);
    case ST_REJECT:
      free(s.buf);
      result_reason(out, s.reason, s.detail, s.message, &s.where);
      return result_code(out, GOLPO_QJS_E_REJECTED, NULL);
    case ST_FAULT:
      free(s.buf);
      return result_code(out, sb->fault, fault_message(sb->fault));
    default:
      free(s.buf);
      return result_code(out, GOLPO_QJS_E_INTERNAL, "out of host memory");
  }
}

/* Copies an OWN data property `name` of the non-proxy object `obj` (no
 * getter runs) into *v (a new reference). Returns 1 when found, 0 when
 * absent or not a data property. */
static int own_data(JSContext *ctx, JSValueConst obj, const char *name,
                    JSValue *v) {
  if (!JS_IsObject(obj) || JS_IsProxy(obj)) return 0;
  JSAtom atom = JS_NewAtom(ctx, name);
  if (atom == JS_ATOM_NULL) {
    clear_exception(ctx);
    return 0;
  }
  JSPropertyDescriptor d;
  int r = JS_GetOwnProperty(ctx, &d, obj, atom);
  JS_FreeAtom(ctx, atom);
  if (r < 0) {
    clear_exception(ctx);
    return 0;
  }
  if (r == 0) return 0;
  JS_FreeValue(ctx, d.getter);
  JS_FreeValue(ctx, d.setter);
  if (d.flags & JS_PROP_GETSET) {
    JS_FreeValue(ctx, d.value);
    return 0;
  }
  *v = d.value;
  return 1;
}

/* Longest `code` or `reason` (UTF-8 bytes) carried in the error-taxonomy
 * record; a longer one is left out (it cannot be a valid value). */
#define THROWN_FIELD_CAP 64

/* Longest `preparing.provider` (UTF-8 bytes) carried in the record: four
 * bytes for each of the host's 40 characters (maxPreparingProviderChars);
 * a longer one is left out (the host would drop it anyway). */
#define PREPARING_PROVIDER_CAP 160

/* Serialises `rec` (consumed) into out->json under
 * GOLPO_QJS_MAX_THROWN_DETAIL_BYTES; false when it does not fit or is
 * refused. */
static bool thrown_record_json(golpo_qjs_sandbox *sb, JSValue rec,
                               golpo_qjs_result *out) {
  path_seg path[GOLPO_QJS_MAX_VALUE_DEPTH + 1];
  ser s;
  memset(&s, 0, sizeof s);
  s.sb = sb;
  s.ctx = sb->ctx;
  s.path = path;
  s.limit = GOLPO_QJS_MAX_THROWN_DETAIL_BYTES;
  int st = ser_value(&s, rec);
  JS_FreeValue(sb->ctx, rec);
  if (st != ST_OK) {
    free(s.buf);
    return false;
  }
  s.buf[s.len] = '\0';
  free(out->json);
  out->json = s.buf;
  out->json_len = s.len;
  return true;
}

/* Adds the string `v` to `rec` as `name` when it is at most `cap` bytes of
 * UTF-8. */
static void thrown_text_cap(JSContext *ctx, JSValueConst rec,
                            const char *name, JSValueConst v, size_t cap) {
  if (!JS_IsString(v)) return;
  size_t len = 0;
  const char *c = JS_ToCStringLen(ctx, &len, v);
  if (c == NULL) {
    clear_exception(ctx);
    return;
  }
  JS_FreeCString(ctx, c);
  if (len > cap) return;
  if (JS_DefinePropertyValueStr(ctx, rec, name, JS_DupValue(ctx, v),
                                JS_PROP_C_W_E) < 0) {
    clear_exception(ctx);
  }
}

/* thrown_text_cap with THROWN_FIELD_CAP. */
static void thrown_text(JSContext *ctx, JSValueConst rec, const char *name,
                        JSValueConst v) {
  thrown_text_cap(ctx, rec, name, v, THROWN_FIELD_CAP);
}

/* Adds `preparing` (an object with the recorded `provider`, `stage` and
 * `progress`, each only when present) to `rec`. */
static void thrown_preparing(golpo_qjs_sandbox *sb, JSValueConst rec,
                             const plugin_error_rec *pe) {
  JSContext *ctx = sb->ctx;
  JSValue prep = JS_NewObjectProto(ctx, sb->object_proto);
  if (JS_IsException(prep)) {
    clear_exception(ctx);
    return;
  }
  if (JS_IsString(pe->prep_provider)) {
    thrown_text_cap(ctx, prep, "provider", pe->prep_provider,
                    PREPARING_PROVIDER_CAP);
  }
  if (JS_IsString(pe->prep_stage)) {
    thrown_text_cap(ctx, prep, "stage", pe->prep_stage, THROWN_FIELD_CAP);
  }
  if (pe->has_prep_progress && isfinite(pe->prep_progress) &&
      JS_DefinePropertyValueStr(ctx, prep, "progress",
                                JS_NewFloat64(ctx, pe->prep_progress),
                                JS_PROP_C_W_E) < 0) {
    clear_exception(ctx);
  }
  if (JS_DefinePropertyValueStr(ctx, rec, "preparing", prep, JS_PROP_C_W_E) <
      0) {
    clear_exception(ctx);
  }
}

/* (API version 5) The error-taxonomy record of a thrown `host.PluginError`,
 * as a small JSON object in out->json: `origin` ("plugin" or "host") always,
 * and `code` and `reason` (strings of at most THROWN_FIELD_CAP bytes) and
 * `retryAfterSeconds` (a finite number) when the instance has them. Read
 * from the record fixed at construction, never from properties, so no
 * plugin code runs and nothing the plugin changed afterwards matters. Any
 * other thrown value, including an Error with own `code` properties or an
 * object imitating a PluginError, gets no record (json NULL). */
static void thrown_details(golpo_qjs_sandbox *sb, JSValueConst exc,
                           golpo_qjs_result *out) {
  JSContext *ctx = sb->ctx;
  plugin_error_rec *pe = plugin_error_of(sb, exc);
  if (pe == NULL) return;
  const char *origin = pe->from_host ? "host" : "plugin";
  /* Round 0: every field; round 1: without `preparing` (so a detail that
   * does not fit can never cost the code or the retry time); round 2: the
   * origin alone. */
  for (int round = 0; round < 3; round++) {
    JSValue rec = JS_NewObjectProto(ctx, sb->object_proto);
    if (JS_IsException(rec)) {
      clear_exception(ctx);
      return;
    }
    /* Enumerable: the serializer reads only enumerable properties. */
    if (JS_DefinePropertyValueStr(ctx, rec, "origin",
                                  JS_NewString(ctx, origin),
                                  JS_PROP_C_W_E) < 0) {
      clear_exception(ctx);
      JS_FreeValue(ctx, rec);
      return;
    }
    /* Last round: the origin alone (a field was refused, for example a
     * string with a lone surrogate). */
    if (round < 2) {
      thrown_text(ctx, rec, "code", pe->code);
      thrown_text(ctx, rec, "reason", pe->reason);
      if (pe->has_retry && isfinite(pe->retry) &&
          JS_DefinePropertyValueStr(ctx, rec, "retryAfterSeconds",
                                    JS_NewFloat64(ctx, pe->retry),
                                    JS_PROP_C_W_E) < 0) {
        clear_exception(ctx);
      }
    }
    if (round == 0 && pe->has_prep) thrown_preparing(sb, rec, pe);
    if (thrown_record_json(sb, rec, out)) return;
  }
}

/* ------------------------------------------------------------------------ */
/* Strict JSON reader for host arguments. */

typedef struct reader {
  golpo_qjs_sandbox *sb;
  JSContext *ctx;
  const unsigned char *p, *end;
  char *scratch; /* decoded string bytes; as large as the whole input */
  size_t items;
  unsigned visits;
  int depth;
  path_seg path[GOLPO_QJS_MAX_VALUE_DEPTH + 2];
  int path_len;
  int32_t reason, detail;
  char message[192];
  path_buf where;
} reader;

static int rd_reject(reader *r, int32_t reason, int32_t detail,
                     const char *message) {
  if (r->sb->fault != GOLPO_QJS_OK) return ST_FAULT;
  r->reason = reason;
  r->detail = detail;
  snprintf(r->message, sizeof r->message, "arguments: %s", message);
  path_render(r->ctx, r->path, r->path_len, &r->where);
  return ST_REJECT;
}

static int rd_malformed(reader *r, const char *what) {
  return rd_reject(r, GOLPO_QJS_REASON_MALFORMED_JSON, GOLPO_QJS_DETAIL_NONE,
                   what);
}

/* A failed engine call while building: a limit fault, or out of memory. */
static int rd_engine_error(reader *r) {
  if (r->sb->fault == GOLPO_QJS_OK) set_fault(r->sb, GOLPO_QJS_E_MEMORY);
  clear_exception(r->ctx);
  return ST_FAULT;
}

static void rd_ws(reader *r) {
  while (r->p < r->end &&
         (*r->p == ' ' || *r->p == '\t' || *r->p == '\n' || *r->p == '\r')) {
    r->p++;
  }
}

static int hex4(const unsigned char *p, uint32_t *v) {
  *v = 0;
  for (int i = 0; i < 4; i++) {
    unsigned c = p[i];
    unsigned d;
    if (c >= '0' && c <= '9') d = c - '0';
    else if (c >= 'a' && c <= 'f') d = c - 'a' + 10;
    else if (c >= 'A' && c <= 'F') d = c - 'A' + 10;
    else return -1;
    *v = (*v << 4) | d;
  }
  return 0;
}

static size_t utf8_put(char *q, uint32_t cp) {
  unsigned char *u = (unsigned char *)q;
  if (cp < 0x80) {
    u[0] = (unsigned char)cp;
    return 1;
  } else if (cp < 0x800) {
    u[0] = (unsigned char)(0xC0 | (cp >> 6));
    u[1] = (unsigned char)(0x80 | (cp & 0x3F));
    return 2;
  } else if (cp < 0x10000) {
    u[0] = (unsigned char)(0xE0 | (cp >> 12));
    u[1] = (unsigned char)(0x80 | ((cp >> 6) & 0x3F));
    u[2] = (unsigned char)(0x80 | (cp & 0x3F));
    return 3;
  }
  u[0] = (unsigned char)(0xF0 | (cp >> 18));
  u[1] = (unsigned char)(0x80 | ((cp >> 12) & 0x3F));
  u[2] = (unsigned char)(0x80 | ((cp >> 6) & 0x3F));
  u[3] = (unsigned char)(0x80 | (cp & 0x3F));
  return 4;
}

/* Length of the strictly valid UTF-8 sequence at `s` (no overlong form, no
 * surrogate, at most U+10FFFF), or 0. */
static size_t utf8_valid(const unsigned char *s, size_t n) {
  unsigned c = s[0];
  if (c < 0x80) return 1;
  if (c >= 0xC2 && c <= 0xDF) {
    return n >= 2 && (s[1] & 0xC0) == 0x80 ? 2 : 0;
  }
  if (c >= 0xE0 && c <= 0xEF) {
    if (n < 3 || (s[1] & 0xC0) != 0x80 || (s[2] & 0xC0) != 0x80) return 0;
    if (c == 0xE0 && s[1] < 0xA0) return 0; /* overlong */
    if (c == 0xED && s[1] >= 0xA0) return 0; /* surrogate */
    return 3;
  }
  if (c >= 0xF0 && c <= 0xF4) {
    if (n < 4 || (s[1] & 0xC0) != 0x80 || (s[2] & 0xC0) != 0x80 ||
        (s[3] & 0xC0) != 0x80) {
      return 0;
    }
    if (c == 0xF0 && s[1] < 0x90) return 0; /* overlong */
    if (c == 0xF4 && s[1] >= 0x90) return 0; /* above U+10FFFF */
    return 4;
  }
  return 0;
}

/* Reads a JSON string at r->p (on '"') into r->scratch; *len = bytes. */
static int rd_string(reader *r, size_t *len) {
  r->p++; /* opening quote */
  char *q = r->scratch;
  for (;;) {
    if (r->p >= r->end) return rd_malformed(r, "unterminated string");
    unsigned c = *r->p;
    if (c == '"') {
      r->p++;
      break;
    }
    if (c < 0x20) return rd_malformed(r, "control character in a string");
    if (c == '\\') {
      if (r->end - r->p < 2) return rd_malformed(r, "unterminated string");
      unsigned e = r->p[1];
      r->p += 2;
      switch (e) {
        case '"': *q++ = '"'; break;
        case '\\': *q++ = '\\'; break;
        case '/': *q++ = '/'; break;
        case 'b': *q++ = '\b'; break;
        case 'f': *q++ = '\f'; break;
        case 'n': *q++ = '\n'; break;
        case 'r': *q++ = '\r'; break;
        case 't': *q++ = '\t'; break;
        case 'u': {
          uint32_t cp, lo;
          if (r->end - r->p < 4 || hex4(r->p, &cp) < 0) {
            return rd_malformed(r, "invalid \\u escape");
          }
          r->p += 4;
          if (cp >= 0xD800 && cp <= 0xDBFF) {
            if (r->end - r->p < 6 || r->p[0] != '\\' || r->p[1] != 'u' ||
                hex4(r->p + 2, &lo) < 0 || lo < 0xDC00 || lo > 0xDFFF) {
              return rd_reject(r, GOLPO_QJS_REASON_INVALID_STRING,
                               GOLPO_QJS_DETAIL_NONE,
                               "string contains a lone surrogate");
            }
            r->p += 6;
            cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
          } else if (cp >= 0xDC00 && cp <= 0xDFFF) {
            return rd_reject(r, GOLPO_QJS_REASON_INVALID_STRING,
                             GOLPO_QJS_DETAIL_NONE,
                             "string contains a lone surrogate");
          }
          q += utf8_put(q, cp);
          break;
        }
        default:
          return rd_malformed(r, "invalid escape");
      }
      continue;
    }
    size_t n = utf8_valid(r->p, (size_t)(r->end - r->p));
    if (n == 0) {
      return rd_reject(r, GOLPO_QJS_REASON_INVALID_STRING,
                       GOLPO_QJS_DETAIL_NONE, "string is not valid UTF-8");
    }
    memcpy(q, r->p, n);
    q += n;
    r->p += n;
  }
  *len = (size_t)(q - r->scratch);
  return ST_OK;
}

#define NUMBER_TOKEN_MAX 64

static int rd_number(reader *r, JSValue *out) {
  const unsigned char *start = r->p, *p = r->p, *end = r->end;
  if (p < end && *p == '-') p++;
  if (p >= end) return rd_malformed(r, "invalid number");
  if (*p == '0') {
    p++;
  } else if (*p >= '1' && *p <= '9') {
    while (p < end && *p >= '0' && *p <= '9') p++;
  } else {
    return rd_malformed(r, "invalid number");
  }
  if (p < end && *p == '.') {
    p++;
    if (p >= end || *p < '0' || *p > '9') return rd_malformed(r, "invalid number");
    while (p < end && *p >= '0' && *p <= '9') p++;
  }
  if (p < end && (*p == 'e' || *p == 'E')) {
    p++;
    if (p < end && (*p == '+' || *p == '-')) p++;
    if (p >= end || *p < '0' || *p > '9') return rd_malformed(r, "invalid number");
    while (p < end && *p >= '0' && *p <= '9') p++;
  }
  size_t n = (size_t)(p - start);
  if (n > NUMBER_TOKEN_MAX) return rd_malformed(r, "number literal too long");
  r->p = p;
  /* The grammar is checked above; the conversion (correctly rounded, locale
   * independent) is the engine's. JS_ParseJSON of a lone number creates no
   * object and consults no global. */
  char tok[NUMBER_TOKEN_MAX + 1];
  memcpy(tok, start, n);
  tok[n] = '\0';
  JSValue v = JS_ParseJSON(r->ctx, tok, n, "<number>");
  if (JS_IsException(v)) return rd_engine_error(r);
  double d = 0;
  if (!JS_IsNumber(v) || JS_ToFloat64(r->ctx, &d, v) < 0) {
    JS_FreeValue(r->ctx, v);
    return rd_engine_error(r);
  }
  if (!isfinite(d)) {
    JS_FreeValue(r->ctx, v);
    return rd_reject(r, GOLPO_QJS_REASON_UNSUPPORTED_TYPE,
                     GOLPO_QJS_DETAIL_NON_FINITE,
                     "number out of the finite range");
  }
  *out = v;
  return ST_OK;
}

static bool rd_literal(reader *r, const char *word) {
  size_t n = strlen(word);
  if ((size_t)(r->end - r->p) < n || memcmp(r->p, word, n) != 0) return false;
  r->p += n;
  return true;
}

static int rd_value(reader *r, JSValue *out);

static int rd_item(reader *r) {
  if (r->items >= GOLPO_QJS_MAX_VALUE_ITEMS) {
    return rd_reject(r, GOLPO_QJS_REASON_TOO_MANY_ITEMS, GOLPO_QJS_DETAIL_NONE,
                     "more than 5000 array elements");
  }
  r->items++;
  return ST_OK;
}

static int rd_array(reader *r, JSValue *out) {
  JSContext *ctx = r->ctx;
  r->p++; /* '[' */
  JSValue arr = JS_NewArray(ctx);
  if (JS_IsException(arr)) return rd_engine_error(r);
  int st = ST_OK;
  rd_ws(r);
  if (r->p < r->end && *r->p == ']') {
    r->p++;
  } else {
    for (uint32_t i = 0;; i++) {
      path_seg *seg = &r->path[r->path_len++];
      seg->kind = SEG_INDEX;
      seg->index = i;
      JSValue v = JS_UNDEFINED;
      st = rd_item(r);
      if (st == ST_OK) st = rd_value(r, &v);
      if (st == ST_OK &&
          JS_DefinePropertyValueUint32(ctx, arr, i, v, JS_PROP_C_W_E) < 0) {
        st = rd_engine_error(r);
      }
      if (st != ST_OK) break;
      r->path_len--;
      rd_ws(r);
      if (r->p < r->end && *r->p == ',') {
        r->p++;
        continue;
      }
      if (r->p < r->end && *r->p == ']') {
        r->p++;
        break;
      }
      st = rd_malformed(r, "expected ',' or ']'");
      break;
    }
  }
  if (st != ST_OK) {
    JS_FreeValue(ctx, arr);
    return st;
  }
  *out = arr;
  return ST_OK;
}

static int rd_object(reader *r, JSValue *out) {
  JSContext *ctx = r->ctx;
  r->p++; /* '{' */
  JSValue obj = JS_NewObjectProto(ctx, r->sb->object_proto);
  if (JS_IsException(obj)) return rd_engine_error(r);
  int st = ST_OK;
  rd_ws(r);
  if (r->p < r->end && *r->p == '}') {
    r->p++;
  } else {
    for (;;) {
      rd_ws(r);
      if (r->p >= r->end || *r->p != '"') {
        st = rd_malformed(r, "expected a string key");
        break;
      }
      size_t klen = 0;
      st = rd_string(r, &klen);
      if (st != ST_OK) break;
      path_seg *seg = &r->path[r->path_len++];
      seg->kind = SEG_TEXT;
      seg_set_text(seg, r->scratch, klen);
      JSAtom atom = JS_NewAtomLen(ctx, r->scratch, klen);
      if (atom == JS_ATOM_NULL) {
        st = rd_engine_error(r);
        break;
      }
      /* A repeated key would silently replace the first value. */
      int has = JS_GetOwnProperty(ctx, NULL, obj, atom);
      if (has != 0) {
        JS_FreeAtom(ctx, atom);
        st = has < 0 ? rd_engine_error(r)
                     : rd_reject(r, GOLPO_QJS_REASON_DUPLICATE_KEY,
                                 GOLPO_QJS_DETAIL_NONE, "duplicate key");
        break;
      }
      rd_ws(r);
      if (r->p >= r->end || *r->p != ':') {
        JS_FreeAtom(ctx, atom);
        st = rd_malformed(r, "expected ':'");
        break;
      }
      r->p++;
      /* Object properties are not items (bounded by the 2 MiB input). */
      JSValue v = JS_UNDEFINED;
      st = rd_value(r, &v);
      /* Define, never assign: no setter (including the __proto__ accessor
       * of Object.prototype) is consulted, and `__proto__` becomes an own
       * data property. */
      if (st == ST_OK &&
          JS_DefinePropertyValue(ctx, obj, atom, v, JS_PROP_C_W_E) < 0) {
        st = rd_engine_error(r);
      }
      JS_FreeAtom(ctx, atom);
      if (st != ST_OK) break;
      r->path_len--;
      rd_ws(r);
      if (r->p < r->end && *r->p == ',') {
        r->p++;
        continue;
      }
      if (r->p < r->end && *r->p == '}') {
        r->p++;
        break;
      }
      st = rd_malformed(r, "expected ',' or '}'");
      break;
    }
  }
  if (st != ST_OK) {
    JS_FreeValue(ctx, obj);
    return st;
  }
  *out = obj;
  return ST_OK;
}

static int rd_value(reader *r, JSValue *out) {
  if (++r->visits % POLL_EVERY == 0 && limits_tripped(r->sb)) return ST_FAULT;
  rd_ws(r);
  if (r->p >= r->end) return rd_malformed(r, "unexpected end of input");
  switch (*r->p) {
    case '{':
    case '[': {
      if (r->depth + 1 > GOLPO_QJS_MAX_VALUE_DEPTH) {
        return rd_reject(r, GOLPO_QJS_REASON_TOO_DEEP, GOLPO_QJS_DETAIL_NONE,
                         "nested deeper than 32 levels");
      }
      r->depth++;
      int st = *r->p == '{' ? rd_object(r, out) : rd_array(r, out);
      r->depth--;
      return st;
    }
    case '"': {
      size_t len = 0;
      int st = rd_string(r, &len);
      if (st != ST_OK) return st;
      JSValue v = JS_NewStringLen(r->ctx, r->scratch, len);
      if (JS_IsException(v)) return rd_engine_error(r);
      *out = v;
      return ST_OK;
    }
    case 't':
      if (rd_literal(r, "true")) {
        *out = JS_TRUE;
        return ST_OK;
      }
      break;
    case 'f':
      if (rd_literal(r, "false")) {
        *out = JS_FALSE;
        return ST_OK;
      }
      break;
    case 'n':
      if (rd_literal(r, "null")) {
        *out = JS_NULL;
        return ST_OK;
      }
      break;
    default:
      if (*r->p == '-' || (*r->p >= '0' && *r->p <= '9')) {
        return rd_number(r, out);
      }
  }
  return rd_malformed(r, "unexpected character");
}

/* Builds the arguments (a JSON array of at most GOLPO_QJS_MAX_ARGS values)
 * from host bytes into argv. On success *argc values are owned by the
 * caller; otherwise `out` holds the refusal or fault and nothing is left
 * allocated. */
static int32_t json_to_args(golpo_qjs_sandbox *sb, const char *json,
                            size_t len, JSValue *argv, int *argc,
                            golpo_qjs_result *out) {
  JSContext *ctx = sb->ctx;
  *argc = 0;
  reader *r = calloc(1, sizeof(reader));
  if (r == NULL) return result_code(out, GOLPO_QJS_E_INTERNAL, "out of host memory");
  r->sb = sb;
  r->ctx = ctx;
  r->p = (const unsigned char *)json;
  r->end = r->p + len;
  int st = ST_OK;
  int n = 0;
  if (len > GOLPO_QJS_MAX_VALUE_BYTES) {
    st = rd_reject(r, GOLPO_QJS_REASON_TOO_LARGE, GOLPO_QJS_DETAIL_NONE,
                   "larger than 2 MiB of JSON");
  } else if ((r->scratch = malloc(len + 1)) == NULL) {
    st = ST_HOST_OOM;
  } else {
    rd_ws(r);
    if (r->p >= r->end || *r->p != '[') {
      st = rd_malformed(r, "arguments must be a JSON array");
    } else {
      r->p++;
      rd_ws(r);
      if (r->p < r->end && *r->p == ']') {
        r->p++;
      } else {
        for (;;) {
          if (n == GOLPO_QJS_MAX_ARGS) {
            st = rd_malformed(r, "too many arguments");
            break;
          }
          path_seg *seg = &r->path[r->path_len++];
          seg->kind = SEG_INDEX;
          seg->index = (uint32_t)n;
          st = rd_value(r, &argv[n]);
          if (st != ST_OK) break;
          n++;
          r->path_len--;
          rd_ws(r);
          if (r->p < r->end && *r->p == ',') {
            r->p++;
            continue;
          }
          if (r->p < r->end && *r->p == ']') {
            r->p++;
            break;
          }
          st = rd_malformed(r, "expected ',' or ']'");
          break;
        }
      }
      if (st == ST_OK) {
        rd_ws(r);
        if (r->p != r->end) {
          r->path_len = 0;
          st = rd_malformed(r, "trailing characters after the array");
        }
      }
    }
  }
  if (sb->fault != GOLPO_QJS_OK) st = ST_FAULT;
  int32_t code;
  switch (st) {
    case ST_OK:
      *argc = n;
      code = GOLPO_QJS_OK;
      break;
    case ST_REJECT:
      result_reason(out, r->reason, r->detail, r->message, &r->where);
      code = result_code(out, GOLPO_QJS_E_INVALID_ARGUMENT, NULL);
      break;
    case ST_FAULT:
      code = result_code(out, sb->fault, fault_message(sb->fault));
      break;
    default:
      code = result_code(out, GOLPO_QJS_E_INTERNAL, "out of host memory");
  }
  if (st != ST_OK) {
    for (int i = 0; i < n; i++) JS_FreeValue(ctx, argv[i]);
  }
  free(r->scratch);
  free(r);
  return code;
}

/* Final step of an entry point that produced `v` (possibly JS_EXCEPTION). */
static int32_t finish_value(golpo_qjs_sandbox *sb, JSValue v,
                            golpo_qjs_result *out) {
  if (JS_IsException(v)) return finish_exception(sb, out);
  if (sb->fault != GOLPO_QJS_OK) {
    JS_FreeValue(sb->ctx, v);
    return result_code(out, sb->fault, fault_message(sb->fault));
  }
  return value_to_json(sb, v, out);
}

/* Settles a promise value: pending (kept), fulfilled or rejected. Consumes
 * `promise`. */
static int32_t finish_promise(golpo_qjs_sandbox *sb, JSValue promise,
                              golpo_qjs_result *out) {
  JSContext *ctx = sb->ctx;
  switch (JS_PromiseState(ctx, promise)) {
    case JS_PROMISE_PENDING:
      if (sb->has_pending) JS_FreeValue(ctx, sb->pending);
      sb->pending = promise;
      sb->has_pending = true;
      return result_code(out, GOLPO_QJS_PENDING, NULL);
    case JS_PROMISE_FULFILLED: {
      JSValue v = JS_PromiseResult(ctx, promise);
      JS_FreeValue(ctx, promise);
      return finish_value(sb, v, out);
    }
    case JS_PROMISE_REJECTED: {
      JSValue reason = JS_PromiseResult(ctx, promise);
      JS_FreeValue(ctx, promise);
      return finish_thrown(sb, reason, out);
    }
    default:
      JS_FreeValue(ctx, promise);
      set_fault(sb, GOLPO_QJS_E_INTERNAL);
      return result_code(out, sb->fault, fault_message(sb->fault));
  }
}

/* ------------------------------------------------------------------------ */
/* Entry and exit of every entry point that may run JS. */

static int32_t enter(golpo_qjs_sandbox *sb, golpo_qjs_result *out) {
  if (out != NULL) result_init(out);
  if (!sandbox_valid(sb)) {
    return out ? result_code(out, GOLPO_QJS_E_INVALID_HANDLE, "invalid sandbox")
               : GOLPO_QJS_E_INVALID_HANDLE;
  }
  if (out == NULL) return GOLPO_QJS_E_INVALID_ARGUMENT;
  if (__atomic_exchange_n(&sb->busy, 1, __ATOMIC_SEQ_CST) != 0) {
    return result_code(out, GOLPO_QJS_E_STATE, "sandbox is busy");
  }
  if (sb->fault != GOLPO_QJS_OK) {
    __atomic_store_n(&sb->busy, 0, __ATOMIC_SEQ_CST);
    return result_code(out, GOLPO_QJS_E_FAULTED, fault_message(sb->fault));
  }
  if (!anchor_stack(sb)) {
    __atomic_store_n(&sb->busy, 0, __ATOMIC_SEQ_CST);
    return result_code(out, GOLPO_QJS_E_STACK,
                       "not enough native stack on this thread");
  }
  segment_start(sb);
  if (limits_tripped(sb)) {
    segment_end(sb);
    __atomic_store_n(&sb->busy, 0, __ATOMIC_SEQ_CST);
    return result_code(out, sb->fault, fault_message(sb->fault));
  }
  return GOLPO_QJS_OK;
}

static int32_t leave(golpo_qjs_sandbox *sb, int32_t code) {
  segment_end(sb);
  __atomic_store_n(&sb->busy, 0, __ATOMIC_SEQ_CST);
  return code;
}

/* ------------------------------------------------------------------------ */
/* Sandbox creation. */

static bool delete_own(JSContext *ctx, JSValueConst obj, const char *name) {
  JSAtom atom = JS_NewAtom(ctx, name);
  if (atom == JS_ATOM_NULL) return false;
  bool ok = JS_DeleteProperty(ctx, obj, atom, 0) == 1 &&
            JS_GetOwnProperty(ctx, NULL, obj, atom) == 0;
  JS_FreeAtom(ctx, atom);
  return ok;
}

/* Captures the intrinsic getter of Error.prototype.stack. */
static bool capture_stack_getter(golpo_qjs_sandbox *sb, JSValueConst error) {
  JSContext *ctx = sb->ctx;
  JSValue proto = JS_GetPropertyStr(ctx, error, "prototype");
  bool ok = false;
  if (JS_IsObject(proto)) {
    JSAtom atom = JS_NewAtom(ctx, "stack");
    JSPropertyDescriptor d;
    if (atom != JS_ATOM_NULL && JS_GetOwnProperty(ctx, &d, proto, atom) == 1) {
      if ((d.flags & JS_PROP_GETSET) && JS_IsFunction(ctx, d.getter)) {
        sb->stack_getter = JS_DupValue(ctx, d.getter);
        ok = true;
      }
      JS_FreeValue(ctx, d.value);
      JS_FreeValue(ctx, d.getter);
      JS_FreeValue(ctx, d.setter);
    }
    JS_FreeAtom(ctx, atom);
  }
  JS_FreeValue(ctx, proto);
  return ok;
}

static bool install_intrinsics(golpo_qjs_sandbox *sb) {
  JSContext *ctx = sb->ctx;
  /* Selected one by one instead of JS_NewContext, which would also add
   * WeakRef/FinalizationRegistry, performance, DOMException and atob/btoa. */
  if (JS_AddIntrinsicBaseObjects(ctx) || JS_AddIntrinsicDate(ctx) ||
      JS_AddIntrinsicEval(ctx) || JS_AddIntrinsicRegExp(ctx) ||
      JS_AddIntrinsicJSON(ctx) || JS_AddIntrinsicProxy(ctx) ||
      JS_AddIntrinsicMapSet(ctx) || JS_AddIntrinsicTypedArrays(ctx) ||
      JS_AddIntrinsicPromise(ctx)) {
    return false;
  }
  JS_AddIntrinsicRegExpCompiler(ctx);

  JSValue global = JS_GetGlobalObject(ctx);
  /* JS_AddIntrinsicTypedArrays always adds these two (shared memory and a
   * timing side channel); nothing else holds them, so deleting the globals
   * makes them unreachable. */
  bool ok = delete_own(ctx, global, "SharedArrayBuffer") &&
            delete_own(ctx, global, "Atomics");
  JSValue error = JS_GetPropertyStr(ctx, global, "Error");
  ok = ok && JS_IsObject(error) &&
       /* V8 extensions: prepareStackTrace and a stackTraceLimit object with
        * valueOf would run plugin code inside the engine's error
        * construction, including the uncatchable interrupt error. */
       delete_own(ctx, error, "prepareStackTrace") &&
       delete_own(ctx, error, "stackTraceLimit") &&
       delete_own(ctx, error, "captureStackTrace") &&
       capture_stack_getter(sb, error);
  JS_FreeValue(ctx, error);
  JS_FreeValue(ctx, global);
  return ok;
}

/* Captures what the value boundary compares against, from objects the
 * engine creates itself (no plugin code has run yet). */
static bool capture_value_intrinsics(golpo_qjs_sandbox *sb) {
  JSContext *ctx = sb->ctx;
  JSValue o = JS_NewObject(ctx);
  JSValue a = JS_NewArray(ctx);
  bool ok = false;
  if (JS_IsObject(o) && JS_IsObject(a)) {
    sb->class_object = JS_GetClassID(o);
    sb->class_array = JS_GetClassID(a);
    sb->object_proto = JS_GetPrototype(ctx, o);
    sb->array_proto = JS_GetPrototype(ctx, a);
    sb->atom_length = JS_NewAtom(ctx, "length");
    ok = JS_IsObject(sb->object_proto) && JS_IsObject(sb->array_proto) &&
         sb->atom_length != JS_ATOM_NULL && sb->class_object != sb->class_array;
  }
  JS_FreeValue(ctx, o);
  JS_FreeValue(ctx, a);
  return ok;
}

static void free_value_intrinsics(golpo_qjs_sandbox *sb) {
  JS_FreeValue(sb->ctx, sb->object_proto);
  JS_FreeValue(sb->ctx, sb->array_proto);
  if (sb->atom_length != JS_ATOM_NULL) JS_FreeAtom(sb->ctx, sb->atom_length);
  sb->object_proto = JS_UNDEFINED;
  sb->array_proto = JS_UNDEFINED;
  sb->atom_length = JS_ATOM_NULL;
}

GOLPO_QJS_EXPORT int32_t golpo_qjs_api_version(void) {
  return GOLPO_QJS_API_VERSION;
}

GOLPO_QJS_EXPORT golpo_qjs_sandbox *golpo_qjs_sandbox_new(
    size_t memory_limit, size_t max_stack_size, int32_t *cancel_flag) {
  if (memory_limit < GOLPO_QJS_MIN_MEMORY_LIMIT ||
      memory_limit > GOLPO_QJS_MAX_MEMORY_LIMIT ||
      max_stack_size < GOLPO_QJS_MIN_STACK_SIZE ||
      max_stack_size > GOLPO_QJS_MAX_STACK_SIZE ||
      ((uintptr_t)cancel_flag % _Alignof(int32_t)) != 0) {
    return NULL;
  }
  golpo_qjs_sandbox *sb = calloc(1, sizeof(*sb));
  if (sb == NULL) return NULL;
  sb->mem_limit = memory_limit;
  sb->max_stack = max_stack_size;
  sb->cancel_flag = cancel_flag;
  sb->budget_ns = 0; /* spent until golpo_qjs_set_cpu_budget */
  sb->pending = JS_UNDEFINED;
  sb->stack_getter = JS_UNDEFINED;
  sb->object_proto = JS_UNDEFINED;
  sb->array_proto = JS_UNDEFINED;
  sb->atom_length = JS_ATOM_NULL;

  sb->rt = JS_NewRuntime2(&sandbox_malloc_functions, sb);
  if (sb->rt == NULL) {
    free(sb);
    return NULL;
  }
  /* Second line behind the counting allocator. The allocator counts a
   * larger header per block than the engine's own tally, so it trips first
   * on gradual growth; a single request above this limit is refused by the
   * engine before it reaches the allocator, with an uncatchable
   * "out of memory" InternalError that finish_thrown maps to
   * GOLPO_QJS_E_MEMORY. */
  JS_SetMemoryLimit(sb->rt, memory_limit + memory_limit / 4);
  JS_SetCanBlock(sb->rt, false);
  JS_SetStackOverflowHandler(sb->rt, stack_overflow_handler, sb);
  /* No JS_SetModuleLoaderFunc: import() rejects, and only scripts are ever
   * evaluated, so static import is a syntax error. */
  if (!anchor_stack(sb)) goto fail;

  sb->ctx = JS_NewContextRaw(sb->rt);
  if (sb->ctx == NULL) goto fail;
  /* The host bridge's member functions find their sandbox here. */
  JS_SetContextOpaque(sb->ctx, sb);
  if (!install_intrinsics(sb) || !capture_value_intrinsics(sb) ||
      sb->fault != GOLPO_QJS_OK) {
    goto fail;
  }
  if (JS_HasException(sb->ctx)) goto fail;
  /* Last: the engine polls inside its long native loops too, and the budget
   * is zero until golpo_qjs_set_cpu_budget, so building the global object
   * would trip it. */
  JS_SetInterruptHandler(sb->rt, interrupt_handler, sb);

  sb->magic = SANDBOX_MAGIC;
  return sb;

fail:
  if (sb->ctx != NULL) {
    clear_exception(sb->ctx);
    free_value_intrinsics(sb);
    JS_FreeValue(sb->ctx, sb->stack_getter);
    JS_FreeContext(sb->ctx);
  }
  JS_FreeRuntime(sb->rt);
  free(sb);
  return NULL;
}

GOLPO_QJS_EXPORT int32_t golpo_qjs_sandbox_free(golpo_qjs_sandbox *sb) {
  if (!sandbox_valid(sb)) return GOLPO_QJS_E_INVALID_HANDLE;
  if (__atomic_exchange_n(&sb->busy, 1, __ATOMIC_SEQ_CST) != 0) {
    return GOLPO_QJS_E_STATE;
  }
  sb->magic = 0;
  /* Nothing below reads the flag; drop the caller's pointer first so that
   * no path can touch it once its owner may free it (review of task 2.5). */
  sb->cancel_flag = NULL;
  host_clear(sb);
  free(sb->host);
  sb->host = NULL;
  if (sb->has_pending) JS_FreeValue(sb->ctx, sb->pending);
  sb->has_pending = false;
  free_value_intrinsics(sb);
  JS_FreeValue(sb->ctx, sb->stack_getter);
  JS_FreeContext(sb->ctx);
  JS_FreeRuntime(sb->rt);
#ifdef GOLPO_QJS_CHECK_LEAKS
  /* tool/sanitize.sh only: every byte the engine took must be back. */
  if (sb->mem_used != 0) {
    fprintf(stderr, "golpo_qjs: the engine leaked %zu bytes\n", sb->mem_used);
    abort();
  }
#endif
  memset(sb, 0, sizeof(*sb));
  free(sb);
  return GOLPO_QJS_OK;
}

GOLPO_QJS_EXPORT void golpo_qjs_sandbox_finalize(void *sandbox) {
  (void)golpo_qjs_sandbox_free((golpo_qjs_sandbox *)sandbox);
}

GOLPO_QJS_EXPORT int32_t golpo_qjs_sandbox_fault(golpo_qjs_sandbox *sb) {
  if (!sandbox_valid(sb)) return GOLPO_QJS_E_INVALID_HANDLE;
  return sb->fault;
}

GOLPO_QJS_EXPORT int32_t golpo_qjs_set_cpu_budget(golpo_qjs_sandbox *sb,
                                                  uint64_t budget_us) {
  if (!sandbox_valid(sb)) return GOLPO_QJS_E_INVALID_HANDLE;
  if (budget_us == 0 || budget_us > UINT64_MAX / 1000) {
    return GOLPO_QJS_E_INVALID_ARGUMENT;
  }
  if (__atomic_load_n(&sb->busy, __ATOMIC_SEQ_CST) != 0) {
    return GOLPO_QJS_E_STATE;
  }
  if (sb->fault != GOLPO_QJS_OK) return GOLPO_QJS_E_FAULTED;
  sb->budget_ns = budget_us * 1000;
  sb->used_ns = 0;
  return GOLPO_QJS_OK;
}

GOLPO_QJS_EXPORT uint64_t golpo_qjs_cpu_used_us(golpo_qjs_sandbox *sb) {
  if (!sandbox_valid(sb)) return 0;
  return sb->used_ns / 1000;
}

/* ------------------------------------------------------------------------ */
/* Entry points. */

/* Looks up the own property `name` of the global object through its
 * descriptor (no getter, setter or Proxy trap runs: the global object is an
 * ordinary object) and classifies it. When `fn` is not NULL and the kind is
 * GOLPO_QJS_GLOBAL_FUNCTION, *fn receives a new reference to the function.
 * Returns -1 with an exception pending in the context on engine failure. */
static int lookup_global(golpo_qjs_sandbox *sb, const char *name,
                         size_t name_len, int32_t *kind, JSValue *fn) {
  JSContext *ctx = sb->ctx;
  *kind = GOLPO_QJS_GLOBAL_ABSENT;
  JSAtom atom = JS_NewAtomLen(ctx, name, name_len);
  if (atom == JS_ATOM_NULL) return -1;
  JSValue global = JS_GetGlobalObject(ctx);
  JSPropertyDescriptor d;
  int r = JS_GetOwnProperty(ctx, &d, global, atom);
  JS_FreeAtom(ctx, atom);
  JS_FreeValue(ctx, global);
  if (r < 0) return -1;
  if (r == 1) {
    if (d.flags & JS_PROP_GETSET) {
      *kind = GOLPO_QJS_GLOBAL_ACCESSOR;
    } else if (JS_IsFunction(ctx, d.value)) {
      *kind = GOLPO_QJS_GLOBAL_FUNCTION;
      if (fn != NULL) *fn = JS_DupValue(ctx, d.value);
    } else {
      *kind = GOLPO_QJS_GLOBAL_NOT_FUNCTION;
    }
    JS_FreeValue(ctx, d.value);
    JS_FreeValue(ctx, d.getter);
    JS_FreeValue(ctx, d.setter);
  }
  return 0;
}

GOLPO_QJS_EXPORT int32_t golpo_qjs_inspect_global(golpo_qjs_sandbox *sb,
                                                  const char *name,
                                                  size_t name_len,
                                                  int32_t *out_kind,
                                                  golpo_qjs_result *out) {
  if (out_kind != NULL) *out_kind = GOLPO_QJS_GLOBAL_ABSENT;
  int32_t code = enter(sb, out);
  if (code != GOLPO_QJS_OK) return code;
  if (name == NULL || name_len == 0 || name_len > GOLPO_QJS_MAX_NAME_BYTES ||
      out_kind == NULL) {
    return leave(sb, result_code(out, GOLPO_QJS_E_INVALID_ARGUMENT,
                                 "invalid inspect arguments"));
  }
  int32_t kind = GOLPO_QJS_GLOBAL_ABSENT;
  if (lookup_global(sb, name, name_len, &kind, NULL) < 0) {
    return leave(sb, finish_exception(sb, out));
  }
  *out_kind = kind;
  return leave(sb, result_code(out, GOLPO_QJS_OK, NULL));
}

GOLPO_QJS_EXPORT int32_t golpo_qjs_eval(golpo_qjs_sandbox *sb,
                                        const char *source, size_t source_len,
                                        const char *filename,
                                        size_t filename_len, int32_t flags,
                                        golpo_qjs_result *out) {
  int32_t code = enter(sb, out);
  if (code != GOLPO_QJS_OK) return code;
  if ((source == NULL && source_len != 0) ||
      source_len > GOLPO_QJS_MAX_SOURCE_BYTES ||
      (filename == NULL && filename_len != 0) ||
      filename_len > GOLPO_QJS_MAX_NAME_BYTES ||
      (filename_len != 0 && memchr(filename, '\0', filename_len) != NULL) ||
      (flags & ~GOLPO_QJS_EVAL_STRICT) != 0) {
    return leave(sb, result_code(out, GOLPO_QJS_E_INVALID_ARGUMENT,
                                 "invalid eval arguments"));
  }
  /* QuickJS's parser needs a NUL after the source. */
  char *src = malloc(source_len + 1);
  if (src == NULL) {
    return leave(sb, result_code(out, GOLPO_QJS_E_INTERNAL, "out of host memory"));
  }
  if (source_len != 0) memcpy(src, source, source_len);
  src[source_len] = '\0';
  char name[GOLPO_QJS_MAX_NAME_BYTES + 1];
  if (filename_len == 0) {
    strcpy(name, "<plugin>");
  } else {
    memcpy(name, filename, filename_len);
    name[filename_len] = '\0';
  }
  sb->ran_code = true;
  int eval_flags = JS_EVAL_TYPE_GLOBAL;
  if (flags & GOLPO_QJS_EVAL_STRICT) eval_flags |= JS_EVAL_FLAG_STRICT;
  JSValue v = JS_Eval(sb->ctx, src, source_len, name, eval_flags);
  free(src);
  return leave(sb, finish_value(sb, v, out));
}

GOLPO_QJS_EXPORT int32_t golpo_qjs_call(golpo_qjs_sandbox *sb,
                                        const char *name, size_t name_len,
                                        const char *args_json, size_t args_len,
                                        golpo_qjs_result *out) {
  int32_t code = enter(sb, out);
  if (code != GOLPO_QJS_OK) return code;
  if (name == NULL || name_len == 0 || name_len > GOLPO_QJS_MAX_NAME_BYTES ||
      args_json == NULL || args_len == 0) {
    return leave(sb, result_code(out, GOLPO_QJS_E_INVALID_ARGUMENT,
                                 "invalid call arguments"));
  }
  JSContext *ctx = sb->ctx;

  /* Find the function as an own data property: no getter runs. */
  JSValue fn = JS_UNDEFINED;
  int32_t kind = GOLPO_QJS_GLOBAL_ABSENT;
  if (lookup_global(sb, name, name_len, &kind, &fn) < 0) {
    return leave(sb, finish_exception(sb, out));
  }
  if (kind != GOLPO_QJS_GLOBAL_FUNCTION) {
    return leave(sb, result_code(out, GOLPO_QJS_E_NOT_FOUND,
                                 "no global function with that name"));
  }

  /* Build the arguments from host JSON (no plugin code runs). */
  JSValue argv[GOLPO_QJS_MAX_ARGS];
  int n = 0;
  code = json_to_args(sb, args_json, args_len, argv, &n, out);
  if (code != GOLPO_QJS_OK) {
    JS_FreeValue(ctx, fn);
    return leave(sb, code);
  }
  sb->ran_code = true;
  JSValue ret = JS_Call(ctx, fn, JS_UNDEFINED, n, argv);
  for (int i = 0; i < n; i++) JS_FreeValue(ctx, argv[i]);
  JS_FreeValue(ctx, fn);

  if (!JS_IsException(ret) && sb->fault == GOLPO_QJS_OK && JS_IsPromise(ret)) {
    return leave(sb, finish_promise(sb, ret, out));
  }
  return leave(sb, finish_value(sb, ret, out));
}

GOLPO_QJS_EXPORT int32_t golpo_qjs_run_pending_jobs(golpo_qjs_sandbox *sb,
                                                    int32_t max_jobs,
                                                    int32_t *out_executed,
                                                    golpo_qjs_result *out) {
  if (out_executed != NULL) *out_executed = 0;
  int32_t code = enter(sb, out);
  if (code != GOLPO_QJS_OK) return code;
  if (max_jobs <= 0) {
    return leave(sb, result_code(out, GOLPO_QJS_E_INVALID_ARGUMENT,
                                 "max_jobs must be positive"));
  }
  int32_t executed = 0;
  code = GOLPO_QJS_OK;
  while (executed < max_jobs && JS_IsJobPending(sb->rt)) {
    JSContext *job_ctx = NULL;
    int r = JS_ExecutePendingJob(sb->rt, &job_ctx);
    if (r == 0) break;
    executed++;
    if (r < 0) {
      code = finish_exception(sb, out);
      break;
    }
    /* Between jobs as well as inside them. */
    if (limits_tripped(sb)) {
      code = result_code(out, sb->fault, fault_message(sb->fault));
      break;
    }
  }
  if (code == GOLPO_QJS_OK) {
    if (sb->fault != GOLPO_QJS_OK) {
      code = result_code(out, sb->fault, fault_message(sb->fault));
    } else {
      code = result_code(out, GOLPO_QJS_OK, NULL);
    }
  }
  if (out_executed != NULL) *out_executed = executed;
  return leave(sb, code);
}

GOLPO_QJS_EXPORT int32_t golpo_qjs_poll_result(golpo_qjs_sandbox *sb,
                                               golpo_qjs_result *out) {
  int32_t code = enter(sb, out);
  if (code != GOLPO_QJS_OK) return code;
  if (!sb->has_pending) {
    return leave(sb, result_code(out, GOLPO_QJS_E_STATE, "no call in flight"));
  }
  if (JS_PromiseState(sb->ctx, sb->pending) == JS_PROMISE_PENDING) {
    return leave(sb, result_code(out, GOLPO_QJS_PENDING, NULL));
  }
  JSValue promise = sb->pending;
  sb->pending = JS_UNDEFINED;
  sb->has_pending = false;
  return leave(sb, finish_promise(sb, promise, out));
}

GOLPO_QJS_EXPORT void golpo_qjs_result_free(golpo_qjs_result *result) {
  if (result == NULL) return;
  free(result->json);
  free(result->error_name);
  free(result->error_message);
  free(result->error_stack);
  free(result->error_path);
  memset(result, 0, sizeof(*result));
}

GOLPO_QJS_EXPORT void golpo_qjs_flag_store(int32_t *flag, int32_t value) {
  if (flag == NULL) return;
  __atomic_store_n(flag, value, __ATOMIC_SEQ_CST);
}

GOLPO_QJS_EXPORT int32_t golpo_qjs_flag_load(int32_t *flag) {
  if (flag == NULL) return 0;
  return __atomic_load_n(flag, __ATOMIC_SEQ_CST);
}

/* ------------------------------------------------------------------------ */
/* Host bridge (API version 4, task 2.6). How plugin code reaches the host:
 *
 * - The host defines members (golpo_qjs_host_define) and installs them
 *   (golpo_qjs_host_install) BEFORE any plugin code runs. Each member is a
 *   native function (JS_NewCFunctionData) whose only state is its member
 *   index (the `magic` value): there is no JS-visible bridge object, port,
 *   id table or callback a plugin could replace or observe. `host`, its
 *   namespaces and the functions are frozen, the objects have a null
 *   prototype, and `globalThis.host` is non-writable and non-configurable,
 *   so plugin code can neither replace nor shadow it on the global object.
 * - Calling an async member serialises its arguments with the structural
 *   serializer (no plugin code runs, same limits as a returned value), then
 *   creates a promise with the realm's intrinsic Promise (never the
 *   plugin's `Promise` global) and queues a request with a fresh id chosen
 *   here. Plugin code never sees or chooses ids, so it cannot address
 *   another request; the resolving functions stay in this table, out of
 *   the plugin's reach.
 * - The host drains the queue with golpo_qjs_host_next and later settles
 *   each taken request exactly once with golpo_qjs_host_settle; the entry
 *   is removed before any JS runs, so a duplicate or late settle finds
 *   nothing (GOLPO_QJS_E_NOT_FOUND) and runs nothing. Values given to the
 *   plugin are built by the strict JSON reader (pristine objects).
 * - Notify members (logging) queue an entry and return undefined; their
 *   size and number are bounded here and the excess is counted, not kept. */

static void host_entry_free(golpo_qjs_sandbox *sb, host_entry *e) {
  free(e->json);
  e->json = NULL;
  if (!e->notify) {
    JS_FreeValue(sb->ctx, e->resolve);
    JS_FreeValue(sb->ctx, e->reject);
  }
  e->resolve = JS_UNDEFINED;
  e->reject = JS_UNDEFINED;
}

static void host_remove(golpo_qjs_sandbox *sb, int i) {
  host_entry *e = &sb->host[i];
  if (!e->posted) sb->host_bytes -= e->len;
  if (e->notify) {
    sb->host_notify--;
  } else {
    sb->host_async--;
  }
  host_entry_free(sb, e);
  memmove(&sb->host[i], &sb->host[i + 1],
          (size_t)(sb->host_len - i - 1) * sizeof(host_entry));
  sb->host_len--;
}

/* Drops every outstanding request without running any code. */
static void host_clear(golpo_qjs_sandbox *sb) {
  for (int i = 0; i < sb->host_len; i++) host_entry_free(sb, &sb->host[i]);
  sb->host_len = 0;
  sb->host_async = 0;
  sb->host_notify = 0;
  sb->host_bytes = 0;
}

/* Appends a request (taking `json` and the resolving functions); false
 * when the table is full or ids are exhausted (nothing is taken then). */
static bool host_push(golpo_qjs_sandbox *sb, int32_t member, bool notify,
                      int32_t flags, char *json, size_t len, JSValue resolve,
                      JSValue reject) {
  if (sb->host == NULL) {
    sb->host = calloc(HOST_ENTRY_CAP, sizeof(host_entry));
    if (sb->host == NULL) return false;
  }
  if (sb->host_len >= HOST_ENTRY_CAP || sb->host_last_id == UINT32_MAX) {
    return false;
  }
  host_entry *e = &sb->host[sb->host_len++];
  e->id = ++sb->host_last_id;
  e->member = member;
  e->flags = flags;
  e->notify = notify;
  e->posted = false;
  e->json = json;
  e->len = len;
  e->resolve = resolve;
  e->reject = reject;
  sb->host_bytes += len;
  if (notify) {
    sb->host_notify++;
  } else {
    sb->host_async++;
  }
  return true;
}

/* Serialises call arguments as a JSON array under `limit` bytes. Trailing
 * undefined arguments are dropped and other undefined arguments become null
 * (as JSON.stringify does for array elements); everything else follows the
 * rules for values leaving the sandbox, with the arguments array itself not
 * counting towards depth or items. On ST_REJECT `out` holds the reason. */
static int args_to_json(golpo_qjs_sandbox *sb, int argc, JSValueConst *argv,
                        size_t limit, char **json, size_t *len,
                        golpo_qjs_result *out) {
  path_seg path[GOLPO_QJS_MAX_VALUE_DEPTH + 2];
  ser s;
  memset(&s, 0, sizeof s);
  s.sb = sb;
  s.ctx = sb->ctx;
  s.path = path;
  s.limit = limit;
  while (argc > 0 && JS_IsUndefined(argv[argc - 1])) argc--;
  int st;
  if (argc > GOLPO_QJS_MAX_ARGS) {
    st = ser_reject(&s, GOLPO_QJS_REASON_TOO_MANY_ITEMS, GOLPO_QJS_DETAIL_NONE,
                    "more than 64 arguments");
  } else {
    st = ser_put(&s, "[", 1);
    for (int i = 0; st == ST_OK && i < argc; i++) {
      if (i > 0) st = ser_put(&s, ",", 1);
      if (st != ST_OK) break;
      path[0].kind = SEG_INDEX;
      path[0].index = (uint32_t)i;
      s.path_len = 1;
      st = ser_value(&s, JS_IsUndefined(argv[i]) ? JS_NULL : argv[i]);
      s.path_len = 0;
    }
    if (st == ST_OK) st = ser_put(&s, "]", 1);
  }
  if (sb->fault != GOLPO_QJS_OK) st = ST_FAULT;
  if (st == ST_OK) {
    s.buf[s.len] = '\0';
    *json = s.buf;
    *len = s.len;
    return ST_OK;
  }
  free(s.buf);
  if (st == ST_REJECT) {
    result_reason(out, s.reason, s.detail, s.message, &s.where);
  }
  return st;
}

/* ---- host.PluginError (API version 5) ----------------------------------
 *
 * `host.PluginError(code, message, { reason, retryAfterSeconds })` (with or
 * without `new`) creates an object of a class only this shim can create:
 * its prototype is a frozen `PluginError.prototype` whose prototype is the
 * realm's intrinsic Error.prototype (taken before any plugin code ran), so
 * `instanceof host.PluginError` and `instanceof Error` hold. The fields are
 * copied, at construction, into a record kept as the object's opaque data;
 * the object shows them as non-writable, non-configurable own properties
 * and is frozen. The host reads only the record (finish_thrown,
 * thrown_details): replacing Error, Error.prototype, Object.prototype or
 * Symbol.hasInstance, or defining accessors, cannot change what the host
 * sees, and an object that merely looks like a PluginError (a plain object,
 * an Error with a `code`, Object.create(PluginError.prototype), a Proxy
 * around a real one) has no record and is not one.
 *
 * Arguments: `code` must be a string; `message` a string or undefined;
 * `options` undefined, null or an object whose OWN DATA properties
 * `reason` (a string) and `retryAfterSeconds` (a number) are read
 * (accessors are ignored and never called; a proxy is refused). Anything
 * else throws a TypeError. Validating the code and bounding the fields is
 * the host's job (it normalises what it reads), so an unknown code is
 * accepted here and reported by the host as `plugin-fault`.
 *
 * Rejections of host calls (golpo_qjs_host_settle with ok 0, and the
 * shim's own refusals) are PluginError instances too, marked as created by
 * the host, so plugin code can test `e.code` and rethrow them unchanged. */

static void plugin_error_finalizer(JSRuntime *rt, JSValueConst val) {
  JSClassID cid = 0;
  plugin_error_rec *rec = JS_GetAnyOpaque(val, &cid);
  if (rec == NULL) return;
  JS_FreeValueRT(rt, rec->code);
  JS_FreeValueRT(rt, rec->message);
  JS_FreeValueRT(rt, rec->reason);
  JS_FreeValueRT(rt, rec->stack);
  JS_FreeValueRT(rt, rec->prep_provider);
  JS_FreeValueRT(rt, rec->prep_stage);
  js_free_rt(rt, rec);
}

static const JSClassDef plugin_error_class = {
    .class_name = "PluginError",
    .finalizer = plugin_error_finalizer,
};

/* Defines a read-only, non-enumerable own property (consumes `v`). */
static int define_fixed(JSContext *ctx, JSValueConst obj, const char *name,
                        JSValue v) {
  return JS_DefinePropertyValueStr(ctx, obj, name, v, 0);
}

/* The `preparing` option of a plugin-made PluginError (host API 1.2). */
typedef struct prep_opts {
  bool present;
  JSValue provider; /* a string or JS_UNDEFINED; owned */
  JSValue stage;    /* a string or JS_UNDEFINED; owned */
  bool has_progress;
  double progress;
} prep_opts;

/* `v` (borrowed) when it is a string of at most `cap` UTF-8 bytes, as a new
 * reference; JS_UNDEFINED otherwise. */
static JSValue capped_string(JSContext *ctx, JSValueConst v, size_t cap) {
  if (!JS_IsString(v)) return JS_UNDEFINED;
  size_t len = 0;
  const char *c = JS_ToCStringLen(ctx, &len, v);
  if (c == NULL) {
    clear_exception(ctx);
    return JS_UNDEFINED;
  }
  JS_FreeCString(ctx, c);
  return len > cap ? JS_UNDEFINED : JS_DupValue(ctx, v);
}

/* Reads `options.preparing` into `out` (zeroed by the caller). Only own DATA
 * properties of a non-proxy plain object are read, so no plugin code runs;
 * a member of the wrong type, a string that is too long and a progress that
 * is not finite are left out, and a `preparing` that is not an object is
 * ignored: the detail is advisory, so nothing here throws (design D15). */
static void read_preparing(JSContext *ctx, JSValueConst options,
                           prep_opts *out) {
  out->provider = JS_UNDEFINED;
  out->stage = JS_UNDEFINED;
  JSValue p = JS_UNDEFINED;
  if (own_data(ctx, options, "preparing", &p) != 1) return;
  if (!JS_IsObject(p) || JS_IsProxy(p) || JS_IsFunction(ctx, p)) {
    JS_FreeValue(ctx, p);
    return;
  }
  out->present = true;
  JSValue v = JS_UNDEFINED;
  if (own_data(ctx, p, "provider", &v) == 1) {
    out->provider = capped_string(ctx, v, PREPARING_PROVIDER_CAP);
    JS_FreeValue(ctx, v);
  }
  v = JS_UNDEFINED;
  if (own_data(ctx, p, "stage", &v) == 1) {
    out->stage = capped_string(ctx, v, THROWN_FIELD_CAP);
    JS_FreeValue(ctx, v);
  }
  v = JS_UNDEFINED;
  if (own_data(ctx, p, "progress", &v) == 1) {
    double d = 0;
    if (JS_IsNumber(v) && JS_ToFloat64(ctx, &d, v) == 0 && isfinite(d)) {
      out->has_progress = true;
      out->progress = d;
    }
    JS_FreeValue(ctx, v);
  }
  JS_FreeValue(ctx, p);
}

static void prep_free(JSContext *ctx, prep_opts *prep) {
  if (prep == NULL) return;
  JS_FreeValue(ctx, prep->provider);
  JS_FreeValue(ctx, prep->stage);
  prep->provider = JS_UNDEFINED;
  prep->stage = JS_UNDEFINED;
}

/* Creates a PluginError. `code`, `message` and `reason` are strings or
 * JS_UNDEFINED and are consumed; so are the values of `prep` (NULL for a
 * host-made error). Returns the new object or JS_EXCEPTION. */
static JSValue plugin_error_new(golpo_qjs_sandbox *sb, JSValue code,
                                JSValue message, JSValue reason,
                                bool has_retry, double retry, bool from_host,
                                prep_opts *prep) {
  JSContext *ctx = sb->ctx;
  JSValue stack = JS_UNDEFINED;
  /* The stack of an engine Error made here: the plugin's call site. The
   * intrinsic getter returns the engine's own text and runs no JS. */
  JSValue probe = JS_NewError(ctx);
  if (!JS_IsException(probe)) {
    stack = JS_Call(ctx, sb->stack_getter, probe, 0, NULL);
    if (JS_IsException(stack)) clear_exception(ctx);
    if (!JS_IsString(stack)) {
      JS_FreeValue(ctx, stack);
      stack = JS_UNDEFINED;
    }
    JS_FreeValue(ctx, probe);
  } else {
    clear_exception(ctx);
  }
  if (JS_IsUndefined(message)) message = JS_NewString(ctx, "");
  JSValue obj = JS_UNDEFINED;
  plugin_error_rec *rec = NULL;
  if (sb->fault != GOLPO_QJS_OK || JS_IsException(message)) goto fail;
  rec = js_mallocz(ctx, sizeof(*rec));
  if (rec == NULL) goto fail;
  obj = JS_NewObjectClass(ctx, sb->class_plugin_error);
  if (JS_IsException(obj)) {
    obj = JS_UNDEFINED;
    goto fail;
  }
  if (define_fixed(ctx, obj, "message", JS_DupValue(ctx, message)) < 0 ||
      (JS_IsString(code) &&
       define_fixed(ctx, obj, "code", JS_DupValue(ctx, code)) < 0) ||
      (JS_IsString(reason) &&
       define_fixed(ctx, obj, "reason", JS_DupValue(ctx, reason)) < 0) ||
      (has_retry && define_fixed(ctx, obj, "retryAfterSeconds",
                                 JS_NewFloat64(ctx, retry)) < 0) ||
      (JS_IsString(stack) &&
       define_fixed(ctx, obj, "stack", JS_DupValue(ctx, stack)) < 0)) {
    goto fail;
  }
  rec->code = code;
  rec->message = message;
  rec->reason = reason;
  rec->stack = stack;
  rec->has_retry = has_retry;
  rec->retry = retry;
  rec->from_host = from_host;
  rec->prep_provider = JS_UNDEFINED;
  rec->prep_stage = JS_UNDEFINED;
  if (prep != NULL && prep->present) {
    rec->has_prep = true;
    rec->prep_provider = prep->provider;
    rec->prep_stage = prep->stage;
    rec->has_prep_progress = prep->has_progress;
    rec->prep_progress = prep->progress;
    prep->provider = JS_UNDEFINED;
    prep->stage = JS_UNDEFINED;
  }
  JS_SetOpaque(obj, rec);
  if (JS_FreezeObject(ctx, obj) != 1) {
    JS_FreeValue(ctx, obj); /* the finalizer frees the record */
    if (!JS_HasException(ctx)) JS_ThrowInternalError(ctx, "out of memory");
    return JS_EXCEPTION;
  }
  return obj;

fail:
  if (rec != NULL) js_free(ctx, rec);
  JS_FreeValue(ctx, obj);
  JS_FreeValue(ctx, code);
  JS_FreeValue(ctx, message);
  JS_FreeValue(ctx, reason);
  JS_FreeValue(ctx, stack);
  prep_free(ctx, prep);
  if (!JS_HasException(ctx)) JS_ThrowInternalError(ctx, "out of memory");
  return JS_EXCEPTION;
}

static JSValue host_fault(JSContext *ctx);

/* The `host.PluginError` function (called with or without `new`; a
 * subclass's new.target is ignored: instances always have the intrinsic
 * PluginError.prototype). */
static JSValue plugin_error_body(golpo_qjs_sandbox *sb, JSContext *ctx,
                                 JSValueConst new_target, int argc,
                                 JSValueConst *argv, int magic) {
  (void)new_target;
  (void)magic;
  if (sb->class_plugin_error == 0) {
    return JS_ThrowTypeError(ctx, "PluginError unavailable");
  }
  JSValueConst code = argc > 0 ? argv[0] : JS_UNDEFINED;
  JSValueConst message = argc > 1 ? argv[1] : JS_UNDEFINED;
  JSValueConst options = argc > 2 ? argv[2] : JS_UNDEFINED;
  if (!JS_IsString(code)) {
    return JS_ThrowTypeError(ctx, "PluginError: code must be a string");
  }
  if (!JS_IsString(message) && !JS_IsUndefined(message)) {
    return JS_ThrowTypeError(ctx, "PluginError: message must be a string");
  }
  JSValue reason = JS_UNDEFINED;
  bool has_retry = false;
  double retry = 0;
  prep_opts prep;
  memset(&prep, 0, sizeof prep);
  prep.provider = JS_UNDEFINED;
  prep.stage = JS_UNDEFINED;
  if (!JS_IsUndefined(options) && !JS_IsNull(options)) {
    if (!JS_IsObject(options) || JS_IsProxy(options) ||
        JS_IsFunction(ctx, options)) {
      return JS_ThrowTypeError(ctx, "PluginError: options must be an object");
    }
    JSValue v = JS_UNDEFINED;
    if (own_data(ctx, options, "reason", &v) == 1) {
      if (JS_IsString(v)) {
        reason = v;
      } else {
        bool undef = JS_IsUndefined(v);
        JS_FreeValue(ctx, v);
        if (!undef) {
          return JS_ThrowTypeError(ctx,
                                   "PluginError: reason must be a string");
        }
      }
    }
    v = JS_UNDEFINED;
    if (own_data(ctx, options, "retryAfterSeconds", &v) == 1) {
      bool number = JS_IsNumber(v);
      bool undef = JS_IsUndefined(v);
      if (number) has_retry = JS_ToFloat64(ctx, &retry, v) == 0;
      JS_FreeValue(ctx, v);
      if (!number && !undef) {
        JS_FreeValue(ctx, reason);
        return JS_ThrowTypeError(
            ctx, "PluginError: retryAfterSeconds must be a number");
      }
    }
    read_preparing(ctx, options, &prep);
    if (sb->fault != GOLPO_QJS_OK) {
      JS_FreeValue(ctx, reason);
      prep_free(ctx, &prep);
      return host_fault(ctx);
    }
  }
  return plugin_error_new(sb, JS_DupValue(ctx, code),
                          JS_DupValue(ctx, message), reason, has_retry, retry,
                          false, &prep);
}

/* A host-created PluginError with code "plugin-fault", `reason` and
 * `message`. */
static JSValue host_refusal_error(golpo_qjs_sandbox *sb, const char *reason,
                                  const char *message) {
  JSContext *ctx = sb->ctx;
  JSValue code = JS_NewString(ctx, "plugin-fault");
  JSValue r = JS_NewString(ctx, reason);
  JSValue m = JS_NewString(ctx, message);
  if (JS_IsException(code) || JS_IsException(r) || JS_IsException(m)) {
    JS_FreeValue(ctx, code);
    JS_FreeValue(ctx, r);
    JS_FreeValue(ctx, m);
    return JS_EXCEPTION;
  }
  return plugin_error_new(sb, code, m, r, false, 0, true, NULL);
}

/* A promise rejected with a host-created PluginError (code "plugin-fault",
 * `reason`, `message`). Used for refusals the shim decides itself, before
 * anything reaches the host. */
static JSValue host_refusal(golpo_qjs_sandbox *sb, const char *reason,
                            const char *message) {
  JSContext *ctx = sb->ctx;
  JSValue err = host_refusal_error(sb, reason, message);
  if (JS_IsException(err)) return err;
  JSValue funcs[2];
  JSValue promise = JS_NewPromiseCapability(ctx, funcs);
  if (JS_IsException(promise)) {
    JS_FreeValue(ctx, err);
    return promise;
  }
  JSValue r = JS_Call(ctx, funcs[1], JS_UNDEFINED, 1, (JSValueConst *)&err);
  JS_FreeValue(ctx, err);
  JS_FreeValue(ctx, funcs[0]);
  JS_FreeValue(ctx, funcs[1]);
  if (JS_IsException(r)) {
    JS_FreeValue(ctx, promise);
    return r;
  }
  JS_FreeValue(ctx, r);
  return promise;
}

static bool reason_is_limit(int32_t reason) {
  return reason == GOLPO_QJS_REASON_TOO_DEEP ||
         reason == GOLPO_QJS_REASON_TOO_MANY_ITEMS ||
         reason == GOLPO_QJS_REASON_TOO_LARGE;
}

/* A fault noticed inside a member function: the fault is sticky, so the
 * engine stops at its next interrupt poll whatever this throws. */
static JSValue host_fault(JSContext *ctx) {
  /* The same uncatchable error the interpreter raises when it is
   * interrupted: no catch or finally block of the plugin runs. */
  JS_ThrowInternalError(ctx, "interrupted");
  JSValue exc = JS_GetException(ctx);
  JS_SetUncatchableError(ctx, exc);
  return JS_Throw(ctx, exc);
}

static JSValue host_async(golpo_qjs_sandbox *sb, int32_t member, int argc,
                          JSValueConst *argv) {
  JSContext *ctx = sb->ctx;
  if (sb->host_async >= GOLPO_QJS_MAX_HOST_PENDING ||
      sb->host_len >= HOST_ENTRY_CAP) {
    return host_refusal(sb, "host-call-limit",
                        "too many host calls are in flight");
  }
  char *json = NULL;
  size_t len = 0;
  golpo_qjs_result refusal;
  result_init(&refusal);
  int st = args_to_json(sb, argc, argv, GOLPO_QJS_MAX_VALUE_BYTES, &json, &len,
                        &refusal);
  if (st == ST_FAULT) {
    golpo_qjs_result_free(&refusal);
    return host_fault(ctx);
  }
  if (st == ST_REJECT) {
    char message[GOLPO_QJS_MAX_PATH_BYTES + 256];
    snprintf(message, sizeof message, "host call arguments refused: %s at %s",
             refusal.error_message ? refusal.error_message : "",
             refusal.error_path ? refusal.error_path : "$");
    const char *reason =
        reason_is_limit(refusal.reason) ? "output-limit" : "invalid-output";
    golpo_qjs_result_free(&refusal);
    return host_refusal(sb, reason, message);
  }
  golpo_qjs_result_free(&refusal);
  if (st != ST_OK) return JS_ThrowInternalError(ctx, "out of host memory");
  if (len > GOLPO_QJS_MAX_HOST_QUEUED_BYTES - sb->host_bytes) {
    free(json);
    return host_refusal(sb, "host-call-limit",
                        "too much host call data is waiting");
  }
  JSValue funcs[2];
  JSValue promise = JS_NewPromiseCapability(ctx, funcs);
  if (JS_IsException(promise)) {
    free(json);
    return promise;
  }
  if (!host_push(sb, member, false, 0, json, len, funcs[0], funcs[1])) {
    free(json);
    JS_FreeValue(ctx, funcs[0]);
    JS_FreeValue(ctx, funcs[1]);
    JS_FreeValue(ctx, promise);
    return host_refusal(sb, "host-call-limit",
                        "too many host calls are in flight");
  }
  return promise;
}

static JSValue host_notify(golpo_qjs_sandbox *sb, int32_t member, int argc,
                           JSValueConst *argv) {
  JSContext *ctx = sb->ctx;
  if (sb->host_notify >= GOLPO_QJS_MAX_NOTIFY_QUEUED ||
      sb->host_len >= HOST_ENTRY_CAP) {
    if (sb->host_dropped < UINT32_MAX) sb->host_dropped++;
    return JS_UNDEFINED;
  }
  int32_t flags = 0;
  /* The message: a string is cut to GOLPO_QJS_NOTIFY_TEXT_BYTES (converting
   * a string primitive runs no JS); any other value is kept as is. */
  JSValue text;
  JSValueConst first = argc > 0 ? argv[0] : JS_UNDEFINED;
  if (JS_IsString(first)) {
    size_t l = 0;
    const char *c = JS_ToCStringLen(ctx, &l, first);
    if (c == NULL) {
      if (sb->fault != GOLPO_QJS_OK) return host_fault(ctx);
      clear_exception(ctx);
      text = JS_NewString(ctx, "");
    } else {
      size_t n = utf8_cut(c, l, GOLPO_QJS_NOTIFY_TEXT_BYTES);
      if (n < l) flags |= GOLPO_QJS_HOST_FLAG_TRUNCATED;
      text = JS_NewStringLen(ctx, c, n);
      JS_FreeCString(ctx, c);
    }
    if (JS_IsException(text)) {
      if (sb->fault != GOLPO_QJS_OK) return host_fault(ctx);
      clear_exception(ctx);
      text = JS_NULL;
    }
  } else {
    text = JS_DupValue(ctx, first);
  }
  JSValueConst attempt[2] = {text, argc > 1 ? argv[1] : JS_UNDEFINED};
  int n = JS_IsUndefined(attempt[1]) ? 1 : 2;
  char *json = NULL;
  size_t len = 0;
  int st = ST_REJECT;
  /* 1: message and fields; 2: the message alone; 3: no arguments at all
   * (the host shows a placeholder). */
  for (int round = 0; round < 3 && st == ST_REJECT; round++) {
    golpo_qjs_result refusal;
    result_init(&refusal);
    if (round == 1) {
      if (n == 2) flags |= GOLPO_QJS_HOST_FLAG_FIELDS_DROPPED;
      n = 1;
    } else if (round == 2) {
      flags |= GOLPO_QJS_HOST_FLAG_REFUSED;
      n = 0;
    }
    st = args_to_json(sb, n, attempt, GOLPO_QJS_MAX_NOTIFY_BYTES, &json, &len,
                      &refusal);
    golpo_qjs_result_free(&refusal);
  }
  JS_FreeValue(ctx, text);
  if (st == ST_FAULT) return host_fault(ctx);
  bool kept = st == ST_OK &&
              len <= GOLPO_QJS_MAX_HOST_QUEUED_BYTES - sb->host_bytes &&
              host_push(sb, member, true, flags, json, len, JS_UNDEFINED,
                        JS_UNDEFINED);
  if (!kept) {
    if (st == ST_OK) free(json);
    if (sb->host_dropped < UINT32_MAX) sb->host_dropped++;
  }
  return JS_UNDEFINED;
}

static JSValue host_member_body(golpo_qjs_sandbox *sb, JSContext *ctx,
                                JSValueConst this_val, int argc,
                                JSValueConst *argv, int magic) {
  (void)this_val;
  if (magic < 0 || magic >= sb->member_count ||
      sb->members[magic].kind == GOLPO_QJS_HOST_VALUE) {
    return JS_ThrowTypeError(ctx, "host member unavailable");
  }
  return sb->members[magic].kind == GOLPO_QJS_HOST_NOTIFY
             ? host_notify(sb, magic, argc, argv)
             : host_async(sb, magic, argc, argv);
}

/* THE ENTRY GUARD. Every native function a plugin can call (the host
 * members and the PluginError constructor) is registered through one of the
 * two thin wrappers below, and both go through here, so the CPU budget and
 * the cancel flag are checked on entry to and on exit from each of them: a
 * loop of heavy native calls cannot run past either, because the interpreter
 * only polls them every few thousand instructions, and instructions are not
 * a measure of the time one native call takes. A function added later is
 * guarded by passing its body to this function: golpo_qjs.c holds no other
 * JS_NewCFunction* call (test/native/native_entry_guard_test.dart checks
 * that). The fault is the sticky one the interpreter raises, thrown as the
 * same uncatchable error, so plugin code cannot catch it and go on. The
 * work of one call is bounded by its input: the serializer refuses by
 * length before it converts and by the 2 MiB / 16 KiB / 5000-item / depth
 * limits while it walks. */
typedef JSValue (*native_body)(golpo_qjs_sandbox *sb, JSContext *ctx,
                               JSValueConst this_val, int argc,
                               JSValueConst *argv, int magic);

static JSValue guarded_native(JSContext *ctx, JSValueConst this_val, int argc,
                              JSValueConst *argv, int magic,
                              native_body body) {
  golpo_qjs_sandbox *sb = JS_GetContextOpaque(ctx);
  if (!sandbox_valid(sb)) {
    return JS_ThrowTypeError(ctx, "host function unavailable");
  }
  if (limits_tripped(sb)) return host_fault(ctx);
  JSValue r = body(sb, ctx, this_val, argc, argv, magic);
  if (limits_tripped(sb)) {
    JS_FreeValue(ctx, r);
    return host_fault(ctx);
  }
  return r;
}

static JSValue plugin_error_ctor(JSContext *ctx, JSValueConst new_target,
                                 int argc, JSValueConst *argv) {
  return guarded_native(ctx, new_target, argc, argv, 0, plugin_error_body);
}

static JSValue host_member_fn(JSContext *ctx, JSValueConst this_val, int argc,
                              JSValueConst *argv, int magic,
                              JSValueConst *func_data) {
  (void)func_data;
  return guarded_native(ctx, this_val, argc, argv, magic, host_member_body);
}

/* Validates a member name: one or two segments joined by '.', each an
 * ASCII letter followed by letters or digits. Returns the length of the
 * first segment, or 0 when invalid. */
static size_t member_name_ok(const char *name, size_t len) {
  if (name == NULL || len == 0 || len > GOLPO_QJS_MAX_HOST_NAME_BYTES) return 0;
  size_t dot = 0;
  bool start = true;
  for (size_t i = 0; i < len; i++) {
    char c = name[i];
    bool alpha = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z');
    bool digit = c >= '0' && c <= '9';
    if (c == '.') {
      if (start || dot != 0) return 0;
      dot = i;
      start = true;
    } else if (start ? alpha : (alpha || digit)) {
      start = false;
    } else {
      return 0;
    }
  }
  if (start) return 0;
  return dot != 0 ? dot : len;
}

/* Claims the sandbox for a call that runs no JS. */
static int32_t touch(golpo_qjs_sandbox *sb) {
  if (!sandbox_valid(sb)) return GOLPO_QJS_E_INVALID_HANDLE;
  if (__atomic_exchange_n(&sb->busy, 1, __ATOMIC_SEQ_CST) != 0) {
    return GOLPO_QJS_E_STATE;
  }
  return GOLPO_QJS_OK;
}

static int32_t untouch(golpo_qjs_sandbox *sb, int32_t code) {
  __atomic_store_n(&sb->busy, 0, __ATOMIC_SEQ_CST);
  return code;
}

/* Defines a member of `kind`; `value` (`value_len` bytes) only for
 * GOLPO_QJS_HOST_VALUE. */
static int32_t define_member(golpo_qjs_sandbox *sb, const char *name,
                             size_t name_len, int32_t kind, const char *value,
                             size_t value_len) {
  int32_t code = touch(sb);
  if (code != GOLPO_QJS_OK) return code;
  if (sb->host_installed || sb->ran_code) return untouch(sb, GOLPO_QJS_E_STATE);
  size_t head = member_name_ok(name, name_len);
  if (head == 0 || sb->member_count >= GOLPO_QJS_MAX_HOST_MEMBERS ||
      (kind != GOLPO_QJS_HOST_ASYNC && kind != GOLPO_QJS_HOST_NOTIFY &&
       kind != GOLPO_QJS_HOST_VALUE)) {
    return untouch(sb, GOLPO_QJS_E_INVALID_ARGUMENT);
  }
  if (kind == GOLPO_QJS_HOST_VALUE) {
    /* Printable ASCII only: never markup-free text the host did not mean. */
    if (value == NULL || value_len > GOLPO_QJS_MAX_HOST_VALUE_BYTES) {
      return untouch(sb, GOLPO_QJS_E_INVALID_ARGUMENT);
    }
    for (size_t i = 0; i < value_len; i++) {
      if (value[i] < 0x20 || value[i] > 0x7E) {
        return untouch(sb, GOLPO_QJS_E_INVALID_ARGUMENT);
      }
    }
  }
  bool spaced = head != name_len;
  /* Installed by golpo_qjs_host_install itself (API version 5). */
  if ((head == 10 && memcmp(name, "apiVersion", 10) == 0) ||
      (head == 11 && memcmp(name, "PluginError", 11) == 0)) {
    return untouch(sb, GOLPO_QJS_E_INVALID_ARGUMENT);
  }
  for (int i = 0; i < sb->member_count; i++) {
    const char *other = sb->members[i].name;
    size_t olen = strlen(other);
    const char *odot = memchr(other, '.', olen);
    size_t ohead = odot != NULL ? (size_t)(odot - other) : olen;
    /* The same name, or a function and a namespace of the same name. */
    bool same = olen == name_len && memcmp(other, name, name_len) == 0;
    bool clash = ohead == head && memcmp(other, name, head) == 0 &&
                 (odot != NULL) != spaced;
    if (same || clash) return untouch(sb, GOLPO_QJS_E_INVALID_ARGUMENT);
  }
  host_member *m = &sb->members[sb->member_count++];
  memcpy(m->name, name, name_len);
  m->name[name_len] = '\0';
  m->kind = kind;
  m->value_len = 0;
  m->value[0] = '\0';
  if (kind == GOLPO_QJS_HOST_VALUE) {
    memcpy(m->value, value, value_len);
    m->value[value_len] = '\0';
    m->value_len = value_len;
  }
  return untouch(sb, GOLPO_QJS_OK);
}

GOLPO_QJS_EXPORT int32_t golpo_qjs_host_define(golpo_qjs_sandbox *sb,
                                               const char *name,
                                               size_t name_len, int32_t kind) {
  if (kind == GOLPO_QJS_HOST_VALUE) {
    if (!sandbox_valid(sb)) return GOLPO_QJS_E_INVALID_HANDLE;
    return GOLPO_QJS_E_INVALID_ARGUMENT;
  }
  return define_member(sb, name, name_len, kind, NULL, 0);
}

GOLPO_QJS_EXPORT int32_t golpo_qjs_host_define_value(golpo_qjs_sandbox *sb,
                                                     const char *name,
                                                     size_t name_len,
                                                     const char *value,
                                                     size_t value_len) {
  return define_member(sb, name, name_len, GOLPO_QJS_HOST_VALUE, value,
                       value_len);
}

/* Freezes `obj` (ours: no proxy, no plugin code runs). */
static bool freeze(JSContext *ctx, JSValueConst obj) {
  return JS_FreezeObject(ctx, obj) == 1;
}

/* Registers the PluginError class and defines the frozen `PluginError`
 * function on `host` (API version 5). No plugin code has run, so the
 * global `Error` is still the intrinsic one. */
static bool install_plugin_error(golpo_qjs_sandbox *sb, JSValueConst host) {
  JSContext *ctx = sb->ctx;
  JSClassID id = 0;
  JS_NewClassID(sb->rt, &id);
  if (id == 0 || JS_NewClass(sb->rt, id, &plugin_error_class) != 0) {
    return false;
  }
  JSValue global = JS_GetGlobalObject(ctx);
  JSValue error = JS_GetPropertyStr(ctx, global, "Error");
  JSValue error_proto = JS_IsObject(error)
                            ? JS_GetPropertyStr(ctx, error, "prototype")
                            : JS_UNDEFINED;
  JS_FreeValue(ctx, error);
  JS_FreeValue(ctx, global);
  if (!JS_IsObject(error_proto)) {
    JS_FreeValue(ctx, error_proto);
    return false;
  }
  JSValue proto = JS_NewObjectProto(ctx, error_proto);
  JS_FreeValue(ctx, error_proto);
  if (JS_IsException(proto)) return false;
  JSValue ctor = JS_NewCFunction2(ctx, plugin_error_ctor, "PluginError", 3,
                                  JS_CFUNC_constructor_or_func, 0);
  bool ok = !JS_IsException(ctor) &&
            define_fixed(ctx, proto, "name",
                         JS_NewString(ctx, "PluginError")) >= 0 &&
            JS_SetConstructor(ctx, ctor, proto) >= 0;
  if (ok) {
    /* Instances get this prototype (JS_NewObjectClass). */
    JS_SetClassProto(ctx, id, JS_DupValue(ctx, proto));
    ok = freeze(ctx, proto) && freeze(ctx, ctor) &&
         JS_DefinePropertyValueStr(ctx, host, "PluginError",
                                   JS_DupValue(ctx, ctor),
                                   JS_PROP_ENUMERABLE) >= 0;
  }
  JS_FreeValue(ctx, ctor);
  JS_FreeValue(ctx, proto);
  if (ok) sb->class_plugin_error = id;
  return ok;
}

/* Whether `v` (`len` bytes) is an API version: digits '.' digits, each part
 * 1 to 5 digits. */
static bool api_version_ok(const char *v, size_t len) {
  if (v == NULL || len < 3 || len > 11) return false;
  size_t digits = 0;
  int dots = 0;
  for (size_t i = 0; i < len; i++) {
    if (v[i] >= '0' && v[i] <= '9') {
      if (++digits > 5) return false;
    } else if (v[i] == '.' && digits > 0 && dots == 0) {
      dots = 1;
      digits = 0;
    } else {
      return false;
    }
  }
  return dots == 1 && digits > 0;
}

GOLPO_QJS_EXPORT int32_t golpo_qjs_host_install(golpo_qjs_sandbox *sb,
                                                const char *api_version,
                                                size_t api_version_len,
                                                golpo_qjs_result *out) {
  int32_t code = enter(sb, out);
  if (code != GOLPO_QJS_OK) return code;
  if (!api_version_ok(api_version, api_version_len)) {
    return leave(sb, result_code(out, GOLPO_QJS_E_INVALID_ARGUMENT,
                                 "invalid API version"));
  }
  if (sb->host_installed || sb->ran_code) {
    return leave(sb, result_code(out, GOLPO_QJS_E_STATE,
                                 "host is installed once, before any code"));
  }
  JSContext *ctx = sb->ctx;
  JSValue host = JS_NewObjectProto(ctx, JS_NULL);
  JSValue spaces[GOLPO_QJS_MAX_HOST_MEMBERS];
  char space_names[GOLPO_QJS_MAX_HOST_MEMBERS][GOLPO_QJS_MAX_HOST_NAME_BYTES + 1];
  int nspaces = 0;
  bool ok = !JS_IsException(host);
  for (int i = 0; ok && i < sb->member_count; i++) {
    char name[GOLPO_QJS_MAX_HOST_NAME_BYTES + 1];
    memcpy(name, sb->members[i].name, sizeof name);
    char *dot = strchr(name, '.');
    const char *leaf = name;
    JSValueConst target = host;
    if (dot != NULL) {
      *dot = '\0';
      leaf = dot + 1;
      int k = 0;
      while (k < nspaces && strcmp(space_names[k], name) != 0) k++;
      if (k == nspaces) {
        JSValue space = JS_NewObjectProto(ctx, JS_NULL);
        if (JS_IsException(space)) {
          ok = false;
          break;
        }
        spaces[k] = space;
        snprintf(space_names[k], sizeof space_names[k], "%s", name);
        nspaces++;
        ok = JS_DefinePropertyValueStr(ctx, host, name, JS_DupValue(ctx, space),
                                       JS_PROP_ENUMERABLE) >= 0;
        if (!ok) break;
      }
      target = spaces[k];
    }
    if (sb->members[i].kind == GOLPO_QJS_HOST_VALUE) {
      /* API version 7: a read-only string (a primitive: nothing to freeze). */
      JSValue text = JS_NewStringLen(ctx, sb->members[i].value,
                                     sb->members[i].value_len);
      if (JS_IsException(text)) {
        ok = false;
        break;
      }
      ok = JS_DefinePropertyValueStr(ctx, target, leaf, text,
                                     JS_PROP_ENUMERABLE) >= 0;
      continue;
    }
    JSValue fn = JS_NewCFunctionData2(ctx, host_member_fn, leaf, 0, i, 0, NULL);
    if (JS_IsException(fn) || !freeze(ctx, fn)) {
      JS_FreeValue(ctx, fn);
      ok = false;
      break;
    }
    ok = JS_DefinePropertyValueStr(ctx, target, leaf, fn, JS_PROP_ENUMERABLE) >=
         0;
  }
  for (int k = 0; k < nspaces; k++) {
    ok = ok && freeze(ctx, spaces[k]);
    JS_FreeValue(ctx, spaces[k]);
  }
  /* API version 5: the negotiated version and the error constructor. */
  if (ok) {
    JSValue version = JS_NewStringLen(ctx, api_version, api_version_len);
    ok = !JS_IsException(version) &&
         JS_DefinePropertyValueStr(ctx, host, "apiVersion", version,
                                   JS_PROP_ENUMERABLE) >= 0;
  }
  ok = ok && install_plugin_error(sb, host);
  ok = ok && freeze(ctx, host);
  if (ok) {
    JSValue global = JS_GetGlobalObject(ctx);
    /* Non-writable, non-configurable: `host = x`, `delete host` and a
     * redefinition all fail, and a global lexical `host` is a SyntaxError. */
    ok = JS_DefinePropertyValueStr(ctx, global, "host", JS_DupValue(ctx, host),
                                   0) == 1;
    JS_FreeValue(ctx, global);
  }
  JS_FreeValue(ctx, host);
  if (!ok) {
    if (JS_HasException(ctx)) clear_exception(ctx);
    if (sb->fault == GOLPO_QJS_OK) set_fault(sb, GOLPO_QJS_E_INTERNAL);
    return leave(sb, result_code(out, sb->fault, fault_message(sb->fault)));
  }
  sb->host_installed = true;
  return leave(sb, result_code(out, GOLPO_QJS_OK, NULL));
}

GOLPO_QJS_EXPORT int32_t golpo_qjs_host_next(golpo_qjs_sandbox *sb,
                                             golpo_qjs_host_request *out) {
  if (out != NULL) memset(out, 0, sizeof(*out));
  int32_t code = touch(sb);
  if (code != GOLPO_QJS_OK) return code;
  if (out == NULL) return untouch(sb, GOLPO_QJS_E_INVALID_ARGUMENT);
  for (int i = 0; i < sb->host_len; i++) {
    host_entry *e = &sb->host[i];
    if (e->posted) continue;
    out->id = e->id;
    out->member = e->member;
    out->kind = e->notify ? GOLPO_QJS_HOST_NOTIFY : GOLPO_QJS_HOST_ASYNC;
    out->flags = e->flags;
    out->args_json = e->json;
    out->args_len = e->len;
    sb->host_bytes -= e->len;
    e->json = NULL;
    e->len = 0;
    e->posted = true;
    if (e->notify) host_remove(sb, i);
    return untouch(sb, GOLPO_QJS_OK);
  }
  return untouch(sb, GOLPO_QJS_E_NOT_FOUND);
}

GOLPO_QJS_EXPORT void golpo_qjs_host_request_free(
    golpo_qjs_host_request *request) {
  if (request == NULL) return;
  free(request->args_json);
  memset(request, 0, sizeof(*request));
}

GOLPO_QJS_EXPORT int32_t golpo_qjs_host_outstanding(golpo_qjs_sandbox *sb) {
  if (!sandbox_valid(sb)) return -1;
  return sb->host_async;
}

GOLPO_QJS_EXPORT int64_t golpo_qjs_host_take_dropped(golpo_qjs_sandbox *sb) {
  if (touch(sb) != GOLPO_QJS_OK) return -1;
  int64_t n = sb->host_dropped;
  sb->host_dropped = 0;
  untouch(sb, GOLPO_QJS_OK);
  return n;
}

/* Builds the rejection value of a host error from the parsed object `info`
 * (consumed, built by the strict reader: data properties only): a
 * PluginError created by the host, from `info`'s `code` (a string, else
 * "plugin-fault"), `message` (a string, else ""), `reason` (a string) and
 * `retryAfterSeconds` (a number). Other properties are ignored. */
static JSValue host_error_value(golpo_qjs_sandbox *sb, JSValue info) {
  JSContext *ctx = sb->ctx;
  JSValue code = JS_UNDEFINED, message = JS_UNDEFINED, reason = JS_UNDEFINED,
          retry_v = JS_UNDEFINED;
  own_data(ctx, info, "code", &code);
  own_data(ctx, info, "message", &message);
  own_data(ctx, info, "reason", &reason);
  own_data(ctx, info, "retryAfterSeconds", &retry_v);
  JS_FreeValue(ctx, info);
  if (!JS_IsString(code)) {
    JS_FreeValue(ctx, code);
    code = JS_NewString(ctx, "plugin-fault");
  }
  if (!JS_IsString(message)) {
    JS_FreeValue(ctx, message);
    message = JS_UNDEFINED;
  }
  if (!JS_IsString(reason)) {
    JS_FreeValue(ctx, reason);
    reason = JS_UNDEFINED;
  }
  double retry = 0;
  bool has_retry = JS_IsNumber(retry_v) &&
                   JS_ToFloat64(ctx, &retry, retry_v) == 0 && isfinite(retry);
  JS_FreeValue(ctx, retry_v);
  if (JS_IsException(code)) {
    JS_FreeValue(ctx, message);
    JS_FreeValue(ctx, reason);
    return JS_EXCEPTION;
  }
  return plugin_error_new(sb, code, message, reason, has_retry, retry, true,
                          NULL);
}

GOLPO_QJS_EXPORT int32_t golpo_qjs_host_settle(golpo_qjs_sandbox *sb,
                                               uint32_t id, int32_t ok,
                                               const char *json, size_t len,
                                               golpo_qjs_result *out) {
  int32_t code = enter(sb, out);
  if (code != GOLPO_QJS_OK) return code;
  if (json == NULL || len == 0 || (ok != 0 && ok != 1)) {
    return leave(sb, result_code(out, GOLPO_QJS_E_INVALID_ARGUMENT,
                                 "invalid settle arguments"));
  }
  int idx = -1;
  for (int i = 0; i < sb->host_len; i++) {
    host_entry *e = &sb->host[i];
    if (e->id == id && !e->notify && e->posted) {
      idx = i;
      break;
    }
  }
  if (idx < 0) {
    return leave(sb, result_code(out, GOLPO_QJS_E_NOT_FOUND,
                                 "no host request with that id is waiting"));
  }
  JSContext *ctx = sb->ctx;
  JSValue argv[GOLPO_QJS_MAX_ARGS];
  int n = 0;
  code = json_to_args(sb, json, len, argv, &n, out);
  if (code != GOLPO_QJS_OK) return leave(sb, code);
  if (n != 1 || (ok == 0 && (!JS_IsObject(argv[0]) || JS_IsArray(argv[0])))) {
    for (int i = 0; i < n; i++) JS_FreeValue(ctx, argv[i]);
    out->reason = GOLPO_QJS_REASON_MALFORMED_JSON;
    return leave(sb, result_code(out, GOLPO_QJS_E_INVALID_ARGUMENT,
                                 ok ? "a result is an array of one value"
                                    : "an error is an array of one object"));
  }
  JSValue value = ok ? argv[0] : host_error_value(sb, argv[0]);
  if (JS_IsException(value)) return leave(sb, finish_exception(sb, out));
  /* Remove the request before any JS runs: whatever resolving does (a
   * plugin `then` getter on Object.prototype runs here, under the limits),
   * this id can never be settled again. host_remove frees the other
   * resolving function. */
  host_entry *e = &sb->host[idx];
  JSValue fn;
  if (ok) {
    fn = e->resolve;
    e->resolve = JS_UNDEFINED;
  } else {
    fn = e->reject;
    e->reject = JS_UNDEFINED;
  }
  host_remove(sb, idx);
  JSValue r = JS_Call(ctx, fn, JS_UNDEFINED, 1, (JSValueConst *)&value);
  JS_FreeValue(ctx, fn);
  JS_FreeValue(ctx, value);
  if (JS_IsException(r)) return leave(sb, finish_exception(sb, out));
  JS_FreeValue(ctx, r);
  if (sb->fault != GOLPO_QJS_OK) {
    return leave(sb, result_code(out, sb->fault, fault_message(sb->fault)));
  }
  return leave(sb, result_code(out, GOLPO_QJS_OK, NULL));
}

GOLPO_QJS_EXPORT int32_t golpo_qjs_abandon(golpo_qjs_sandbox *sb) {
  int32_t code = touch(sb);
  if (code != GOLPO_QJS_OK) return code;
  host_clear(sb);
  if (sb->has_pending) JS_FreeValue(sb->ctx, sb->pending);
  sb->pending = JS_UNDEFINED;
  sb->has_pending = false;
  return untouch(sb, GOLPO_QJS_OK);
}
