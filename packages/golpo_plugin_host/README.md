`golpo_plugin_host` is the plugin host of Golpo: it installs plugin packages and will run plugins in an embedded QuickJS sandbox behind a capability-gated host API.
Today it holds the hardened `.golpo` archive reader (`lib/src/install/archive_reader.dart`), which stages a package into a fresh directory under strict layout, path and size rules, and the host limits in `lib/src/policy.dart`.
The QuickJS sources and FFI shim (`native/`, `hook/`), worker isolates, host services, installer, trust and revocation handling arrive in later tasks of the `add-plugin-runtime` change.
Pure domain rules (manifest model, validation, package error codes) stay in `golpo_core`; this package depends on it, never the other way round.

## Native engine and host toolchain

The sandbox engine is quickjs-ng, vendored under `native/quickjs/` (pinned tag, hash and file list in `native/quickjs/VERSION`; update by hand with `tools/quickjs/update.sh <tag>`, never from a build). `hook/build.dart` is a Dart build hook (`hooks`, `code_assets`, `native_toolchain_c`) that compiles it, plus the seed shim `native/golpo_qjs.c`, into a dynamic library `quickjs` bundled as a code asset. `std`, `os` and any file, process or module access are not compiled in.

A C compiler is therefore required to run this package's tests: `dart test` and `flutter test` run the hook first. `native_toolchain_c` finds it by itself: on macOS it uses `clang` from the Xcode command line tools (`xcode-select --install`), on Linux `clang` or `gcc` from `PATH` (or `CC`), and for `flutter build apk` or `flutter build ios` the Android NDK or Xcode selected by Flutter. No extra setup beyond what building the app already needs. The first run compiles about 3 MB of C (a few seconds); later runs reuse the output under `.dart_tool/hooks_runner/`.
