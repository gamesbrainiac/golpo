# Tasks

## 1. Check the source

- [ ] 1.1 With the owner's free Hardcover account and a developer app made by the owner: does it accept both callback addresses, which scopes are needed, and how many of 30 titles have narrator, series, length, description and cover; write the result into design.md (verify: the table is in design.md and names no account data; model: opus; depends: none)

## 2. Library and import

- [ ] 2.1 Write the feature files for every scenario of this change and add the capability to `tools/trace/in-progress.txt` (verify: `make trace`; model: sonnet; depends: none)
- [ ] 2.2 Schema change with migration: the new fields with their origin, and `fillMissingDetails` for all of them (verify: `cd packages/golpo_core && fvm dart test -x fuzz test/library`, with a migration test from the version before; model: opus; depends: 2.1)
- [ ] 2.3 Keep narrator, series and ISBN from the tags on import, and read them once for books that are there already (verify: `cd packages/golpo_core && fvm dart test -x fuzz test/library`; model: sonnet; depends: 2.2)

## 3. Finding details

- [ ] 3.1 Enrichment fills every missing field from one candidate, sends the ISBN and applies the length rule (verify: `cd packages/golpo_plugin_host && fvm dart test -x fuzz test/enrichment`; model: opus; depends: 2.2)
- [ ] 3.2 "Find missing details" for one book, a selection and the library, with progress, stop and going on after a restart (verify: `cd app && fvm flutter test test/features/library test/features/plugins`; model: opus; depends: 3.1)
- [ ] 3.3 The details screen shows the new fields and their source, and they can be edited (verify: `cd app && fvm flutter test test/features/library`, goldens looked at; model: sonnet; depends: 2.2)

## 4. Hardcover plugin

- [ ] 4.1 `plugins/org.golpo.hardcover`: sign-in, lookup by ISBN and by title, confidence, cache, recorded answers without account data (verify: its `npm test` with conformance; model: opus; depends: 1.1)
- [ ] 4.2 Offer it in both editions like the other plugins, and update the metadata guide, the docs and the landing page picture (verify: `make bundle-plugins`; the documentation gates; model: sonnet; depends: 3.2, 4.1)
- [ ] 4.3 Lead: look up a real library on the tablet and the iPhone simulator, with the owner's account (verify: a dated note in docs/device-tests.md; model: opus; depends: 4.2)
