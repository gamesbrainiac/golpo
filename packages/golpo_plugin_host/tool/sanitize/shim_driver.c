/*
 * C driver for the sandbox shim, built and run under AddressSanitizer and
 * UndefinedBehaviorSanitizer by tool/sanitize.sh (never part of a normal
 * build). It runs the same kinds of hostile workloads as
 * test/native/shim_test.dart, so memory errors or undefined behaviour in the
 * shim, or in the engine paths the limits exercise, are reported by the
 * sanitizers instead of passing silently.
 */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include "golpo_qjs.h"

static int failures = 0;

#define CHECK(cond, ...)                          \
  do {                                            \
    if (!(cond)) {                                \
      failures++;                                 \
      fprintf(stderr, "FAIL %s:%d: ", __FILE__, __LINE__); \
      fprintf(stderr, __VA_ARGS__);               \
      fprintf(stderr, "\n");                      \
    }                                             \
  } while (0)

static void trace(const char *what) {
  if (getenv("GOLPO_QJS_TRACE") != NULL) fprintf(stderr, "case: %s\n", what);
}

static golpo_qjs_sandbox *new_sandbox(size_t mem, size_t stack, int32_t *flag,
                                      uint64_t budget_us) {
  golpo_qjs_sandbox *sb = golpo_qjs_sandbox_new(mem, stack, flag);
  CHECK(sb != NULL, "sandbox_new");
  if (sb != NULL) {
    CHECK(golpo_qjs_set_cpu_budget(sb, budget_us) == GOLPO_QJS_OK, "budget");
  }
  return sb;
}

static int32_t eval(golpo_qjs_sandbox *sb, const char *src,
                    golpo_qjs_result *out) {
  return golpo_qjs_eval(sb, src, strlen(src), "driver.js", 9,
                        GOLPO_QJS_EVAL_STRICT, out);
}

/* Evaluates `src` in a fresh sandbox and checks the code. */
static void expect_code(const char *name, const char *src, int32_t want,
                        size_t mem, uint64_t budget_us) {
  trace(name);
  golpo_qjs_sandbox *sb = new_sandbox(mem, 512 << 10, NULL, budget_us);
  if (sb == NULL) return;
  golpo_qjs_result r;
  int32_t code = eval(sb, src, &r);
  CHECK(code == want, "%s: code %d, want %d (%s)", name, code, want,
        r.error_message ? r.error_message : "");
  golpo_qjs_result_free(&r);
  CHECK(golpo_qjs_sandbox_free(sb) == GOLPO_QJS_OK, "%s: free", name);
}

/* Any of OK, EXCEPTION, STACK, MEMORY: the point is no crash. */
static void expect_no_crash(const char *name, const char *src, size_t stack) {
  trace(name);
  golpo_qjs_sandbox *sb = new_sandbox(32 << 20, stack, NULL, 10000000);
  if (sb == NULL) return;
  golpo_qjs_result r;
  int32_t code = eval(sb, src, &r);
  CHECK(code == GOLPO_QJS_OK || code == GOLPO_QJS_E_EXCEPTION ||
            code == GOLPO_QJS_E_STACK || code == GOLPO_QJS_E_MEMORY,
        "%s: code %d", name, code);
  golpo_qjs_result_free(&r);
  CHECK(golpo_qjs_sandbox_free(sb) == GOLPO_QJS_OK, "%s: free", name);
}

struct canceller {
  int32_t *flag;
  unsigned delay_ms;
};

static void *cancel_later(void *arg) {
  struct canceller *c = arg;
  struct timespec ts = {c->delay_ms / 1000, (long)(c->delay_ms % 1000) * 1000000L};
  nanosleep(&ts, NULL);
  golpo_qjs_flag_store(c->flag, 1);
  return NULL;
}

static void test_lifecycle(void) {
  for (int i = 0; i < 100; i++) {
    golpo_qjs_sandbox *sb = new_sandbox(4 << 20, 256 << 10, NULL, 1000000);
    golpo_qjs_result r;
    CHECK(eval(sb, "[1, 'two', {three: 3}]", &r) == GOLPO_QJS_OK, "eval");
    CHECK(r.json != NULL && strcmp(r.json, "[1,\"two\",{\"three\":3}]") == 0,
          "json %s", r.json ? r.json : "(null)");
    golpo_qjs_result_free(&r);
    golpo_qjs_sandbox_free(sb);
  }
  CHECK(golpo_qjs_sandbox_new(1024, 512 << 10, NULL) == NULL, "tiny heap");
  golpo_qjs_result r;
  CHECK(golpo_qjs_eval(NULL, "1", 1, NULL, 0, 0, &r) ==
            GOLPO_QJS_E_INVALID_HANDLE,
        "null handle");
  golpo_qjs_result_free(&r);
  golpo_qjs_result_free(NULL);
}

static void test_limits(void) {
  expect_code("cpu loop", "while (true) {}", GOLPO_QJS_E_CPU_BUDGET, 16 << 20,
              30000);
  expect_code("cpu finally",
              "function f() { try { while (true) {} } finally { return 1 } } f()",
              GOLPO_QJS_E_CPU_BUDGET, 16 << 20, 30000);
  expect_code("cpu regexp", "/(a+)+$/.test('a'.repeat(40) + 'b')",
              GOLPO_QJS_E_CPU_BUDGET, 16 << 20, 30000);
  expect_code("memory bomb",
              "const a = []; for (;;) a.push('x'.repeat(1 << 16) + a.length)",
              GOLPO_QJS_E_MEMORY, 8 << 20, 10000000);
  expect_code("memory caught",
              "for (;;) { try { const a = []; for (;;) a.push([a.length]); }"
              " catch (e) {} }",
              GOLPO_QJS_E_MEMORY, 8 << 20, 10000000);
  expect_code("big buffer", "try { new ArrayBuffer(64 << 20) } catch (e) {} 1",
              GOLPO_QJS_E_MEMORY, 8 << 20, 10000000);
  expect_code("recursion", "function r() { return r() + 1 } r()",
              GOLPO_QJS_E_STACK, 16 << 20, 10000000);
  expect_code("internal error", "throw new InternalError('x')",
              GOLPO_QJS_E_EXCEPTION, 16 << 20, 1000000);
  expect_code("syntax", "let = = ;", GOLPO_QJS_E_EXCEPTION, 16 << 20, 1000000);
  expect_code("throw object",
              "throw { toString() { for (;;) {} } }", GOLPO_QJS_E_EXCEPTION,
              16 << 20, 1000000);

  const char *native[] = {
      "let a = []; for (let i = 0; i < 1e5; i++) a = [a]; String(a)",
      "let o = {}; for (let i = 0; i < 1e5; i++) o = {o}; JSON.stringify(o)",
      "JSON.parse('['.repeat(1e5) + ']'.repeat(1e5))",
      "new RegExp('('.repeat(1e5) + 'a' + ')'.repeat(1e5)).test('a')",
      "eval('('.repeat(1e5) + '1' + ')'.repeat(1e5))",
      ("let p = {}; for (let i = 0; i < 1e5; i++) p = new Proxy(p, {}); "
      "Object.keys(p)"),
      "let f = () => 1; for (let i = 0; i < 1e5; i++) f = f.bind(null); f()",
  };
  size_t stacks[] = {64 << 10, 512 << 10, 4 << 20};
  for (size_t i = 0; i < sizeof(native) / sizeof(native[0]); i++) {
    for (size_t j = 0; j < sizeof(stacks) / sizeof(stacks[0]); j++) {
      expect_no_crash(native[i], native[i], stacks[j]);
    }
  }
}

static void test_cancel(void) {
  int32_t *flag = calloc(1, sizeof(int32_t));
  golpo_qjs_sandbox *sb = new_sandbox(16 << 20, 512 << 10, flag, 60000000);
  struct canceller c = {flag, 50};
  pthread_t t;
  pthread_create(&t, NULL, cancel_later, &c);
  golpo_qjs_result r;
  int32_t code =
      eval(sb, "for (;;) { try { while (true) {} } catch (e) {} }", &r);
  pthread_join(t, NULL);
  CHECK(code == GOLPO_QJS_E_CANCELLED, "cancel: %d", code);
  golpo_qjs_result_free(&r);
  CHECK(eval(sb, "1", &r) == GOLPO_QJS_E_FAULTED, "faulted");
  golpo_qjs_result_free(&r);
  trace("cancel free"); golpo_qjs_sandbox_free(sb);
  free(flag);
}

static void test_calls_and_jobs(void) {
  golpo_qjs_sandbox *sb = new_sandbox(16 << 20, 512 << 10, NULL, 5000000);
  golpo_qjs_result r;
  const char *setup =
      "globalThis.JSON = null;"
      "function echo(...a) { return a; }"
      "async function later(x) { await null; return x * 2; }"
      "async function fails() { await null; throw new TypeError('no'); }"
      "import('fs').catch((e) => { globalThis.importError = e.name; });";
  CHECK(eval(sb, setup, &r) == GOLPO_QJS_OK, "setup %s",
        r.error_message ? r.error_message : "");
  golpo_qjs_result_free(&r);

  const char *args = "[{\"a\":[1,2.5,\"\xc3\xa9\",null]},true]";
  CHECK(golpo_qjs_call(sb, "echo", 4, args, strlen(args), &r) == GOLPO_QJS_OK,
        "echo");
  CHECK(r.json != NULL && strcmp(r.json, args) == 0, "echo json %s",
        r.json ? r.json : "(null)");
  golpo_qjs_result_free(&r);

  CHECK(golpo_qjs_call(sb, "later", 5, "[21]", 4, &r) == GOLPO_QJS_PENDING,
        "pending");
  golpo_qjs_result_free(&r);
  int32_t executed = 0;
  CHECK(golpo_qjs_run_pending_jobs(sb, 1000, &executed, &r) == GOLPO_QJS_OK,
        "jobs");
  golpo_qjs_result_free(&r);
  CHECK(golpo_qjs_poll_result(sb, &r) == GOLPO_QJS_OK && r.json != NULL &&
            strcmp(r.json, "42") == 0,
        "poll");
  golpo_qjs_result_free(&r);

  CHECK(golpo_qjs_call(sb, "fails", 5, "[]", 2, &r) == GOLPO_QJS_PENDING,
        "fails pending");
  golpo_qjs_result_free(&r);
  golpo_qjs_run_pending_jobs(sb, 1000, NULL, &r);
  golpo_qjs_result_free(&r);
  CHECK(golpo_qjs_poll_result(sb, &r) == GOLPO_QJS_E_EXCEPTION &&
            strcmp(r.error_name, "TypeError") == 0,
        "rejection");
  golpo_qjs_result_free(&r);

  CHECK(eval(sb, "importError", &r) == GOLPO_QJS_OK && r.json != NULL &&
            strcmp(r.json, "\"ReferenceError\"") == 0,
        "dynamic import %s", r.json ? r.json : "(null)");
  golpo_qjs_result_free(&r);

  CHECK(golpo_qjs_call(sb, "missing", 7, "[]", 2, &r) == GOLPO_QJS_E_NOT_FOUND,
        "missing");
  golpo_qjs_result_free(&r);
  CHECK(golpo_qjs_call(sb, "echo", 4, "{", 1, &r) ==
            GOLPO_QJS_E_INVALID_ARGUMENT,
        "bad json");
  golpo_qjs_result_free(&r);

  /* A long message is truncated on a UTF-8 boundary. */
  CHECK(eval(sb, "throw new Error('\xc3\xa9'.repeat(10000))", &r) ==
            GOLPO_QJS_E_EXCEPTION && r.error_message_len == 4096,
        "truncation %zu", r.error_message_len);
  golpo_qjs_result_free(&r);

  /* An endless microtask chain ends with the budget. */
  trace("chain");
  CHECK(eval(sb, "const g = () => queueMicrotask(g); g();", &r) ==
            GOLPO_QJS_OK,
        "chain setup");
  golpo_qjs_result_free(&r);
  golpo_qjs_set_cpu_budget(sb, 30000);
  CHECK(golpo_qjs_run_pending_jobs(sb, 1 << 30, NULL, &r) ==
            GOLPO_QJS_E_CPU_BUDGET,
        "chain");
  golpo_qjs_result_free(&r);
  trace("calls free"); golpo_qjs_sandbox_free(sb);
}

int main(void) {
  test_lifecycle();
  test_limits();
  test_cancel();
  test_calls_and_jobs();
  if (failures != 0) {
    fprintf(stderr, "%d check(s) failed\n", failures);
    return 1;
  }
  printf("shim driver: all checks passed\n");
  return 0;
}
