# Third-party native code

Native code that ships inside the app binary. Nothing here is downloaded at run time (plugins are JavaScript only).

| Component | Version | Licence | Where | How it is built |
| --- | --- | --- | --- | --- |
| quickjs-ng (JavaScript engine for the plugin sandbox) | v0.18.0, commit `d7215b0ad3fc2c562e8317fd9bca058fd4863804`, release archive SHA-256 `6c05066a6b62b483e2ba0f83d7a16688c6958182b214bfd693529434cef84a9e` | MIT (copy in `packages/golpo_plugin_host/native/quickjs/LICENSE`) | `packages/golpo_plugin_host/native/quickjs/` (amalgamated `quickjs-amalgam.c` and `quickjs.h`, unmodified) | `packages/golpo_plugin_host/hook/build.dart`, Dart native assets, per target (Android arm64-v8a, armeabi-v7a, x86_64; iOS device and simulator; macOS and Linux hosts) |

Details (files kept, defines, patches: none) are in `packages/golpo_plugin_host/native/quickjs/VERSION`. Updating: `tools/quickjs/update.sh <tag>`, then review the diff, update `VERSION` and this table. The MIT licence text must be shown in the app's open-source licences screen when one exists.
