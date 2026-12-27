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
    /* Alternate the two ways a sandbox is released (API version 3). */
    if (i % 2 == 0) {
      golpo_qjs_sandbox_free(sb);
    } else {
      golpo_qjs_sandbox_finalize(sb);
    }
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
      "import('fs').catch((e) => { globalThis.importError = e.name; }); 0";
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

  /* Entry-point inspection (API version 3) never runs the getter. */
  CHECK(eval(sb,
             "globalThis.hits = 0; globalThis.notFn = 1;"
             "Object.defineProperty(globalThis, 'acc',"
             " { get() { hits++; return echo; } }); 0",
             &r) == GOLPO_QJS_OK,
        "inspect setup");
  golpo_qjs_result_free(&r);
  struct {
    const char *name;
    int32_t kind;
  } kinds[] = {{"echo", GOLPO_QJS_GLOBAL_FUNCTION},
               {"acc", GOLPO_QJS_GLOBAL_ACCESSOR},
               {"notFn", GOLPO_QJS_GLOBAL_NOT_FUNCTION},
               {"missing", GOLPO_QJS_GLOBAL_ABSENT}};
  for (size_t i = 0; i < sizeof(kinds) / sizeof(kinds[0]); i++) {
    int32_t kind = -1;
    CHECK(golpo_qjs_inspect_global(sb, kinds[i].name, strlen(kinds[i].name),
                                   &kind, &r) == GOLPO_QJS_OK &&
              kind == kinds[i].kind,
          "inspect %s: %d", kinds[i].name, kind);
    golpo_qjs_result_free(&r);
  }
  CHECK(golpo_qjs_inspect_global(sb, "echo", 4, NULL, &r) ==
            GOLPO_QJS_E_INVALID_ARGUMENT,
        "inspect null kind");
  golpo_qjs_result_free(&r);
  CHECK(eval(sb, "hits", &r) == GOLPO_QJS_OK && r.json != NULL &&
            strcmp(r.json, "0") == 0,
        "inspect ran the getter %s", r.json ? r.json : "(null)");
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

/* The structural serializer (task 2.4) on hostile values: every outcome is
 * a clean OK or REJECTED with the expected reason, never a fault. */
static void expect_value(golpo_qjs_sandbox *sb, const char *src, int32_t code,
                         int32_t reason) {
  trace(src);
  golpo_qjs_result r;
  int32_t got = eval(sb, src, &r);
  CHECK(got == code && r.reason == reason, "%s: code %d reason %d (%s) at %s",
        src, got, r.reason, r.error_message ? r.error_message : "",
        r.error_path ? r.error_path : "");
  CHECK(got != GOLPO_QJS_E_REJECTED ||
            (r.error_path != NULL && r.error_path_len <= GOLPO_QJS_MAX_PATH_BYTES &&
             strlen(r.error_path) == r.error_path_len),
        "%s: path", src);
  golpo_qjs_result_free(&r);
  CHECK(golpo_qjs_sandbox_fault(sb) == GOLPO_QJS_OK, "%s: faulted", src);
}

static void test_serializer(void) {
  golpo_qjs_sandbox *sb = new_sandbox(128 << 20, 512 << 10, NULL, 60000000);
  if (sb == NULL) return;
  golpo_qjs_result r;
  CHECK(eval(sb,
             "globalThis.hits = 0;"
             "const h = { get() { hits++; }, set(v) { hits++; } };"
             "Object.defineProperty(Object.prototype, 'x', h);"
             "Object.defineProperty(Array.prototype, '1', h);"
             "globalThis.big = {}; for (let i = 0; i < 2e5; i++) big[i] = i;"
             "globalThis.huge = {}; for (let i = 0; i < 5e5; i++) huge[i] = 0;"
             "function id(x) { return x; }"
             "function echo(...a) { return a; }"
             "0",
             &r) == GOLPO_QJS_OK,
        "serializer setup %s", r.error_message ? r.error_message : "");
  golpo_qjs_result_free(&r);

  const int32_t ok = GOLPO_QJS_OK, rej = GOLPO_QJS_E_REJECTED;
  expect_value(sb, "({a: [1, 'two', {b: null}], c: 1.5, d: -0})", ok, 0);
  expect_value(sb, "({get g() { hits++; }})", rej, GOLPO_QJS_REASON_ACCESSOR);
  expect_value(sb, "new Proxy({}, { ownKeys() { hits++; return []; } })", rej,
               GOLPO_QJS_REASON_PROXY);
  expect_value(sb,
               "(() => { const p = Proxy.revocable([], {}); p.revoke();"
               " return [p.proxy]; })()",
               rej, GOLPO_QJS_REASON_PROXY);
  expect_value(sb, "(() => { const o = {}; o.o = [o]; return o; })()", rej,
               GOLPO_QJS_REASON_CYCLE);
  expect_value(sb,
               "(() => { let v = 0; for (let i = 0; i < 1e5; i++) v = [v];"
               " return v; })()",
               rej, GOLPO_QJS_REASON_TOO_DEEP);
  expect_value(sb, "new Array(4e9)", rej, GOLPO_QJS_REASON_TOO_MANY_ITEMS);
  /* Properties are bounded by bytes: big fits the key bound but its
   * output does not; huge is refused before its keys are listed. */
  expect_value(sb, "({w: big})", rej, GOLPO_QJS_REASON_TOO_LARGE);
  expect_value(sb, "({w: huge})", rej, GOLPO_QJS_REASON_TOO_LARGE);
  expect_value(sb,
               "(() => { const o = {}; for (let i = 0; i < 5e4; i++)"
               " o['k' + i] = i; return o; })()",
               ok, 0);
  expect_value(sb, "[Array.from({length: 2499}, () => 0), Array.from({length: 2499}, () => 0)]", ok, 0);
  expect_value(sb, "[Array.from({length: 2499}, () => 0), Array.from({length: 2500}, () => 0)]", rej,
               GOLPO_QJS_REASON_TOO_MANY_ITEMS);
  expect_value(sb, "'x'.repeat(2 * 1024 * 1024 - 2)", ok, 0);
  expect_value(sb, "'\\u0001'.repeat(400000)", rej, GOLPO_QJS_REASON_TOO_LARGE);
  expect_value(sb, "'\\u00e9'.repeat(3e6)", rej, GOLPO_QJS_REASON_TOO_LARGE);
  expect_value(sb, "({['k'.repeat(3e6)]: 1})", rej, GOLPO_QJS_REASON_TOO_LARGE);
  expect_value(sb, "['ok', '\\ud800']", rej, GOLPO_QJS_REASON_INVALID_STRING);
  expect_value(sb, "({['\\u202e\"\\n'.repeat(300) + '\\udfff']: 0})", rej,
               GOLPO_QJS_REASON_INVALID_STRING);
  expect_value(sb,
               "(() => { let v = 1n; for (let i = 0; i < 31; i++)"
               " v = {['\\u00e9'.repeat(200) + i]: v}; return v; })()",
               rej, GOLPO_QJS_REASON_UNSUPPORTED_TYPE);
  expect_value(sb, "[1, , 3]", rej, GOLPO_QJS_REASON_UNSUPPORTED_TYPE);
  const char *exotic[] = {"new Date()", "/a/g", "new Map([[1, 2]])",
                          "new Uint8Array(8)", "Promise.resolve()",
                          "new Error('e')", "Object(1n)", "Symbol()", "10n",
                          "NaN", "[undefined]", "new (class A {})()",
                          "(function () { return arguments; })()", "() => 0"};
  for (size_t i = 0; i < sizeof(exotic) / sizeof(exotic[0]); i++) {
    expect_value(sb, exotic[i], rej, GOLPO_QJS_REASON_UNSUPPORTED_TYPE);
  }
  expect_value(sb, "hits", ok, 0);
  CHECK(eval(sb, "hits", &r) == GOLPO_QJS_OK && r.json != NULL &&
            strcmp(r.json, "0") == 0,
        "plugin code ran during serialization: %s", r.json ? r.json : "");
  golpo_qjs_result_free(&r);
  trace("serializer free");
  golpo_qjs_sandbox_free(sb);
}

static int32_t call_raw(golpo_qjs_sandbox *sb, const char *fn,
                        const char *args, size_t len, golpo_qjs_result *out) {
  return golpo_qjs_call(sb, fn, strlen(fn), args, len, out);
}

/* The argument reader on hostile bytes: malformed and mutated JSON, deep
 * nesting, huge strings and invalid UTF-8. */
static void test_arguments(void) {
  golpo_qjs_sandbox *sb = new_sandbox(64 << 20, 512 << 10, NULL, 60000000);
  if (sb == NULL) return;
  golpo_qjs_result r;
  CHECK(eval(sb, "function id(x) { return x; } 0", &r) == GOLPO_QJS_OK, "id");
  golpo_qjs_result_free(&r);

  const char *bad[] = {
      "[", "[1,", "[{", "[{\"a\"", "[{\"a\":", "[\"\\u", "[\"\\ud800\\u",
      "[\"\\", "[-", "[1e", "[1.", "[tru", "[\"\xff\"]", "[\"\xed\xa0\x80\"]",
      "[\"\xf4\x90\x80\x80\"]", "[\"\xc0\xaf\"]", "[\"\xe2\x82\"]",
      "[{\"a\":1,\"a\":2}]", "[1e999]", "[1]]", "[[]{}]",
  };
  for (size_t i = 0; i < sizeof(bad) / sizeof(bad[0]); i++) {
    trace(bad[i]);
    int32_t code = call_raw(sb, "id", bad[i], strlen(bad[i]), &r);
    CHECK(code == GOLPO_QJS_E_INVALID_ARGUMENT &&
              r.reason != GOLPO_QJS_REASON_NONE,
          "bad args %zu: %d", i, code);
    golpo_qjs_result_free(&r);
  }

  /* 100000 nested arrays (far beyond the depth limit) and a 2 MiB string. */
  size_t n = 200002;
  char *deep = malloc(n + 1);
  deep[0] = '[';
  memset(deep + 1, '[', 100000);
  memset(deep + 100001, ']', 100000);
  deep[n - 1] = ']';
  deep[n] = '\0';
  CHECK(call_raw(sb, "id", deep, n, &r) == GOLPO_QJS_E_INVALID_ARGUMENT &&
            r.reason == GOLPO_QJS_REASON_TOO_DEEP,
        "deep args");
  golpo_qjs_result_free(&r);
  free(deep);

  size_t big = 2 * 1024 * 1024;
  char *s = malloc(big + 1);
  memcpy(s, "[\"", 2);
  memset(s + 2, 'x', big - 4);
  memcpy(s + big - 2, "\"]", 2);
  CHECK(call_raw(sb, "id", s, big, &r) == GOLPO_QJS_OK &&
            r.json_len == big - 2,
        "2 MiB args");
  golpo_qjs_result_free(&r);
  CHECK(call_raw(sb, "id", s, big + 1, &r) == GOLPO_QJS_E_INVALID_ARGUMENT,
        "2 MiB + 1 args");
  golpo_qjs_result_free(&r);
  free(s);

  /* Deterministic mutation fuzz of a valid document. */
  const char *seed_doc =
      "[{\"a\":[1,-2.5e3,true,false,null,\"\\u00e9\\ud834\\udd1e\\n\"],"
      "\"__proto__\":{\"b\":{}},\"c\":\"\xc3\xa9\xf0\x9d\x84\x9e\"},[[[]]],0]";
  size_t len = strlen(seed_doc);
  char *buf = malloc(len + 1);
  uint32_t state = 2404;
  int outcomes[3] = {0, 0, 0};
  for (int i = 0; i < 20000; i++) {
    memcpy(buf, seed_doc, len + 1);
    int edits = 1 + (int)(state % 4);
    for (int e = 0; e < edits; e++) {
      state = state * 1664525u + 1013904223u;
      size_t at = (state >> 8) % len;
      state = state * 1664525u + 1013904223u;
      buf[at] = (char)(state >> 24);
    }
    state = state * 1664525u + 1013904223u;
    size_t cut = len - (state >> 8) % 3; /* sometimes truncated */
    int32_t code = call_raw(sb, "id", buf, cut, &r);
    CHECK(code == GOLPO_QJS_OK || code == GOLPO_QJS_E_INVALID_ARGUMENT ||
              code == GOLPO_QJS_E_REJECTED,
          "fuzz %d: code %d", i, code);
    outcomes[code == GOLPO_QJS_OK ? 0 : code == GOLPO_QJS_E_REJECTED ? 1 : 2]++;
    golpo_qjs_result_free(&r);
  }
  free(buf);
  CHECK(golpo_qjs_sandbox_fault(sb) == GOLPO_QJS_OK, "fuzz faulted");
  if (getenv("GOLPO_QJS_TRACE") != NULL) {
    fprintf(stderr, "fuzz: ok %d rejected %d invalid %d\n", outcomes[0],
            outcomes[1], outcomes[2]);
  }
  trace("arguments free");
  golpo_qjs_sandbox_free(sb);
}

static int32_t settle(golpo_qjs_sandbox *sb, uint32_t id, int ok,
                      const char *json) {
  golpo_qjs_result r;
  int32_t code = golpo_qjs_host_settle(sb, id, ok, json, strlen(json), &r);
  golpo_qjs_result_free(&r);
  return code;
}

static golpo_qjs_sandbox *host_sandbox(uint64_t budget_us) {
  golpo_qjs_sandbox *sb = new_sandbox(32 << 20, 512 << 10, NULL, budget_us);
  if (sb == NULL) return NULL;
  CHECK(golpo_qjs_host_define(sb, "log.info", 8, GOLPO_QJS_HOST_NOTIFY) ==
            GOLPO_QJS_OK,
        "define log");
  CHECK(golpo_qjs_host_define(sb, "fetch", 5, GOLPO_QJS_HOST_ASYNC) ==
            GOLPO_QJS_OK,
        "define fetch");
  CHECK(golpo_qjs_host_define(sb, "storage.get", 11, GOLPO_QJS_HOST_ASYNC) ==
            GOLPO_QJS_OK,
        "define storage.get");
  CHECK(golpo_qjs_host_define(sb, "storage", 7, GOLPO_QJS_HOST_ASYNC) ==
            GOLPO_QJS_E_INVALID_ARGUMENT,
        "namespace clash");
  CHECK(golpo_qjs_host_define(sb, "PluginError", 11, GOLPO_QJS_HOST_ASYNC) ==
            GOLPO_QJS_E_INVALID_ARGUMENT,
        "reserved PluginError");
  CHECK(golpo_qjs_host_define(sb, "apiVersion.x", 12, GOLPO_QJS_HOST_ASYNC) ==
            GOLPO_QJS_E_INVALID_ARGUMENT,
        "reserved apiVersion");
  /* API version 7: read-only string values. */
  CHECK(golpo_qjs_host_define(sb, "auth.url", 8, GOLPO_QJS_HOST_VALUE) ==
            GOLPO_QJS_E_INVALID_ARGUMENT,
        "value kind through define");
  CHECK(golpo_qjs_host_define_value(sb, "auth.url", 8, "a\nb", 3) ==
            GOLPO_QJS_E_INVALID_ARGUMENT,
        "value with a control character");
  {
    char big[GOLPO_QJS_MAX_HOST_VALUE_BYTES + 1];
    memset(big, 'x', sizeof big);
    CHECK(golpo_qjs_host_define_value(sb, "auth.url", 8, big, sizeof big) ==
              GOLPO_QJS_E_INVALID_ARGUMENT,
          "value too long");
    CHECK(golpo_qjs_host_define_value(sb, "auth.url", 8, big,
                                      GOLPO_QJS_MAX_HOST_VALUE_BYTES) ==
              GOLPO_QJS_OK,
          "value at the limit");
  }
  golpo_qjs_result r;
  CHECK(golpo_qjs_host_install(sb, "1.x", 3, &r) ==
            GOLPO_QJS_E_INVALID_ARGUMENT,
        "bad api version");
  golpo_qjs_result_free(&r);
  CHECK(golpo_qjs_host_install(sb, "1.0", 3, &r) == GOLPO_QJS_OK, "install");
  golpo_qjs_result_free(&r);
  CHECK(golpo_qjs_host_install(sb, "1.0", 3, &r) == GOLPO_QJS_E_STATE,
        "install twice");
  golpo_qjs_result_free(&r);
  return sb;
}

/* The host bridge (API version 4): requests, settling once, abandoning,
 * refusals, notify bounds, a hostile `then` during settle, and freeing a
 * sandbox with requests outstanding. */
static void test_host_bridge(void) {
  trace("host bridge");
  golpo_qjs_sandbox *sb = host_sandbox(10000000);
  if (sb == NULL) return;
  golpo_qjs_result r;
  const char *setup =
      "globalThis.got = [];"
      "async function run() {"
      "  const [a, b] = await Promise.all([host.fetch('a', {n: 1}),"
      "                                    host.storage.get('k')]);"
      "  try { await host.fetch(1); } catch (e) { got.push(e.code); }"
      "  const o = {}; o.o = o;"
      "  try { await host.fetch(o); } catch (e) { got.push(e.reason); }"
      "  host.log.info('x'.repeat(20000), {big: 'y'.repeat(20000)});"
      "  return [a, b, got];"
      "}";
  CHECK(eval(sb, setup, &r) == GOLPO_QJS_OK, "bridge setup %s",
        r.error_message ? r.error_message : "");
  golpo_qjs_result_free(&r);
  CHECK(golpo_qjs_call(sb, "run", 3, "[]", 2, &r) == GOLPO_QJS_PENDING,
        "run pending");
  golpo_qjs_result_free(&r);

  golpo_qjs_host_request q1, q2, none;
  CHECK(golpo_qjs_host_next(sb, &q1) == GOLPO_QJS_OK && q1.id == 1 &&
            q1.member == 1 && strcmp(q1.args_json, "[\"a\",{\"n\":1}]") == 0,
        "first request");
  CHECK(golpo_qjs_host_next(sb, &q2) == GOLPO_QJS_OK && q2.id == 2 &&
            q2.member == 2,
        "second request");
  CHECK(golpo_qjs_host_next(sb, &none) == GOLPO_QJS_E_NOT_FOUND, "drained");
  CHECK(golpo_qjs_host_outstanding(sb) == 2, "outstanding");
  CHECK(settle(sb, q1.id, 1, "[1,2]") == GOLPO_QJS_E_INVALID_ARGUMENT,
        "two values");
  CHECK(settle(sb, q1.id, 1, "[\"A\"]") == GOLPO_QJS_OK, "settle a");
  CHECK(settle(sb, q1.id, 1, "[\"A2\"]") == GOLPO_QJS_E_NOT_FOUND, "twice");
  CHECK(settle(sb, 77, 1, "[0]") == GOLPO_QJS_E_NOT_FOUND, "unknown id");
  CHECK(settle(sb, q2.id, 1, "[{\"v\":[1,2,3]}]") == GOLPO_QJS_OK, "settle b");
  golpo_qjs_host_request_free(&q1);
  golpo_qjs_host_request_free(&q2);
  golpo_qjs_host_request_free(&none);
  golpo_qjs_host_request_free(NULL);

  /* Pump: the third request (fetch(1)) is rejected by the host. */
  golpo_qjs_run_pending_jobs(sb, 1000, NULL, &r);
  golpo_qjs_result_free(&r);
  golpo_qjs_host_request q3;
  CHECK(golpo_qjs_host_next(sb, &q3) == GOLPO_QJS_OK && q3.id == 3, "third");
  CHECK(settle(sb, q3.id, 0,
               "[{\"code\":\"network\",\"message\":\"m\",\"reason\":\"r\"}]") ==
            GOLPO_QJS_OK,
        "reject c");
  golpo_qjs_host_request_free(&q3);
  golpo_qjs_run_pending_jobs(sb, 1000, NULL, &r);
  golpo_qjs_result_free(&r);
  /* The cyclic argument never became a request; the log entry did. */
  golpo_qjs_host_request q4;
  CHECK(golpo_qjs_host_next(sb, &q4) == GOLPO_QJS_OK &&
            q4.kind == GOLPO_QJS_HOST_NOTIFY &&
            (q4.flags & GOLPO_QJS_HOST_FLAG_TRUNCATED) &&
            (q4.flags & GOLPO_QJS_HOST_FLAG_FIELDS_DROPPED),
        "log entry flags %d", q4.flags);
  golpo_qjs_host_request_free(&q4);
  CHECK(golpo_qjs_poll_result(sb, &r) == GOLPO_QJS_OK && r.json != NULL &&
            strcmp(r.json,
                   "[\"A\",{\"v\":[1,2,3]},[\"network\",\"invalid-output\"]]") ==
                0,
        "bridge result %s", r.json ? r.json : "(null)");
  golpo_qjs_result_free(&r);

  /* Flood of notify entries: bounded and counted. */
  CHECK(eval(sb, "for (let i = 0; i < 2000; i++) host.log.info(i); 0", &r) ==
            GOLPO_QJS_OK,
        "flood");
  golpo_qjs_result_free(&r);
  int taken = 0;
  golpo_qjs_host_request q;
  while (golpo_qjs_host_next(sb, &q) == GOLPO_QJS_OK) {
    taken++;
    golpo_qjs_host_request_free(&q);
  }
  CHECK(taken == GOLPO_QJS_MAX_NOTIFY_QUEUED, "flood kept %d", taken);
  CHECK(golpo_qjs_host_take_dropped(sb) == 2000 - GOLPO_QJS_MAX_NOTIFY_QUEUED,
        "flood dropped");

  /* Too many outstanding requests are refused in the sandbox. */
  CHECK(eval(sb,
             "globalThis.lim = [];"
             "for (let i = 0; i < 70; i++)"
             " host.fetch(i).catch((e) => lim.push(e.reason)); 0",
             &r) == GOLPO_QJS_OK,
        "limit setup");
  golpo_qjs_result_free(&r);
  CHECK(golpo_qjs_host_outstanding(sb) == GOLPO_QJS_MAX_HOST_PENDING,
        "limit outstanding");
  CHECK(golpo_qjs_abandon(sb) == GOLPO_QJS_OK, "abandon");
  CHECK(golpo_qjs_host_outstanding(sb) == 0, "abandoned");
  CHECK(golpo_qjs_host_next(sb, &q) == GOLPO_QJS_E_NOT_FOUND, "abandoned next");
  golpo_qjs_run_pending_jobs(sb, 1000, NULL, &r);
  golpo_qjs_result_free(&r);
  CHECK(eval(sb, "lim.length", &r) == GOLPO_QJS_OK && r.json != NULL &&
            strcmp(r.json, "6") == 0,
        "limit refusals %s", r.json ? r.json : "(null)");
  golpo_qjs_result_free(&r);

  /* Requests outstanding at free time are released by free. */
  CHECK(eval(sb, "host.fetch(1); host.fetch(2); host.log.info('z'); 0", &r) ==
            GOLPO_QJS_OK,
        "outstanding at free");
  golpo_qjs_result_free(&r);
  CHECK(golpo_qjs_host_next(sb, &q) == GOLPO_QJS_OK, "take one");
  golpo_qjs_host_request_free(&q);
  CHECK(golpo_qjs_sandbox_free(sb) == GOLPO_QJS_OK, "bridge free");

  /* A hostile `then` getter runs during settle, under the CPU budget, and
   * the request can never be settled again. */
  trace("hostile then");
  sb = host_sandbox(30000);
  if (sb == NULL) return;
  CHECK(eval(sb,
             "Object.defineProperty(Object.prototype, 'then',"
             " { get() { for (;;) {} } }); host.fetch(); 0",
             &r) == GOLPO_QJS_OK,
        "then setup");
  golpo_qjs_result_free(&r);
  CHECK(golpo_qjs_host_next(sb, &q) == GOLPO_QJS_OK, "then take");
  CHECK(settle(sb, q.id, 1, "[{}]") == GOLPO_QJS_E_CPU_BUDGET, "then budget");
  CHECK(settle(sb, q.id, 1, "[{}]") == GOLPO_QJS_E_FAULTED, "then faulted");
  golpo_qjs_host_request_free(&q);
  golpo_qjs_sandbox_finalize(sb);

  /* Defining after plugin code ran is refused. */
  sb = new_sandbox(16 << 20, 512 << 10, NULL, 1000000);
  if (sb == NULL) return;
  CHECK(eval(sb, "1", &r) == GOLPO_QJS_OK, "late eval");
  golpo_qjs_result_free(&r);
  CHECK(golpo_qjs_host_define(sb, "fetch", 5, GOLPO_QJS_HOST_ASYNC) ==
            GOLPO_QJS_E_STATE,
        "late define");
  CHECK(golpo_qjs_host_install(sb, "1.0", 3, &r) == GOLPO_QJS_E_STATE,
        "late install");
  golpo_qjs_result_free(&r);
  golpo_qjs_sandbox_free(sb);
}

/* host.PluginError (API version 5): construction, the record read on a
 * throw and a rejection, tampering, look-alikes, host-made rejections,
 * many instances collected by the GC, and a sandbox freed while instances
 * are alive. */
static void expect_thrown(golpo_qjs_sandbox *sb, const char *what,
                          const char *src, const char *want_json,
                          const char *want_message) {
  golpo_qjs_result r;
  int32_t code = eval(sb, src, &r);
  CHECK(code == GOLPO_QJS_E_EXCEPTION, "%s: code %d (%s)", what, code,
        r.error_message ? r.error_message : "");
  if (want_json == NULL) {
    CHECK(r.json == NULL, "%s: json %s", what, r.json ? r.json : "");
  } else {
    CHECK(r.json != NULL && strcmp(r.json, want_json) == 0, "%s: json %s",
          what, r.json ? r.json : "(null)");
  }
  if (want_message != NULL) {
    CHECK(r.error_message != NULL && strcmp(r.error_message, want_message) == 0,
          "%s: message %s", what, r.error_message ? r.error_message : "(null)");
  }
  golpo_qjs_result_free(&r);
}

static void test_plugin_error(void) {
  trace("plugin error");
  golpo_qjs_sandbox *sb = host_sandbox(10000000);
  if (sb == NULL) return;
  golpo_qjs_result r;
  CHECK(eval(sb, "host.apiVersion", &r) == GOLPO_QJS_OK && r.json != NULL &&
            strcmp(r.json, "\"1.0\"") == 0,
        "apiVersion %s", r.json ? r.json : "(null)");
  golpo_qjs_result_free(&r);
  expect_thrown(sb, "plain",
                "throw host.PluginError('network', 'down', {reason: 'r',"
                " retryAfterSeconds: 2.5})",
                "{\"origin\":\"plugin\",\"code\":\"network\","
                "\"reason\":\"r\",\"retryAfterSeconds\":2.5}",
                "down");
  expect_thrown(sb, "tampered",
                "const e = new host.PluginError('not-entitled', 'gone');"
                "Error.prototype.message = 'x';"
                "Object.defineProperty(Object.prototype, 'code',"
                " {get() { for (;;) {} }});"
                "try { e.code = 'network'; } catch (_) {}"
                "throw e",
                "{\"origin\":\"plugin\",\"code\":\"not-entitled\"}",
                "gone");
  expect_thrown(sb, "look-alike",
                "const f = new Error('m'); f.code = 'network'; throw f", NULL,
                NULL);
  expect_thrown(sb, "from prototype",
                "throw Object.create(host.PluginError.prototype)", NULL, NULL);
  expect_thrown(sb, "proxy",
                "throw new Proxy(host.PluginError('network', 'p'), {})", NULL,
                NULL);
  expect_thrown(sb, "long code",
                "throw host.PluginError('n'.repeat(5000), 'm'.repeat(10000),"
                " {reason: '\\ud800'})",
                "{\"origin\":\"plugin\"}", NULL);
  expect_thrown(sb, "bad argument", "host.PluginError(1, 'm')", NULL, NULL);
  expect_thrown(sb, "accessor option",
                "throw host.PluginError('network', 'm',"
                " {get reason() { for (;;) {} }})",
                "{\"origin\":\"plugin\",\"code\":\"network\"}", "m");
  /* Many instances: the finalizer releases every record. */
  CHECK(eval(sb,
             "for (let i = 0; i < 20000; i++) host.PluginError('network',"
             " 'm' + i, {reason: 'r' + i}); 0",
             &r) == GOLPO_QJS_OK,
        "many");
  golpo_qjs_result_free(&r);

  /* A host-made rejection is a PluginError marked as the host's. */
  CHECK(eval(sb,
             "globalThis.seen = null;"
             "async function run() {"
             "  try { await host.fetch('x'); }"
             "  catch (e) { seen = e instanceof host.PluginError; throw e; }"
             "}",
             &r) == GOLPO_QJS_OK,
        "host setup");
  golpo_qjs_result_free(&r);
  CHECK(golpo_qjs_call(sb, "run", 3, "[]", 2, &r) == GOLPO_QJS_PENDING,
        "run pending");
  golpo_qjs_result_free(&r);
  golpo_qjs_host_request q;
  CHECK(golpo_qjs_host_next(sb, &q) == GOLPO_QJS_OK, "take");
  CHECK(settle(sb, q.id, 0,
               "[{\"code\":\"network\",\"message\":\"off\","
               "\"reason\":\"offline\",\"extra\":[1]}]") == GOLPO_QJS_OK,
        "reject");
  golpo_qjs_host_request_free(&q);
  golpo_qjs_run_pending_jobs(sb, 1000, NULL, &r);
  golpo_qjs_result_free(&r);
  CHECK(golpo_qjs_poll_result(sb, &r) == GOLPO_QJS_E_EXCEPTION &&
            r.json != NULL &&
            strcmp(r.json, "{\"origin\":\"host\",\"code\":\"network\","
                           "\"reason\":\"offline\"}") == 0,
        "host rejection %s", r.json ? r.json : "(null)");
  golpo_qjs_result_free(&r);
  CHECK(eval(sb, "seen", &r) == GOLPO_QJS_OK && r.json != NULL &&
            strcmp(r.json, "true") == 0,
        "instanceof");
  golpo_qjs_result_free(&r);

  /* Freed with live instances (also held in a cycle). */
  CHECK(eval(sb,
             "globalThis.keep = [];"
             "for (let i = 0; i < 100; i++) keep.push(host.PluginError('x'));"
             "const o = {e: keep[0]}; o.self = o; keep.push(o); 0",
             &r) == GOLPO_QJS_OK,
        "keep");
  golpo_qjs_result_free(&r);
  CHECK(golpo_qjs_sandbox_free(sb) == GOLPO_QJS_OK, "plugin error free");

  /* Under memory pressure: refused allocations fault, never crash. */
  trace("plugin error memory");
  sb = host_sandbox(10000000);
  if (sb == NULL) return;
  int32_t code = eval(sb,
                      "const a = []; for (;;) a.push(host.PluginError('n',"
                      " 'm'.repeat(64)));",
                      &r);
  CHECK(code == GOLPO_QJS_E_MEMORY, "memory: code %d", code);
  golpo_qjs_result_free(&r);
  CHECK(golpo_qjs_sandbox_free(sb) == GOLPO_QJS_OK, "memory free");
}

/* A stack overflow is an uncatchable, sticky fault (API version 6, patched
 * engine): every shape, caught or not, at load, in a promise executor, a
 * promise callback, an async function or around a finally block, ends with
 * GOLPO_QJS_E_STACK, and only the `before` log reaches the host. */
static void test_stack_overflow(void) {
  const char *shapes[] = {
      "function f(n) { return f(n + 1) + 1; } return f(0);",
      "function e(n) { return o(n + 1); } function o(n) { return e(n + 1); }"
      " return e(0);",
      "const o = { get x() { return o.x; } }; return o.x;",
      "const o = { toString() { return '' + o; } }; return '' + o;",
      "const o = { valueOf() { return +o; } }; return +o;",
      "const o = { [Symbol.toPrimitive]() { return `${o}`; } }; return `${o}`;",
      "function C() { return new C(); } return new C();",
      "const p = new Proxy({}, { get(t, k) { return p[k]; } }); return p.x;",
      "const o = { toJSON() { return JSON.stringify(o); } };"
      " return JSON.stringify(o);",
      "return JSON.parse('['.repeat(1e5) + ']'.repeat(1e5));",
      "let a = []; for (let i = 0; i < 1e5; i++) a = [a]; return String(a);",
      "return new RegExp('(?:'.repeat(1e5) + 'a' + ')'.repeat(1e5));",
  };
  const char *settings[] = {
      "host.log.info('before'); overflow(); host.log.info('after');",
      "host.log.info('before');"
      " try { overflow(); } catch (e) { host.log.info('caught'); }"
      " host.log.info('after');",
      "host.log.info('before');"
      " try { overflow(); } finally { host.log.info('finally'); }",
      "host.log.info('before'); new Promise(() => overflow());"
      " host.log.info('after');",
      "host.log.info('before'); Promise.resolve().then(() => overflow())"
      ".catch(() => host.log.info('caught'));",
      "host.log.info('before'); (async () => {"
      " try { await null; overflow(); } catch (e) { host.log.info('caught'); }"
      " })();",
  };
  size_t stacks[] = {64 << 10, 512 << 10, 4 << 20};
  char src[2048];
  for (size_t i = 0; i < sizeof(shapes) / sizeof(shapes[0]); i++) {
    for (size_t j = 0; j < sizeof(settings) / sizeof(settings[0]); j++) {
      for (size_t k = 0; k < sizeof(stacks) / sizeof(stacks[0]); k++) {
        /* The trailing `undefined` keeps a promise out of the result. */
        snprintf(src, sizeof src, "function overflow() { %s }\n%s\nundefined;",
                 shapes[i], settings[j]);
        trace(src);
        golpo_qjs_sandbox *sb = new_sandbox(32 << 20, stacks[k], NULL, 10000000);
        if (sb == NULL) continue;
        CHECK(golpo_qjs_host_define(sb, "log.info", 8, GOLPO_QJS_HOST_NOTIFY) ==
                  GOLPO_QJS_OK,
              "define log");
        golpo_qjs_result r;
        CHECK(golpo_qjs_host_install(sb, "1.0", 3, &r) == GOLPO_QJS_OK,
              "install");
        golpo_qjs_result_free(&r);
        int32_t code = eval(sb, src, &r);
        golpo_qjs_result_free(&r);
        if (code == GOLPO_QJS_OK) {
          int32_t executed = 0;
          code = golpo_qjs_run_pending_jobs(sb, 1000, &executed, &r);
          golpo_qjs_result_free(&r);
        }
        CHECK(code == GOLPO_QJS_E_STACK, "%s @ %zu: code %d", src, stacks[k],
              code);
        CHECK(golpo_qjs_sandbox_fault(sb) == GOLPO_QJS_E_STACK, "%s: fault",
              src);
        CHECK(eval(sb, "1", &r) == GOLPO_QJS_E_FAULTED, "%s: sticky", src);
        golpo_qjs_result_free(&r);
        int logs = 0;
        golpo_qjs_host_request q;
        while (golpo_qjs_host_next(sb, &q) == GOLPO_QJS_OK) {
          CHECK(q.args_json != NULL && strcmp(q.args_json, "[\"before\"]") == 0,
                "%s: logged %s", src, q.args_json ? q.args_json : "(null)");
          logs++;
          golpo_qjs_host_request_free(&q);
        }
        CHECK(logs == 1, "%s: %d logs", src, logs);
        CHECK(golpo_qjs_sandbox_free(sb) == GOLPO_QJS_OK, "free");
      }
    }
  }
  /* Errors that are not limit breaches stay catchable. */
  expect_code("string too long",
              "try { 'ab'.repeat(2 ** 29) } catch (e) {} 1", GOLPO_QJS_OK,
              16 << 20, 1000000);
  expect_code("forged overflow",
              "throw new RangeError('Maximum call stack size exceeded')",
              GOLPO_QJS_E_EXCEPTION, 16 << 20, 1000000);
}

/* Local engine patch 0003: a limit that is reached inside the loop of a
 * builtin unwinds cleanly. Every program runs under budgets from 100 us up
 * and in heaps from 1.5 MiB up, so that the fault lands in many places. The
 * leak check of tool/sanitize.sh (GOLPO_QJS_CHECK_LEAKS) runs in each
 * golpo_qjs_sandbox_free. */
static void test_builtin_polls(void) {
  static const char *setup =
      "var S = 'x'.repeat(60000) + '\\u4e00', N = 'x'.repeat(60000);"
      "var A = []; A.length = 4294967295; A[7] = 1;"
      "var D = []; for (let i = 0; i < 9000; i++) D.push('k' + (i * 7919 % 9000));"
      "var T = new Float64Array(30000).map((_, i) => (i * 7919) % 30011);"
      "var B = (1n << 30000n) - 1n, C = (1n << 15000n) - 3n;"
      "var O = {}; for (const k of D) O[k] = [k];"
      "var J = JSON.stringify(O); var M = new Set(D), Q = 1;"
      "for (let i = 0; i < 300; i++) Q = [Q]; function heavy() {} 0;";
  static const char *bodies[] = {
      "A.reverse()", "A.sort()", "A.join('')", "A.indexOf('q')", "[...A]",
      "[A, A].flat()", "A.splice(1, 1)", "A.toSorted()", "A.concat([1])",
      "Array.prototype.fill.call({length: 2 ** 53 - 1}, 0)",
      "Array.from({length: 1e9})", "D.sort()", "D.toSorted()", "D.join(S)",
      "D.sort((a, b) => a < b ? -1 : 1)", "D.includes(N)", "T.sort()",
      "T.toSorted((a, b) => b - a)", "T.join('')", "new Uint8Array(T)",
      "S.toUpperCase()", "S.normalize('NFKD')", "S.split('')",
      "S.replaceAll('x', 'yz')", "S.replace(/x/g, (m) => m + m)",
      "S.padEnd(3e6, N)", "encodeURIComponent(S)", "escape(S)",
      "JSON.stringify(S)", "(S + S + N).charCodeAt(9)", "N.localeCompare(N + 1)",
      "/^(x*)\\1q/.test(N)", "/(x+x+)+y/.test(N)", "S.match(/x/g)",
      "new RegExp('(?<=' + 'a|'.repeat(3000) + 'b)c')",
      "new RegExp('[' + '\\u4e00-\\u4e10z'.repeat(3000) + ']', 'i')",
      "B * B", "(B * B) / C", "B % C", "C ** 40n", "B.toString()",
      "BigInt('9'.repeat(30000))", "BigInt.asUintN(20000, -B)",
      "JSON.parse(J)", "JSON.stringify(O)", "JSON.stringify([Q, Q, Q], null, 10)",
      "JSON.parse('[' + '1,'.repeat(30000) + '1]')", "Object.entries(O)",
      "({...O})", "Object.freeze(O)",
      "new Map(Object.entries(O))", "M.union(new Set(T))",
      "M.isSubsetOf(new Set(D))", "Object.groupBy(D, (k) => k[1])",
      "(0, eval)('1;'.repeat(20000))", "(0, eval)('var a' + D.join(',a'))",
      "new Function('return [' + D.map((k) => `'${k}'`) + ']')",
      "(0, eval)('/*' + N + '*/ `' + N + '`')",
      "Date.parse(N)", "parseFloat('1'.repeat(60000))",
      "String.raw({raw: D}, ...D.slice(0, 50))",
      "Reflect.ownKeys(new Proxy(O, {}))", "heavy.bind(...D.slice(0, 3000))",
      "for (const k in S) Q = k", "Object.fromEntries(new Map())",
  };
  static const char *wrappers[] = {
      "%s; 0", "try { %s } catch (e) {} host.log.info('after'); 0",
      "new Promise(() => { %s }); host.log.info('after'); 0",
      "(async () => { await null; %s })(); 0",
      "var g = async () => { %s; await null; return g(); }; g(); 0",
  };
  char src[1024];
  size_t count = 0;
  for (size_t i = 0; i < sizeof(bodies) / sizeof(bodies[0]); i++) {
    trace(bodies[i]);
    for (int step = 0; step < 14; step++) {
      /* Even steps: a small budget; odd steps: a small heap. */
      uint64_t budget = step % 2 == 0 ? (uint64_t)100 << (step / 2) : 200000;
      size_t heap = step % 2 == 0 ? 32 << 20 : (size_t)(5 + step) << 19;
      const char *w = wrappers[(i + (size_t)step) %
                               (sizeof(wrappers) / sizeof(wrappers[0]))];
      golpo_qjs_sandbox *sb = new_sandbox(heap, 256 << 10, NULL, 60000000);
      if (sb == NULL) continue;
      golpo_qjs_result r;
      CHECK(golpo_qjs_host_define(sb, "log.info", 8, GOLPO_QJS_HOST_NOTIFY) ==
                GOLPO_QJS_OK,
            "define log");
      CHECK(golpo_qjs_host_install(sb, "1.0", 3, &r) == GOLPO_QJS_OK,
            "install");
      golpo_qjs_result_free(&r);
      int32_t code = eval(sb, setup, &r);
      CHECK(code == GOLPO_QJS_OK || code == GOLPO_QJS_E_MEMORY, "setup: %d (%s)",
            code, r.error_message ? r.error_message : "");
      golpo_qjs_result_free(&r);
      if (code == GOLPO_QJS_OK) {
        golpo_qjs_set_cpu_budget(sb, budget);
        snprintf(src, sizeof src, w, bodies[i]);
        code = eval(sb, src, &r);
        golpo_qjs_result_free(&r);
        if (code == GOLPO_QJS_OK) {
          int32_t executed = 0;
          code = golpo_qjs_run_pending_jobs(sb, 200, &executed, &r);
          golpo_qjs_result_free(&r);
        }
        CHECK(code == GOLPO_QJS_OK || code == GOLPO_QJS_E_EXCEPTION ||
                  code == GOLPO_QJS_E_CPU_BUDGET || code == GOLPO_QJS_E_MEMORY ||
                  code == GOLPO_QJS_E_STACK,
              "%s: code %d", src, code);
        if (code >= GOLPO_QJS_E_CPU_BUDGET) {
          count++;
          CHECK(golpo_qjs_sandbox_fault(sb) == code, "%s: fault", src);
        }
      }
      CHECK(golpo_qjs_sandbox_free(sb) == GOLPO_QJS_OK, "free");
    }
  }
  CHECK(count > 200, "only %zu faults inside builtins", count);
}

int main(void) {
  test_lifecycle();
  test_limits();
  test_cancel();
  test_calls_and_jobs();
  test_serializer();
  test_arguments();
  test_host_bridge();
  test_plugin_error();
  test_stack_overflow();
  test_builtin_polls();
  if (failures != 0) {
    fprintf(stderr, "%d check(s) failed\n", failures);
    return 1;
  }
  printf("shim driver: all checks passed\n");
  return 0;
}
