# Tasks

## 1. Host

- [x] 1.1 Write a request entry for every request made for a plugin: `host.fetch`, redirect hops, sign-in, covers, samples, and refused requests, with stage and cause, redaction, folding, the separate bound and the guard test over all callers (verify: `cd packages/golpo_plugin_host && fvm dart test -x fuzz test/services test/logging test/security` passes; model: opus; depends: none)
- [x] 1.2 Write request entries for audiobook and text downloads from the Dart, Android and iOS engines, with host, extension and parameter names only (verify: `cd app && fvm flutter test test/features/downloads` passes with the sentinel test extended to request entries; model: opus; depends: 1.1)
- [x] 1.3 Add the detailed log per plugin with its 24 hour end, headers and bounded text bodies, and its exclusions (verify: `cd packages/golpo_plugin_host && fvm dart test -x fuzz test/services test/logging test/security` passes; model: opus; depends: 1.1)

## 2. App

- [x] 2.1 Show, narrow, open, copy and export request entries on the activity log screen, with the switch and its warning (verify: `cd app && fvm flutter test test/features/plugins` passes at 320 points and 200 % text; model: opus; depends: 1.3)

## 3. SDK and documentation

- [ ] 3.1 Record request entries in the mock host and print them for a failed test (verify: `npm --prefix packages/plugin_sdk test` passes; model: sonnet; depends: 1.3)
- [ ] 3.2 Document how to read the request log in the troubleshooting and security guides, the limits page and the plugin skill, with one worked example of a refused host (verify: `make check-docs` passes; model: sonnet; depends: 2.1, 3.1)
