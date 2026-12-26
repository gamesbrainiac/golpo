# tools/audit

`make audit` runs both audits below (always both; it fails when either fails). It is not part of `make check`.

- `licence-audit.mjs` (offline, deterministic): every dependency's licence against `allowed-licences.txt`.
  Sources: `pubspec.lock` plus the licence files in the pub cache; every `package-lock.json` (runtime or
  development by its `dev` flag; `node_modules` when the lockfile has no licence); the direct dependencies
  written in `build.gradle(.kts)` files (licence from the POM in the Gradle module cache; their transitive
  closure is not resolved without a build); vendored native code listed with `vendored` entries.
  An unknown, unreadable or missing licence fails and names the package; `SDK` packages need a `declared`
  entry. Exit 0 clean, 1 failures, 2 bad policy.
- `vuln-audit.mjs` (network): npm advisories from the npm registry's bulk endpoint, Dart (Pub) and Gradle
  (Maven) advisories from api.osv.dev. Only package names and versions are sent. High, critical and unrated
  advisories fail (exit 1); if a service cannot be asked it prints `NOT RUN` and exits 3: never "clean".

Changing `allowed-licences.txt` is a guardrail change: copyleft or unusual licences are approved by the owner.
Tests: `node --test tools/audit/test/*.test.mjs` (fixture trees and fake local services).

Exceptions in `allowed-licences.txt` are per package name (any version) and per licence: a new version with the same
licence keeps passing, a changed licence fails again, and a new package with the same licence is flagged. Platform
variants (for example `lightningcss-linux-x64-gnu`) are named one by one, never by pattern. Google's Android SDK
licence is read as `LicenseRef-Android-SDK-Licence` so that one exception can name it.

## Third-party notices of the licences page (`make notices`, `make notices-refresh`)

Flutter's page lists the Dart packages by itself. What it does not know is added from `app/assets/licences/notices-<edition>.json`
(one file per edition, committed, generated; `pubspec.yaml` ships each only in its own flavour, so the store build holds no
entry that only the open edition ships and never names it). `app/lib/licences/third_party_notices.dart` registers them lazily:
start-up only hands a closure to `LicenseRegistry`; the file is read when the page opens.

- `notices.mjs` builds the assets (`--write`, `--check`) from: the QuickJS `LICENSE` word for word plus the notices written in the
  headers of its source files (Unicode V3, the atomics header and so on); SQLite (public domain); the bundled plugins (the SDK runtime
  module, the Gutenberg catalogue; any `node_modules/` module in a plugin bundle makes it fail until it has an entry); and the Android
  libraries of `notices/android-libraries.json`, grouped by publisher and licence, with the Apache-2.0 text once.
- `android-libraries.mjs` (`make notices-refresh`) is the only step that runs Gradle: `:app:dependencies` for
  `storeReleaseRuntimeClasspath`, `openReleaseRuntimeClasspath` and `coreLibraryDesugaring`, then the POM, LICENSE and NOTICE files in the
  Gradle cache. It needs one `make build-android-store` first (creates `app/android/gradlew`). `notices/android-overrides.json` holds
  what a POM does not say (each with its reason); a library without a licence makes the refresh fail until it has one.
  `notices/licence-texts/` holds licence texts that no artefact carries (GPL-2.0 with the Classpath exception, from
  github.com/google/desugar_jdk_libs, for desugar_jdk_libs).
- `make audit` fails when the dependency lines of a `build.gradle(.kts)` or `pubspec.lock` changed since the last refresh
  (the list records their hashes): run `make notices-refresh`.
- `test/notices.test.mjs` (in `make check`) fails when a vendored entry or a Gradle `ships in the ...` exception of the policy or a library
  of the Gradle list has no entry, when an asset is out of date with its sources (QuickJS licence included) or has an empty entry.
