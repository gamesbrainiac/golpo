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
