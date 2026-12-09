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
#include <pthread.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "quickjs.h"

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

/* ------------------------------------------------------------------------ */
/* Sandbox */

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
};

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

static void *sb_malloc(void *opaque, size_t size) {
  golpo_qjs_sandbox *sb = opaque;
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

/* Describes a thrown value in `out` (code GOLPO_QJS_E_EXCEPTION), or turns
 * it into a fault when it is the engine's stack-overflow or out-of-memory
 * error. Consumes `exc`. */
static int32_t finish_thrown(golpo_qjs_sandbox *sb, JSValue exc,
                             golpo_qjs_result *out) {
  JSContext *ctx = sb->ctx;
  if (sb->fault == GOLPO_QJS_OK && JS_IsError(exc)) {
    /* The engine reports stack overflow as an ordinary RangeError (or a
     * SyntaxError from the regexp parser), and its own memory limit (the
     * second line behind the counting allocator) as an InternalError, which
     * quickjs-ng makes uncatchable like every InternalError. A script can
     * forge these texts, but only to fault itself. Any other uncatchable
     * error (a script can `throw new InternalError()`) is reported as an
     * ordinary exception. */
    if (is_engine_error(ctx, exc, "RangeError",
                        "Maximum call stack size exceeded") ||
        is_engine_error(ctx, exc, "SyntaxError", "stack overflow")) {
      set_fault(sb, GOLPO_QJS_E_STACK);
    } else if (is_engine_error(ctx, exc, "InternalError", "out of memory") ||
               is_engine_error(ctx, exc, "InternalError",
                               "out of memory in regexp execution")) {
      set_fault(sb, GOLPO_QJS_E_MEMORY);
    }
  }
  if (sb->fault != GOLPO_QJS_OK) {
    JS_FreeValue(ctx, exc);
    return result_code(out, sb->fault, fault_message(sb->fault));
  }

  if (JS_IsError(exc)) {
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

/* SEAM (task 2.4): converts a value leaving the sandbox to JSON. This uses
 * the engine's C JSON serializer (JS_JSONStringify, never the plugin's
 * global `JSON`), which still calls getters and toJSON under the limits;
 * task 2.4 replaces it with the structural serializer. Consumes `v`. */
static int32_t value_to_json(golpo_qjs_sandbox *sb, JSValue v,
                             golpo_qjs_result *out) {
  JSContext *ctx = sb->ctx;
  JSValue s = JS_JSONStringify(ctx, v, JS_UNDEFINED, JS_UNDEFINED);
  JS_FreeValue(ctx, v);
  if (JS_IsException(s)) return finish_exception(sb, out);
  if (sb->fault != GOLPO_QJS_OK) {
    JS_FreeValue(ctx, s);
    return result_code(out, sb->fault, fault_message(sb->fault));
  }
  if (JS_IsString(s)) {
    size_t len = 0;
    const char *c = JS_ToCStringLen(ctx, &len, s);
    bool ok = false;
    if (c != NULL) {
      ok = copy_bytes(c, len, SIZE_MAX - 1, &out->json, &out->json_len);
      JS_FreeCString(ctx, c);
    } else {
      clear_exception(ctx);
    }
    JS_FreeValue(ctx, s);
    if (!ok) {
      set_fault(sb, GOLPO_QJS_E_MEMORY);
      return result_code(out, sb->fault, fault_message(sb->fault));
    }
  } else {
    JS_FreeValue(ctx, s); /* undefined: no JSON form */
  }
  return result_code(out, GOLPO_QJS_OK, NULL);
}

/* SEAM (task 2.4): builds the arguments array from host JSON with the
 * engine's C JSON parser (JS_ParseJSON), which defines properties instead of
 * assigning them, so setters planted on Object.prototype never run and a
 * replaced global `JSON` is irrelevant. `buf` is NUL-terminated. */
static JSValue json_to_value(JSContext *ctx, const char *buf, size_t len) {
  return JS_ParseJSON(ctx, buf, len, "<arguments>");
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
  JS_SetInterruptHandler(sb->rt, interrupt_handler, sb);
  /* No JS_SetModuleLoaderFunc: import() rejects, and only scripts are ever
   * evaluated, so static import is a syntax error. */
  if (!anchor_stack(sb)) goto fail;

  sb->ctx = JS_NewContextRaw(sb->rt);
  if (sb->ctx == NULL) goto fail;
  if (!install_intrinsics(sb) || sb->fault != GOLPO_QJS_OK) goto fail;
  if (JS_HasException(sb->ctx)) goto fail;

  sb->magic = SANDBOX_MAGIC;
  return sb;

fail:
  if (sb->ctx != NULL) {
    clear_exception(sb->ctx);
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
  if (sb->has_pending) JS_FreeValue(sb->ctx, sb->pending);
  sb->has_pending = false;
  JS_FreeValue(sb->ctx, sb->stack_getter);
  JS_FreeContext(sb->ctx);
  JS_FreeRuntime(sb->rt);
  memset(sb, 0, sizeof(*sb));
  free(sb);
  return GOLPO_QJS_OK;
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
      args_json == NULL || args_len == 0 ||
      args_len > GOLPO_QJS_MAX_ARGS_BYTES) {
    return leave(sb, result_code(out, GOLPO_QJS_E_INVALID_ARGUMENT,
                                 "invalid call arguments"));
  }
  JSContext *ctx = sb->ctx;

  /* Find the function as an own data property: no getter runs. */
  JSAtom atom = JS_NewAtomLen(ctx, name, name_len);
  if (atom == JS_ATOM_NULL) return leave(sb, finish_exception(sb, out));
  JSValue global = JS_GetGlobalObject(ctx);
  JSPropertyDescriptor d;
  int r = JS_GetOwnProperty(ctx, &d, global, atom);
  JS_FreeAtom(ctx, atom);
  JS_FreeValue(ctx, global);
  if (r < 0) return leave(sb, finish_exception(sb, out));
  JSValue fn = JS_UNDEFINED;
  if (r == 1) {
    if (!(d.flags & JS_PROP_GETSET) && JS_IsFunction(ctx, d.value)) {
      fn = JS_DupValue(ctx, d.value);
    }
    JS_FreeValue(ctx, d.value);
    JS_FreeValue(ctx, d.getter);
    JS_FreeValue(ctx, d.setter);
  }
  if (JS_IsUndefined(fn)) {
    return leave(sb, result_code(out, GOLPO_QJS_E_NOT_FOUND,
                                 "no global function with that name"));
  }

  /* Build the arguments from host JSON. */
  char *buf = malloc(args_len + 1);
  if (buf == NULL) {
    JS_FreeValue(ctx, fn);
    return leave(sb, result_code(out, GOLPO_QJS_E_INTERNAL, "out of host memory"));
  }
  memcpy(buf, args_json, args_len);
  buf[args_len] = '\0';
  JSValue arr = json_to_value(ctx, buf, args_len);
  free(buf);
  if (JS_IsException(arr) || !JS_IsArray(arr)) {
    JS_FreeValue(ctx, fn);
    if (JS_IsException(arr)) {
      clear_exception(ctx);
    } else {
      JS_FreeValue(ctx, arr);
    }
    if (sb->fault != GOLPO_QJS_OK) {
      return leave(sb, result_code(out, sb->fault, fault_message(sb->fault)));
    }
    return leave(sb, result_code(out, GOLPO_QJS_E_INVALID_ARGUMENT,
                                 "arguments must be a JSON array"));
  }
  int64_t argc = 0;
  if (JS_GetLength(ctx, arr, &argc) < 0 || argc < 0 ||
      argc > GOLPO_QJS_MAX_ARGS) {
    JS_FreeValue(ctx, fn);
    JS_FreeValue(ctx, arr);
    clear_exception(ctx);
    if (sb->fault != GOLPO_QJS_OK) {
      return leave(sb, result_code(out, sb->fault, fault_message(sb->fault)));
    }
    return leave(sb, result_code(out, GOLPO_QJS_E_INVALID_ARGUMENT,
                                 "too many arguments"));
  }
  JSValue argv[GOLPO_QJS_MAX_ARGS];
  int n = 0;
  for (; n < (int)argc; n++) {
    /* Own data elements of a freshly parsed array: no getter can run. */
    argv[n] = JS_GetPropertyUint32(ctx, arr, (uint32_t)n);
    if (JS_IsException(argv[n])) break;
  }
  JS_FreeValue(ctx, arr);
  JSValue ret;
  if (n < (int)argc) {
    ret = JS_EXCEPTION;
  } else {
    ret = JS_Call(ctx, fn, JS_UNDEFINED, n, argv);
  }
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
