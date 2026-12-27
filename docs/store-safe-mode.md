# The `GOLPO_STORE_SAFE` define

`golpoStoreSafe` is a compile-time constant, defined once in
`packages/golpo_plugin_host/lib/src/policy.dart`:

```dart
const bool golpoStoreSafe = bool.fromEnvironment('GOLPO_STORE_SAFE');
```

It no longer restricts plugins. Both editions install any plugin, from a file,
a link, a repository or a manifest, with the same checks, consent screen,
unverified warning and risk tick (open-store-plugins design D1). The define,
the constant and this page go away with task 4.3 of that change.

Until then every flavoured build passes it, and it must agree with
`GOLPO_FLAVOUR` or the app does not compile (`app/lib/flavour/flavour.dart`):

| Flavour | Flag                                   |
| ------- | -------------------------------------- |
| store   | `--dart-define=GOLPO_STORE_SAFE=true`  |
| open    | `--dart-define=GOLPO_STORE_SAFE=false` |

A build that passes no define is open (`false`). What still reads the constant
is about distribution: the sign-in callback scheme, the app's own update check,
and the About and backup texts.
