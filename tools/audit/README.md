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
