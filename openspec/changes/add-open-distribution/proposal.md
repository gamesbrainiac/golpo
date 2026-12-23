# Proposal

## Why

Golpo ships as two build flavours so the app can follow App Store and Play Store rules in one build and offer link, repository, QR, file and manifest-link plugin installs in the other. The store flavour cannot carry those features, and the code repository is private, so the open flavour needs its own build identity, its own public download channel (an Android APK and an iOS IPA through an AltStore source) and a release pipeline that publishes both safely.

## What Changes

- Tighten bootstrap's build targets so every build names a flavour, and define the `store` and `open` flavours built from one codebase: what differs (store-safe flag, app id and bundle id, display name, icon badge, About text, install source and update information) and what must never differ (sandbox, permissions, consent, the mandatory unverified warning, spending confirmation).
- Publish the open flavour from a separate public releases repository: signed Android APKs on GitHub Releases, an unsigned IPA and an AltStore source (`altstore/source.json`) for iOS, with checksums.
- Add an in-app update check to the open Android flavour that looks at the releases repository at most daily, informs the user and opens the download, never installing silently.
- Add a tag-driven release pipeline on CircleCI: full quality gates and the BDD suite, Conventional Commit changelog, checksums, signed provenance, a plan summary and an owner-triggered publish pipeline (a pipeline parameter plus an approval job, with the signing secrets in a CircleCI context restricted to the owner), atomic publishing and rollback by withdrawal.
- Document the iOS sideloading constraints honestly (periodic refresh, extension limits, entitlements that cannot be granted) and how Golpo degrades.

Out of scope: an own F-Droid repository and official F-Droid inclusion (considered and deferred by the product owner); TestFlight for the open flavour; automated submission to the App Store or Play Store; notarised or enterprise-signed iOS distribution; SideStore support work (not blocked, not tested); Windows, macOS and Linux builds; changes to plugin runtime behaviour, which is defined in `add-plugin-runtime`.

## Capabilities

### New Capabilities
- `build-flavours`: the `store` and `open` flavours, their identity, what may differ and what may not, data separation and CI proof.
- `open-distribution-android`: signed APKs on the public releases repository, signing key custody, versioning, the in-app update check and install guidance.
- `open-distribution-ios`: unsigned IPA, AltStore source and the honest constraints of sideloading.
- `release-pipeline`: the tag-driven, gated, atomic release workflow for both flavours and both platforms.

### Modified Capabilities

None. The manifest-link install itself is added to `plugin-package` and `plugin-management` inside `add-plugin-runtime`.

## Impact

- New: the `release`, `publish`, `withdraw` and `schema-watch` workflows in `.circleci/config.yml`, `tools/release/`, `docs/releasing.md`, `docs/installing-open.md`, `app/android/` flavour and signing configuration, `app/ios/` schemes and configurations, `app/lib/flavour/`, `app/lib/features/updates/`, a JSON schema for the AltStore source under `tools/release/schema/`.
- New external systems: a public GitHub repository for releases (`gamesbrainiac/golpo-releases`), a release signing key held by the product owner, a CircleCI context holding the signing secrets, used only by the owner-triggered publish pipeline.
- Depends on the plugin runtime (`GOLPO_STORE_SAFE`, manifest-link install) and the bootstrap CI and quality gates.
