# Third-party native code

Native code that ships inside the app binary. Nothing here is downloaded at run time (plugins are JavaScript only).

| Component | Version | Licence | Where | How it is built |
| --- | --- | --- | --- | --- |
| quickjs-ng (JavaScript engine for the plugin sandbox) | v0.18.0, commit `d7215b0ad3fc2c562e8317fd9bca058fd4863804`, release archive SHA-256 `6c05066a6b62b483e2ba0f83d7a16688c6958182b214bfd693529434cef84a9e` | MIT (copy in `packages/golpo_plugin_host/native/quickjs/LICENSE`) | `packages/golpo_plugin_host/native/quickjs/` (amalgamated `quickjs-amalgam.c` and `quickjs.h`, with the local patches listed below) | `packages/golpo_plugin_host/hook/build.dart`, Dart native assets, per target (Android arm64-v8a, armeabi-v7a, x86_64; iOS device and simulator; macOS and Linux hosts) |
| TinyASR (speech recogniser for the maps between audio and text, change follow-the-audio) | commit `82df8aaa266baacd80f54f80459028dd24e55b31`, SHA-256 of every file in `packages/golpo_speech/native/tinyasr/SHA256SUMS` | Apache-2.0 (copy in `packages/golpo_speech/native/tinyasr/LICENSE`); GPL before commit `ded454fb88` | `packages/golpo_speech/native/tinyasr/` (Rust, unchanged), behind the C interface `native/golpo_speech.h` (`native/shim/lib.rs`) | `packages/golpo_speech/hook/build.dart`, Dart native assets, with the pinned Rust of `tools/container/install-rust.sh` (Android arm64-v8a; iOS device and arm64 simulator; Apple silicon and Intel Linux hosts; nothing for other targets) |
| Rust's standard library (parts of it, inside the TinyASR library) | `RUST_VERSION` in `tools/versions.env` | MIT or Apache-2.0 | not in the repository; comes with the compiler, SHA-256 in `tools/container/checksums.txt` | linked by the same hook |

TinyASR: details are in `packages/golpo_speech/native/tinyasr/VERSION`. Updating: `packages/golpo_speech/tool/update_tinyasr.sh <commit>`, read the whole difference (it is native code that runs in the app and reads a downloaded file), update `VERSION` and this table, then run the tests with the speech data on the Mac. `packages/golpo_speech/tool/check_exports.sh <library>` checks a built library: only the functions of the header, no network, no path of the computer that built it. Of the functions for which Apple wants a reason it uses only `fstat`, on files in the app's own folder, which the privacy manifest already names (C617.1). A new Rust: change `RUST_VERSION` and the rows in `tools/container/checksums.txt`, then `make setup`.

QuickJS: details (files kept, defines, patches) are in `packages/golpo_plugin_host/native/quickjs/VERSION`. Updating: `tools/quickjs/update.sh <tag>` (it re-applies the local patches and stops if one no longer applies), then review the diff, update `VERSION` and this table.

Local patches (in `tools/quickjs/patches/`, applied in file-name order):

| Patch | What and why | How it is guarded |
| --- | --- | --- |
| `0001-uncatchable-stack-overflow.patch` | Adds `JS_SetStackOverflowHandler`; the engine's stack-overflow error (including the regexp parser's depth limit) becomes uncatchable, the shim is told the moment it is raised, and interrupt polls repeat once tripped. Upstream raises a catchable `RangeError`, so a plugin could catch a stack overflow and carry on, against the plugin-sandbox spec ("Memory limit": exceeding the stack limit aborts the call with `memory-limit`). Found by PLG-213. | `packages/golpo_plugin_host/test/native/stack_overflow_test.dart` (every overflow shape, plus `tools/quickjs/check-patches.sh`); the shim calls `JS_SetStackOverflowHandler`, so it does not build without the patch. On upgrade: if the patch fails to apply, port its hunks by hand (the declaration in `quickjs.h` and in the amalgam's copy, the `JSRuntime` fields and setter, `JS_ThrowStackOverflow`, `__js_poll_interrupts`, `js_compile_regexp`), regenerate the patch with `git diff`, and rerun the test. | The MIT licence text must be shown in the app's open-source licences screen when one exists.
| `0002-oom-shape-gc-list.patch` | In `resize_properties`, the branch that only resizes a shape's properties took the shape off the garbage collector's list and then called `js_realloc`, which raises the out-of-memory error (an object, so the collector can run) before it returns; the collector followed stale pointers and the process died with a segmentation fault when a plugin filled the heap with the properties of one object. The patch relinks the shape before the error is raised. The patch header holds the audit of every place that takes an object, shape or list node off a list before something that can allocate or throw (only this one was unsafe) and a neutral description of the defect. Found by the shim fuzz test (PLG-215), fixed by task 1.25. | `packages/golpo_plugin_host/test/native/oom_shape_test.dart` (a child process fills heaps of 1 to 8 MiB with three programs and every run must end in the memory fault; plus `tools/quickjs/check-patches.sh`); the SDK's WebAssembly engine is rebuilt from the same patched source (`packages/plugin_sdk/engine/provenance.json`, `npm run check:engine`). On upgrade: if the patch fails to apply, check whether upstream fixed `resize_properties`; if not, port the hunk, regenerate the patch with `git diff` and rerun the test. |
| `0003-poll-in-long-builtins.patch` | quickjs-ng asks its interrupt handler between bytecode instructions, not inside most native loops, so one call (`[].reverse.call({length: 2 ** 53 - 1})`, a sort without a comparator, `BigInt.prototype.toString`, a regexp with a long lookbehind) ran past the CPU budget and a cancellation, for minutes or for ever, and nothing can stop an isolate that is stuck in compiled code. The patch counts the work of those loops and polls in them (`js_count_work`, `js_poll_work`, `js_poll_char`), and asks again when a call of a native function returns or a catch block is entered, so that a builtin that swallows the error (a promise executor) does not let the plugin continue. The header lists where, why the exception paths are safe and which leaks on those paths it fixes. Task 1.28. | `packages/golpo_plugin_host/test/native/builtin_sweep_test.dart` (several hundred builtins with hostile input in child processes, each within 250 ms of CPU time of its budget or of a cancellation, and `tools/quickjs/check-patches.sh`); `tool/sanitize.sh`; the shim fuzz test. On upgrade: the patch is large, so expect to port some hunks by hand; then run the sweep in its `full` mode (`builtin_sweep_child.dart`) and add cases for new builtins. |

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
| Engine content | the same sources and patches as the app (the script refuses to build when `tools/quickjs/check-patches.sh` finds a patch that is not applied); `QJS_BUILD_LIBC` undefined; no Emscripten file system (`-sFILESYSTEM=0`), standalone module with no JavaScript glue, no network, environment, threads or dynamic linking; fixed linear memory sized from `pluginHeapLimitBytes` (no growth) |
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

## Plugin sign-in (add-plugin-runtime design D7, PLG-408)

Flutter packages with native code added for `host.auth.openSignIn` (app `app/lib/features/plugins/sign_in/`). Pinned exactly in `app/pubspec.yaml`; every release was at least 14 days old when added (2026-12-10). Reviewed for: maintenance (releases in 2026), licence (all permissive, compatible with distribution in both flavours), what the native side does, and what it registers.

| Package | Version (published) | Licence | Native code | Review notes |
| --- | --- | --- | --- | --- |
| `webview_flutter` | 4.14.1 (2026-07-07) | BSD-3-Clause (Flutter authors) | none (Dart front) | First-party. The sheet never calls `addJavaScriptChannel`, `runJavaScript*`, `setOnConsoleMessage` (it injects a user script on iOS), `loadHtmlString` or a dialog/download hook (`app/test/features/plugins/sign_in/sign_in_source_test.dart` checks `app/lib`). |
| `webview_flutter_android` | 4.14.1 (2026-08-28) | BSD-3-Clause | Kotlin/Java over `android.webkit.WebView`; `androidx.webkit` 1.15.0 | One process-wide cookie store and data directory (no per-view profile in this API): the app has no other WebView and wipes it before and after each sheet (`SignInStore.kt`). |
| `webview_flutter_wkwebview` | 3.27.2 (2026-10-20) | BSD-3-Clause | Swift over `WKWebView` | Uses `WKWebsiteDataStore.default()`; the package offers no non-persistent store, so the app wipes every data type of the default store before and after each sheet (`AppDelegate.swift`). Pop-ups load in the same view through the navigation delegate. |
| `flutter_web_auth_2` | 6.1.0 (2026-11-22) | MIT | Swift (`ASWebAuthenticationSession`, `prefersEphemeralWebBrowserSession`); Kotlin (Auth Tab, else Custom Tab via `androidx.browser` 1.10.0; `CallbackActivity`) | The app registers `CallbackActivity` for its flavour's scheme with host `callback` only. The 5.x line does not build against `material_ui`. `CallbackActivity` hands any URL of the scheme to a waiting call; the host service then accepts only the exact address of the plugin that opened the sheet. No programmatic cancel of the iOS sheet (see the sign-in doc). |
| `flutter_web_auth_2_platform_interface` | 6.0.0 (2026-11-19) | MIT | none | Direct dependency only for `clearAllDanglingCalls` (ends a waiting Android session when the host cancels). |
| `url_launcher` / `url_launcher_android` / `url_launcher_ios` | 6.3.3 / 6.3.35 (2026-11-17) / 6.4.2 (2026-08-28) | BSD-3-Clause | Kotlin / Swift | Transitive (flutter_web_auth_2); the app never calls it. |
| `flutter_web_auth_2_desktop_webview`, `desktop_webview_window`, `window_to_front` | 6.0.1 / 0.4.3 (Apache-2.0) / 1.0.0 (MIT) | as listed | desktop only | Transitive; no Android or iOS code is built. |

The app's own native code for sign-in is the `me.nafiulis.golpo/sign_in_store` channel (`wipe`, `cookies`) in `app/ios/Runner/AppDelegate.swift` and `app/android/app/src/main/kotlin/me/nafiulis/golpo/SignInStore.kt`.
