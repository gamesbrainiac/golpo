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
