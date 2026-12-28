# Design

## Context

See proposal.md for motivation. `add-plugin-runtime` defines the install paths (D14, D15), which both editions have. This change adds the build identity around the one flavour constant, the public download channels and the commands that produce and publish the artefacts. Facts fixed by the product owner: two flavours from one codebase; the open flavour has its own app id and name suffix; Android APKs on GitHub Releases, iOS IPA through an AltStore source; the code repository is private so a separate public repository serves binaries and the source.

## Goals / Non-Goals

Goals: one build matrix with provable separation; a release a human can approve and withdraw; no secret in code or logs; honest iOS constraints.

Non-goals: an own F-Droid repository and official F-Droid inclusion (considered and deferred by the owner, not in scope); TestFlight for the open flavour; automatic store submission; SideStore testing.

## Decisions

### D1. Flavours: Flutter `--flavor` plus `--dart-define`
Every build uses `--flavor store|open` and defines `GOLPO_FLAVOUR` (`app/lib/flavour/flavour.dart` reads it with `String.fromEnvironment` into a constant, and asserts that it agrees with `GOLPO_RELEASES_REPO`; the first version also had a second define, `GOLPO_STORE_SAFE`, which `open-store-plugins` removed on 2026-12-27). A `make build-<platform>-<flavour>` target wraps the flags so nobody types them; a build without a flavour fails. `GOLPO_RELEASES_REPO` (owner/name) is defined only for the open flavour and is absent from store builds. Alternatives: separate Dart entrypoints per flavour (`main_open.dart`) — rejected as a second place for drift; a runtime setting — rejected, store review needs the code absent, not hidden. `make build-<platform>-<flavour>` replaces bootstrap-foundation's unflavoured `build-android` and `build-ios` targets, and bootstrap's build check builds `store`. Flags are written `--dart-define=NAME=value`.

### D2. Android identity and signing
`app/android/app/build.gradle.kts` defines `productFlavors { store, open }`; `open` sets `applicationIdSuffix = ".open"`, a `resValue` app name `Golpo Open` and a distinct icon source set (`src/open/res/`). The Gradle release type is signed with the debug key as a placeholder, because the Flutter tool fails when no signed APK is produced; the real signature is applied afterwards. Release APKs are built with the pinned toolchain, zip-aligned, and re-signed with `apksigner` (v2/v3 scheme) in the publish run that only the owner starts, so the signing key never enters the build step. The universal APK and each per-ABI APK are separate builds (`flutter build apk --release --target-platform android-<abi>`), never `--split-per-abi`, because Flutter's split mode adds an ABI offset to the version code and would break the one-code rule. Version code rule: `major*1_000_000 + minor*10_000 + patch*100 + rc`, where `rc` is 99 for a stable tag and `n` (1 to 98) for `-rc.n`, so a release candidate always sorts below its stable release; the same code goes to all four APKs of both flavours, computed by `tools/release/version.mjs` and passed as `--build-number`. A new code must exceed the highest code ever released, withdrawn versions included, read from the `checksums/` ledger in the releases repository (a ledger entry is never deleted), because Android refuses downgrades. While the major version is 0 a breaking change needs a minor bump.
### D3. iOS schemes and the unsigned IPA
`app/ios` gets Xcode configurations `Debug-store`, `Release-store`, `Debug-open`, `Release-open` and two schemes. Bundle ids: base id for store, base id plus `.open` for open; the Live Activity extension has the matching `.open.LiveActivity` id. The IPA is produced on a Mac with `flutter build ios --flavor open --release --no-codesign` and packaged by `tools/release/make-ipa.sh` (copy `Runner.app` into `Payload/`, zip, check no `embedded.mobileprovision` and no `_CodeSignature` of a real identity). AltStore re-signs it with the user's Apple ID. The extension is optional at runtime: the app checks ActivityKit availability and an extension presence flag through a method channel and falls back to in-app progress plus notifications. Alternatives: ad-hoc signed IPA with our own certificate (needs a paid account and breaks the "owner-free" install); `flutter build ipa` for the open IPA (requires signing; the store archive is built with `flutter build ipa --flavor store --no-codesign` only as a compile proof). The minimum iOS version is 16.1. The extension-absent journey runs on a simulator build with the extension target removed, because a device IPA cannot run in the simulator. Entitlements are audited from the entitlement files, since an unsigned build embeds none. Before a push, `make build-check` builds iOS only when an iOS-relevant path changed.

### D4. Public releases repository layout
Repository `gamesbrainiac/golpo-releases` (owner decision; public, fixed because the AltStore source address cannot change once users subscribe; still read from one configuration constant): GitHub Releases (one per version, tag `v<version>`, assets `golpo-open-<version>-<abi>.apk`, `golpo-open-<version>.ipa`, `SHA256SUMS`, `SHA256SUMS.sig`, `provenance.json`, `provenance.json.sig`, `golpo-release.pub`); `altstore/source.json` on the default branch served at its raw or Pages address; `checksums/` holding the human-readable history of `SHA256SUMS` per version; `README.md` with install guides. Only the publish and withdrawal runs write to it, through a repository-scoped token. Source address stability matters because users subscribe to it; it is never renamed. `checksums/<version>/` is also the version-code ledger and is never deleted. Release candidates are GitHub pre-releases only and are never written to `altstore/source.json`.

### D5. Signing key custody and provenance
The Android release key and the checksum/provenance signing key are owner-held. They are on no hosted service: `make release-publish` and `make release-withdraw`, which only the owner runs, read them at that moment from a file or variable the owner names. They are kept (owner decision of 2026-12-26) in an encrypted file on the owner's Mac plus an offline encrypted backup, procedure in `docs/releasing.md`. Residual risk, documented plainly: whoever controls the owner's unlocked Mac during a publish run could read the key, so the secrets-policy test and the push report flag any other script or workflow that names it, and the published certificate fingerprint (`tools/release/signing-fingerprint.txt`) makes a rogue key detectable. Provenance is a JSON statement written by `tools/release/provenance.mjs` (commit, tag, release run id, the toolchain versions with the hashes of the pin files, asset hashes) signed with an ed25519 key in the same run. The signatures are SSH signatures (`ssh-keygen -Y verify`), because that tool is on every Mac and nearly every Linux, while the `openssl` of macOS cannot check ed25519 and minisign is on neither; the signed namespace names product, tag and file. No hosted build attestations are used (owner decision of 2026-12-23). A release ships SHA-256 checksums and owner-key signatures only. The publish run keeps a seam for a hosted attestation added later: `tools/release/attest.mjs` exports `attest(assets)`, which returns no records in v1, and is called after signing and before the draft release is published, so a provider can be added by implementing that function without changing the shape of the run. Loss of the Android key means existing installs cannot be updated in place; mitigation is the backup and a documented key-loss path that announces a new application id.
### D6. Shape of a release
Releases are built on the owner's Mac (owner decision of 2026-12-26); the test suites run there too, because no torrent or debrid test may run on a hosted service. Two commands on the Mac, no hosted workflow:

1. `make release-prepare TAG=<tag>`, run by the lead or the owner, reads no secret and publishes nothing. `verify`: tag shape, tag on the default branch, version match, full `make check`, `make flavour-parity`, coverage, audit, guard, no deferred scenario. `build`: store AAB, open APKs with the placeholder signature, unsigned store archive, open IPA. `notes`: the notes file (the lead's plain-language list, approved by the owner) is checked with `tools/release/release-notes.mjs`; a missing, unapproved or changed file stops the run (owner decision of 2026-12-27: the list of changes is drafted by `make release-notes-draft`, rewritten by the lead, read and approved by the owner, never generated and published unread). `plan`: plan summary with the hashes of the unsigned outputs, source preview and schema validation. `DRY_RUN=1` does the same on a branch without a tag.
2. `make release-publish TAG=<tag>`, run only by the owner after reading the plan. It refuses another GitHub account, a missing or changed plan and a run without the tag typed on a terminal, all before it reads a secret. Then it signs the APKs, computes `SHA256SUMS` over the signed assets, signs checksums and provenance, creates the draft release, uploads, verifies, publishes and commits `source.json` last (stable releases only), with compensating steps.

Withdrawal is `make release-withdraw TAG=<tag>`, run only by the owner with the same refusals. Release flow: `make release-bump VERSION=x`, commit, push with the owner's word, tag, prepare, publish.

Alternative kept open for the owner: the `build` step as an owner-started GitHub Actions run, which holds no secret and whose outputs the owner downloads, checks and signs on the Mac. It needs a guard change and a hosted macOS build, and gives a build made on a machine nobody works on.
Release notes (owner decision of 2026-12-27, replaces a generated changelog): `make release-notes-draft` (`tools/release/release-notes.mjs`, no dependency) reads `git log` since the last stable tag with argument lists only (no shell), treats every message as untrusted text and writes a draft whose first line says `status=draft`. A message outside the Conventional Commit convention goes to "other"; nothing fails the release. The lead rewrites the draft in plain language; the owner reads it and runs `make release-notes-approve FILE=<file>` by hand: it needs a terminal for input and output and the typed word `approve`, then replaces the first line with `status=approved sha256=<hash of everything after that line>`. `make release-prepare` calls the same check and refuses a missing file, a draft, and a file whose text no longer matches the hash. Nothing else calls the approval, a test scans for that, and the hash is the only seal (no key): it shows a change after approval, not who made it.

### D7. Atomicity
GitHub offers no multi-object transaction, so publish is ordered: draft release, upload, verify hashes, publish, commit `source.json` last (one commit that adds one entry), with compensation: if the source commit fails the release returns to draft; if any earlier step fails the draft is deleted. Because the source commit is last, a source entry never points at a missing IPA.

### D8. In-app updater (open Android)
`app/lib/features/updates/`: `UpdateChecker` calls `GET /repos/<owner>/<repo>/releases/latest` (already excludes drafts and pre-releases) with `If-None-Match`, compares semantic versions, stores the last check time and ETag in settings, throttles to 24 hours, and exposes a state to a banner and the About page. The Download action opens the asset URL for the device's primary ABI (falling back to universal) with the system URL launcher; the platform installer confirms. It is in the open flavour only (guarded by the constant, covered by the guard test). On iOS the same page shows "Updates arrive through AltStore" and makes no request. No token is stored; the privacy note says GitHub sees the device IP. Alternatives: in-app APK download and `PackageInstaller` (needs the install-packages permission and bigger review surface; rejected); polling `source.json` (works but duplicates releases; rejected).

### D9. Flavour separation proof
`tools/release/guard/` scans artefacts: Dart symbol and string tables of the AOT snapshot (`strings`/`nm` on `libapp.so` and the iOS framework) for a fixed list of open-only markers, and the APK/IPA for the releases-repository and source address strings. Store must contain none of the open-only markers and open must contain all of them; both must contain the install routes and the unverified warning (`open-store-plugins` D7). The marker list lives in one file next to the test and is itself covered by the test (a marker absent from the open build fails).

### D10. Data separation and migration
Distinct application ids already give distinct sandboxes and keystores. Library backup is a user-visible export (zip with JSON and covers, no secrets) owned by the library capability; this change only requires it works across flavours and adds a test that restores a store backup in the open build.

### D11. Rejected: TestFlight for the open flavour
TestFlight builds go through Apple review and TestFlight rules, which is the store policy the open flavour exists to avoid; also builds expire after 90 days and need an Apple-approved external group. Rejected.

### D12. AltStore PAL later, with the store edition (owner decision of 2026-12-28)

AltStore Classic comes first (D3, D4). AltStore PAL is a later step, started only after the first AltStore Classic release. Read on 2026-12-28 at AltStore's and Apple's pages:

- PAL installs like a normal app, without a computer and without the 7-day refresh, in the EU, Japan and Brazil. It needs the paid Apple developer account, registration with AltStore in App Store Connect, Apple's notarization of every version, and a public host for the package Apple returns.
- It carries the STORE edition, signed by the owner, not the open edition's unsigned IPA: it goes through Apple, and the store edition is the one made for that. The first-party plugins in it are signed with the owner's real key.
- Apple's guideline 2.5.2 (no downloaded code that changes the app) and 4.7 (plugins under conditions) carry Apple's mark for notarization; 5.2.2 and 5.2.3 (third-party services, downloading media) do not. So approval is not certain.
- NOT confirmed: whether PAL can use the same App Store Connect record and bundle id as the TestFlight builds, and whether any Apple fee applies to a free app that sells nothing (Apple names 5 % of digital sales). Task 6.1 answers both before anything is built.

Only the owner signs, submits, accepts terms and publishes. No tool submits anything to Apple or AltStore.

## Risks / Trade-offs

- [Signing key loss] → offline encrypted backup, two custodians' copy optional, documented key-loss procedure; consequence stated in the install guide.
- [Signing key leak] → the key is on no hosted service and is read only by the publish run the owner starts, masked logs, certificate fingerprint published so a rogue key is detectable, rotation procedure.
- [AltStore source format changes] → pin a JSON schema in `tools/release/schema/altstore-source.schema.json`, validate in every release and warn there when AltStore's published format notes differ from the pinned copy.
- [Apple policy or tooling changes make sideloading harder] → documented as a risk; IPA stays standard so any tool can sign it; no feature depends on AltStore specifically.
- [GitHub rate limits or outage break update checks] → ETag, daily throttle, silent failure with manual retry.
- [Non-atomic publication] → draft-first order and compensating steps (D7), tested with fault injection in `@tooling` scenarios.
- [Version code collisions between flavours] → one rule, one script, tested.
- [Public repository leaks private information] → no source maps or debug symbols are uploaded with a release. The code repository has been public since 2026-12-25, so there is no private repository name left for the guard to look for.

## Migration Plan

New channels; no data migration. Rollout: create the public repository and the keys (owner), do a dry run on an `-rc` tag, publish `v0.1.0-rc.1` as a pre-release, then the first stable. Rollback: withdraw the release (spec: release-pipeline).

## Open Questions

- Whether per-ABI split APKs should be dropped later if updaters cope with one universal APK.
