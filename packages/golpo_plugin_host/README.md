`golpo_plugin_host` is the plugin host of Golpo: it installs plugin packages and will run plugins in an embedded QuickJS sandbox behind a capability-gated host API.
Today it holds the hardened `.golpo` archive reader (`lib/src/install/archive_reader.dart`), which stages a package into a fresh directory under strict layout, path and size rules, and the host limits in `lib/src/policy.dart`.
The QuickJS sources and FFI shim (`native/`, `hook/`), worker isolates, host services, installer, trust and revocation handling arrive in later tasks of the `add-plugin-runtime` change.
Pure domain rules (manifest model, validation, package error codes) stay in `golpo_core`; this package depends on it, never the other way round.
