/*
 * golpo_qjs_wasm.c: WebAssembly-only glue for the plugin SDK harness
 * (add-reference-plugins design D1, task 1.11).
 *
 * Linked with the app's unchanged sandbox shim (packages/golpo_plugin_host/
 * native/golpo_qjs.c) and the vendored, patched quickjs-ng amalgam by
 * scripts/build-engine.sh. It adds only what a WebAssembly host needs to
 * drive the shim's C API and to check what it loaded; it never touches a
 * sandbox or a JS value:
 *   - the engine's version string (the shim exports no JS_* symbol);
 *   - malloc/free for the buffers the host writes arguments into and the
 *     golpo_qjs_result / golpo_qjs_host_request records it passes;
 *   - the layout of those records (offsets and sizes from the compiler, so
 *     the TypeScript side never hard-codes a struct layout).
 */
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>

#include <emscripten/emscripten.h>

#include "golpo_qjs.h"
#include "quickjs.h"

/* The quickjs-ng version string, e.g. "0.18.0". */
EMSCRIPTEN_KEEPALIVE const char *golpo_wasm_engine_version(void) {
  return JS_GetVersion();
}

EMSCRIPTEN_KEEPALIVE void *golpo_wasm_alloc(size_t size) {
  return malloc(size == 0 ? 1 : size);
}

EMSCRIPTEN_KEEPALIVE void golpo_wasm_free(void *ptr) { free(ptr); }

/* Layout of the records crossing the boundary; -1 for an unknown field.
 * The host reads these once at load and refuses an engine whose layout
 * differs from the one it reads (see src/harness/engine-wasm.ts). */
EMSCRIPTEN_KEEPALIVE int32_t golpo_wasm_layout(int32_t field) {
  switch (field) {
  case 0: return (int32_t)sizeof(golpo_qjs_result);
  case 1: return (int32_t)offsetof(golpo_qjs_result, code);
  case 2: return (int32_t)offsetof(golpo_qjs_result, json);
  case 3: return (int32_t)offsetof(golpo_qjs_result, json_len);
  case 4: return (int32_t)offsetof(golpo_qjs_result, error_name);
  case 5: return (int32_t)offsetof(golpo_qjs_result, error_name_len);
  case 6: return (int32_t)offsetof(golpo_qjs_result, error_message);
  case 7: return (int32_t)offsetof(golpo_qjs_result, error_message_len);
  case 8: return (int32_t)offsetof(golpo_qjs_result, error_stack);
  case 9: return (int32_t)offsetof(golpo_qjs_result, error_stack_len);
  case 10: return (int32_t)offsetof(golpo_qjs_result, reason);
  case 11: return (int32_t)offsetof(golpo_qjs_result, detail);
  case 12: return (int32_t)offsetof(golpo_qjs_result, error_path);
  case 13: return (int32_t)offsetof(golpo_qjs_result, error_path_len);
  case 14: return (int32_t)sizeof(golpo_qjs_host_request);
  case 15: return (int32_t)offsetof(golpo_qjs_host_request, id);
  case 16: return (int32_t)offsetof(golpo_qjs_host_request, member);
  case 17: return (int32_t)offsetof(golpo_qjs_host_request, kind);
  case 18: return (int32_t)offsetof(golpo_qjs_host_request, flags);
  case 19: return (int32_t)offsetof(golpo_qjs_host_request, args_json);
  case 20: return (int32_t)offsetof(golpo_qjs_host_request, args_len);
  default: return -1;
  }
}
