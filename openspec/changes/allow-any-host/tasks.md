# Tasks

## 1. Any-website access

- [x] 1.1 Write the feature files for every scenario of this change, with failing steps (verify: `make trace` lists the change's capabilities as covered; the new scenarios fail before 1.2; model: sonnet; depends: none)
- [x] 1.2 Core and plugin host: the any-host pattern and its name rules, `parse` strict by default, API 1.3 and the version gate, the development-host rule, the narrowed list of a secret link, the permission difference, the sample download, and the shared vectors (verify: `fvm dart test packages/golpo_core/test/plugins packages/golpo_core/test/downloads packages/golpo_plugin_host/test`; model: opus; depends: 1.1)
- [x] 1.3 Android and iOS transfer engines: the any-host pattern, the development-host rule and the shared transfer vectors (verify: the Gradle unit tests and `make test-ios-rules`; model: opus; depends: 1.2)
- [x] 1.4 App screens: consent, update and detail texts, the search sources line, and samples through the host (verify: `cd app && fvm flutter test test/features/plugins test/features/book_detail test/bdd`; model: sonnet; depends: 1.2)
- [x] 1.5 SDK: validation, API 1.3 types, mock host, vetted live transport and the regenerated limits (verify: `npm --prefix packages/plugin_sdk test`; model: sonnet; depends: 1.2)
- [x] 1.6 Documentation: manifest and network pages, security, limits, errors, API history, publishing advice, the skill and its copies, and `docs/downloads.md` (verify: the documentation gates of `make check`; model: sonnet; depends: 1.5)

## 2. The user's choice

- [x] 2.1 The switch "Allow any website" on a plugin's page with its warning, the stored choice and the one effective list, with scenarios, goldens and the user and author guides (design D12; tag security) (verify: `cd app && fvm flutter test test/features/plugins test/bdd`, `fvm dart test packages/golpo_plugin_host/test`; model: opus; depends: 1.6)
