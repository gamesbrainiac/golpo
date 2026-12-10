# Third-party native code

Native code that ships inside the app binary. Nothing here is downloaded at run time (plugins are JavaScript only).

| Component | Version | Licence | Where | How it is built |
| --- | --- | --- | --- | --- |
| quickjs-ng (JavaScript engine for the plugin sandbox) | v0.18.0, commit `d7215b0ad3fc2c562e8317fd9bca058fd4863804`, release archive SHA-256 `6c05066a6b62b483e2ba0f83d7a16688c6958182b214bfd693529434cef84a9e` | MIT (copy in `packages/golpo_plugin_host/native/quickjs/LICENSE`) | `packages/golpo_plugin_host/native/quickjs/` (amalgamated `quickjs-amalgam.c` and `quickjs.h`, with one local patch, see below) | `packages/golpo_plugin_host/hook/build.dart`, Dart native assets, per target (Android arm64-v8a, armeabi-v7a, x86_64; iOS device and simulator; macOS and Linux hosts) |

Details (files kept, defines, patches) are in `packages/golpo_plugin_host/native/quickjs/VERSION`. Updating: `tools/quickjs/update.sh <tag>` (it re-applies the local patches and stops if one no longer applies), then review the diff, update `VERSION` and this table.

Local patches (in `tools/quickjs/patches/`, applied in file-name order):

| Patch | What and why | How it is guarded |
| --- | --- | --- |
| `0001-uncatchable-stack-overflow.patch` | Adds `JS_SetStackOverflowHandler`; the engine's stack-overflow error (including the regexp parser's depth limit) becomes uncatchable, the shim is told the moment it is raised, and interrupt polls repeat once tripped. Upstream raises a catchable `RangeError`, so a plugin could catch a stack overflow and carry on, against the plugin-sandbox spec ("Memory limit": exceeding the stack limit aborts the call with `memory-limit`). Found by PLG-213. | `packages/golpo_plugin_host/test/native/stack_overflow_test.dart` (every overflow shape, plus `git apply --check --reverse` of the patch); the shim calls `JS_SetStackOverflowHandler`, so it does not build without the patch. On upgrade: if the patch fails to apply, port its hunks by hand (the declaration in `quickjs.h` and in the amalgam's copy, the `JSRuntime` fields and setter, `JS_ThrowStackOverflow`, `__js_poll_interrupts`, `js_compile_regexp`), regenerate the patch with `git diff`, and rerun the test. | The MIT licence text must be shown in the app's open-source licences screen when one exists.

## The plugin SDK's WebAssembly engine (task REF-111)

The SDK's local harness (`packages/plugin_sdk`) runs plugins in the app's own
engine: `packages/plugin_sdk/engine/golpo_qjs.wasm` is the shim
(`native/golpo_qjs.c`) and the vendored, patched quickjs-ng above, compiled
to WebAssembly together with a small glue file
(`packages/plugin_sdk/engine/src/golpo_qjs_wasm.c`: the engine version
string, malloc/free and the record layout; it touches no sandbox). It ships
to plugin authors, not in the app.

| Item | Value |
| --- | --- |
| Toolchain | Emscripten 7.0.4, container `docker.io/emscripten/emsdk:7.0.4@sha256:b464d7ebaa6bd9998343abb6d79151d7c4ad3ed652113dccb3d4bd33fe2b8f8d` (multi-arch index; podman), compile with `--network=none` |
| Build | `cd packages/plugin_sdk && npm run build:engine` (`scripts/build-engine.sh`); flags and their reasons are listed in the script and recorded in `engine/provenance.json` |
| Engine content | the same sources and patches as the app (the script refuses to build when `git apply --check --reverse` of a patch fails); `QJS_BUILD_LIBC` undefined; no Emscripten file system (`-sFILESYSTEM=0`), standalone module with no JavaScript glue, no network, environment, threads or dynamic linking; fixed linear memory sized from `pluginHeapLimitBytes` (no growth) |
| Imports | five WASI functions only (`clock_time_get`, `environ_get`, `environ_sizes_get`, `fd_write`, `fd_close`); the loader refuses any other and gives an empty environment and no file descriptors |
| Shim change for it | one `#elif defined(__EMSCRIPTEN__)` branch in `thread_stack_low` (and its include): the stack limit is clamped to the WebAssembly shadow stack exactly as to a native thread's stack. Native builds are unchanged |
| Reproducible | yes: two builds from the same sources and image give byte-identical output (checked when introduced) |
| Staleness | `npm run check:engine` (part of `npm run check`, so of `make check`) fails when any recorded input changed (shim, header, amalgam, `quickjs.h`, `VERSION`, patches, glue, build script), when the heap or stack limit in `policy/limits.json` changed, when the wasm's SHA-256 differs from the record, or when `src/harness/engine-constants.g.js` (shim API version, engine version, every `GOLPO_QJS_*` constant) differs from the headers. It needs no compiler. The fix is always a rebuild and commit |
| Version check | at load the harness compares the engine's `golpo_qjs_api_version()` and quickjs-ng version with the generated constants and refuses a mismatch |

Why the binary is committed: plugin authors must not need a C or Emscripten
toolchain (design D1 rejects per-platform native builds), the SDK must work
offline after install, and building on install would make every author's
engine a different, unverified artefact. Committing one reproducible binary
with its provenance, and failing the gate whenever it no longer matches its
sources, keeps "works in the harness" equal to "works in the app".

Known differences from the app's native engine, none of which changes a rule
of the sandbox: the engine is 32-bit (pointers and values take less heap
than on 64-bit devices, as on the app's armeabi-v7a build), the CPU budget
is measured with the thread CPU clock where Node has one (Node 23.9 and
later) and with the monotonic clock otherwise (the shim's documented
fallback), and `Date` has no local time zone (UTC).
