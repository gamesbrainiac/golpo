# App Store-safe mode: the `GOLPO_STORE_SAFE` define

App Store-safe mode (add-plugin-runtime design D10) is a compile-time
constant, `golpoStoreSafe`, defined once in
`packages/golpo_plugin_host/lib/src/policy.dart`:

```dart
const bool golpoStoreSafe = bool.fromEnvironment('GOLPO_STORE_SAFE');
```

No other file reads the environment. Everything else asks `golpoStoreSafe`,
`resolveStoreSafe` or `isInstallSourceAllowed`.

## What add-open-distribution's flavours must pass

Every flavoured build passes exactly this define, spelled `GOLPO_STORE_SAFE`:

| Flavour | Flag                                   |
| ------- | -------------------------------------- |
| store   | `--dart-define=GOLPO_STORE_SAFE=true`  |
| open    | `--dart-define=GOLPO_STORE_SAFE=false` |

(add-open-distribution design D1 and task 1.2: `app/lib/flavour/flavour.dart`
uses `golpoStoreSafe` itself, never a second read of the define, and a build
whose `GOLPO_FLAVOUR` disagrees with it does not compile; its
`make build-<platform>-<flavour>` targets always pass both.)

A build that passes no define is open (`false`). That is the default
`dart test` and `flutter test` use, so ordinary tests exercise the open
paths. The failure to guard against is a store build that forgot the define;
add-open-distribution covers it with the flavour-agreement assertion, the
build targets that refuse an unflavoured build, and its guard on built
artefacts. The define name is checked by
`packages/golpo_plugin_host/test/install/safe_mode_test.dart`, which fails if
this file, policy.dart or add-open-distribution's design name a different
define.

## What it gates

- `isInstallSourceAllowed(kind)`: only `InstallSourceKind.bundled`; one
  exhaustive switch, so a new source kind does not compile until decided.
- `PluginInstaller.install` refuses any other source with `SourceNotAllowed`
  before opening it or staging anything, and refuses any package that is not
  first-party (`isTrustAllowed`).
- A caller can only tighten: `PluginInstaller(storeSafe: false)` and
  `isTrustAllowed(storeSafe: false)` stay in safe mode in a store build.

- `LinkUpdateChecker` (`checkAll`, `check`, `applyUpdate`) and
  `RepositoryResolver.latestReleaseIfChanged` start with
  `if (golpoStoreSafe)`: a store build contacts no update source, and the
  rest compiles out (task 5.20; guarded in `safe_mode_test.dart`).

Later tasks (update checks, fetchers, unpacked adapter, share-to-app and
screens) are listed in `lib/src/install/store_policy.dart`.

## Running the tests in safe mode

```
cd packages/golpo_plugin_host
fvm dart test -DGOLPO_STORE_SAFE=true test/install/safe_mode_test.dart
```

`tools/test.sh` (and so `make check`) runs this after the normal package run.
Widget tests in `app/` use `--dart-define=GOLPO_STORE_SAFE=true`.
