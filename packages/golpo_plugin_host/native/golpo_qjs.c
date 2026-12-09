/* SEED shim for task PLG-202. Task 2.3 replaces this with the real
 * native/golpo_qjs.c (limits, interrupt handler, structural serialiser, host
 * promise bridge; see design D1).
 *
 * Why a shim at all: JSValue is a 16-byte struct on 64-bit targets but a
 * NaN-boxed uint64 on 32-bit ones (armeabi-v7a), so Dart cannot declare one
 * FFI signature that is correct on every ABI. The shim keeps JSValue on the C
 * side and hands Dart only pointers and plain integers.
 *
 * No sandbox policy lives here yet. */
#include <stdlib.h>
#include <string.h>

#include "quickjs.h"

#define GOLPO_EXPORT __attribute__((visibility("default")))

/* Evaluates `len` bytes of UTF-8 `source` as a global script and returns the
 * result (or the exception) converted to a string, as a malloc'd NUL-terminated
 * buffer the caller releases with golpo_qjs_free_string. *is_error is 1 when
 * the script threw or failed to parse, else 0. Returns NULL only when even the
 * error text could not be produced (out of memory). */
GOLPO_EXPORT char *golpo_qjs_eval_to_string(JSContext *ctx, const char *source,
                                            size_t len, int *is_error) {
  JSValue val = JS_Eval(ctx, source, len, "<eval>", JS_EVAL_TYPE_GLOBAL);
  int failed = JS_IsException(val);
  if (failed) {
    JS_FreeValue(ctx, val);
    val = JS_GetException(ctx);
  }
  *is_error = failed;

  char *out = NULL;
  const char *str = JS_ToCString(ctx, val);
  if (str != NULL) {
    size_t n = strlen(str);
    out = (char *)malloc(n + 1);
    if (out != NULL) memcpy(out, str, n + 1);
    JS_FreeCString(ctx, str);
  } else {
    JS_FreeValue(ctx, JS_GetException(ctx));
  }
  JS_FreeValue(ctx, val);
  return out;
}

GOLPO_EXPORT void golpo_qjs_free_string(char *s) { free(s); }
