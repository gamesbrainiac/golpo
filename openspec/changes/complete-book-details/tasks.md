# Tasks

## 1. Check the source

- [x] 1.1 Try the source: Audnexus, with ten titles, without an account; write the result into design.md (verify: the result is in design.md; model: opus; depends: none)

## 2. Library and import

- [x] 2.1 Write the feature files for every scenario of this change and add the capability to `tools/trace/in-progress.txt` (verify: `make trace`; model: sonnet; depends: none)
- [x] 2.2 Schema change with migration: the new fields with their origin, and `fillMissingDetails` for all of them (verify: `cd packages/golpo_core && fvm dart test -x fuzz test/library`, with a migration test from the version before; model: opus; depends: 2.1)
- [x] 2.3 Keep narrator, series and ISBN from the tags on import, and read them once for books that are there already (verify: `cd packages/golpo_core && fvm dart test -x fuzz test/library`; model: sonnet; depends: 2.2)

## 3. Finding details

- [x] 3.1 Enrichment fills every missing field from one candidate, sends the ISBN and applies the length rule (verify: `cd packages/golpo_plugin_host && fvm dart test -x fuzz test/enrichment`; model: opus; depends: 2.2)
- [x] 3.2 "Find missing details" for one book, a selection and the library, with progress, stop and going on after a restart (verify: `cd app && fvm flutter test test/features/library test/features/plugins`; model: opus; depends: 3.1)
- [x] 3.3 The details screen shows the new fields and their source, and they can be edited (verify: `cd app && fvm flutter test test/features/library`, goldens looked at; model: sonnet; depends: 2.2)
- [x] 3.4 Removing a plugin keeps its details and offers to remove them too, after D9; unused cover files are deleted (verify: `cd app && fvm flutter test test/features/plugins`; model: sonnet; depends: 3.2)

## 4. Audnexus plugin

- [x] 4.1 `plugins/org.golpo.audnexus` after D6 and D7: lookup, confidence, cache, waiting after a 429, region setting, recorded answers (verify: its `npm test` with conformance; model: opus; depends: 1.1)
- [ ] 4.2 Offer it in the open edition on Android and iOS after D8 (owner, 2026-12-30), and keep it out of the store edition, with a check on the built packages; add the requirement and its scenarios to the spec; update the metadata guide, the docs and the text of the landing page (verify: `make bundle-plugins`; `make flavour-parity`; `make build-check`; the documentation gates; model: opus; depends: 3.2, 4.1)
- [ ] 4.3 Lead: look up a real library on the tablet and the iPhone simulator (verify: a dated note in docs/device-tests.md; model: opus; depends: 4.2)
