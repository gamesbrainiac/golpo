#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # sourced via SCRIPT_DIR, resolved at runtime
source "$SCRIPT_DIR/lib/toolchain.sh"
# shellcheck disable=SC1091 # sourced via SCRIPT_DIR, resolved at runtime
source "$SCRIPT_DIR/lib/plugin-sdk.sh"
# shellcheck disable=SC1091 # sourced via SCRIPT_DIR, resolved at runtime
source "$SCRIPT_DIR/lib/mock-store.sh"
cd "$REPO_ROOT"
ensure_dart_packages

status=0

# Every dart/flutter test run below goes through the watchdog (bootstrap-foundation 7.17, FND-717):
# the JSON reporter, filtered to compact output (failures, prints, a progress line about every 30 s
# naming the oldest running test). After 5 minutes without a test event (GOLPO_TEST_IDLE_LIMIT
# seconds) it prints every test still running with its file, kills the process group it started
# and the block fails. tools/test-watch/watch.mjs; its tests run near the end of this script.
watched() {
  local label="$1"
  shift
  # shellcheck disable=SC2016 # $1 and $@ expand in the inner bash, not here
  node "$REPO_ROOT/tools/test-watch/watch.mjs" --label "$label" -- \
    bash -c 'source "$1/tools/lib/toolchain.sh"; shift; "$@"' bash "$REPO_ROOT" "$@"
}

if watched golpo_core dart_cmd test -x fuzz --reporter json packages/golpo_core; then
  echo "golpo_core (dart test): PASS"
else
  echo "golpo_core (dart test): FAIL"
  status=1
fi

# golpo_plugin_host's sdk_interop_test runs the built SDK: never an outdated one.
if ! plugin_sdk_ensure_built; then
  echo "plugin_sdk build: FAIL"
  status=1
fi

# golpo_plugin_host's first_party_signing_test builds the three first-party plugins with their own node_modules, and
# the app's mock-store journeys build the reference plugin and start the store: a fresh clone has none of these yet.
mock_store_ensure_deps
for id in org.golpo.librivox org.golpo.openlibrary org.golpo.gutenberg org.golpo.mockstore; do
  if [[ ! -f "$REPO_ROOT/plugins/$id/node_modules/.package-lock.json" ]]; then
    npm --prefix "$REPO_ROOT/plugins/$id" ci
  fi
done

for package in golpo_bdd golpo_plugin_host golpo_speech; do
  if watched "$package" dart_cmd test -x fuzz --reporter json "packages/$package"; then
    echo "$package (dart test): PASS"
  else
    echo "$package (dart test): FAIL"
    status=1
  fi
done

# Development hosts (add-reference-plugins tasks 4.14, 4.18): the
# development-host tests and the secure client's and package fetcher's own
# tests again with GOLPO_DEV_HOSTS on, so
# the exemption's positive path is gated and every protection is proved
# with it compiled in, for hosts not on its list. Besides these test runs
# only the development build `make build-android-dev`
# (tools/android/build-dev.sh) sets this define; no store or release target.
if (cd "$REPO_ROOT/packages/golpo_plugin_host" &&
  watched "development hosts" dart_cmd -DGOLPO_DEV_HOSTS=true test --reporter json --compiler=source \
    test/dev/dev_hosts_test.dart \
    test/dev/dev_package_fetch_test.dart \
    test/install/package_fetch_test.dart \
    test/install/manifest_link_fetch_test.dart \
    test/services/secure_http_client_test.dart \
    test/security/network_policy_test.dart); then
  echo "golpo_plugin_host development hosts (GOLPO_DEV_HOSTS=true): PASS"
else
  echo "golpo_plugin_host development hosts (GOLPO_DEV_HOSTS=true): FAIL"
  status=1
fi

# Android and iOS development hosts (add-reference-plugins tasks 4.19,
# 4.20): the app's development-host tests again with GOLPO_DEV_HOSTS on (the
# start maps' development names and the sign-in web view choice); the app
# suite below runs them without it. And the mock-store journeys (tasks 6.4
# and 6.5) against the real store as a process on loopback, which only runs here.
if (cd "$REPO_ROOT/app" &&
  watched "app development hosts" flutter_cmd test --reporter json --dart-define=GOLPO_DEV_HOSTS=true \
    test/platform/downloads/android_dev_hosts_test.dart \
    test/platform/downloads/ios_dev_hosts_test.dart \
    test/features/plugins/sign_in/dev_presenter_test.dart \
    test/e2e/mock_store_journey_test.dart \
    test/e2e/mock_store_corrupt_file_journey_test.dart \
    test/e2e/mock_store_expired_token_journey_test.dart \
    test/e2e/mock_store_no_credits_journey_test.dart \
    test/e2e/mock_store_rate_limit_journey_test.dart \
    test/e2e/mock_store_refused_journey_test.dart \
    test/e2e/mock_store_slow_journey_test.dart); then
  echo "app development hosts (GOLPO_DEV_HOSTS=true): PASS"
else
  echo "app development hosts (GOLPO_DEV_HOSTS=true): FAIL"
  status=1
fi

# Store edition (add-open-distribution task 2.8): the update check's
# no-request test again under the store defines; the app suite below runs it
# as the open edition.
if (cd "$REPO_ROOT/app" &&
  watched "app store update check" flutter_cmd test --reporter json --dart-define=GOLPO_FLAVOUR=store \
    test/features/updates/update_checker_store_build_test.dart); then
  echo "app store edition update check (GOLPO_FLAVOUR=store): PASS"
else
  echo "app store edition update check (GOLPO_FLAVOUR=store): FAIL"
  status=1
fi

# Store edition (add-open-distribution task 1.16): the widget journeys again, recorded, with the
# store defines on; no request may go to the open channel (the releases repository, its API, raw
# and Pages addresses, release-asset hosts). Without the defines the journeys are skipped there.
if (cd "$REPO_ROOT/app" &&
  watched "app store requests" flutter_cmd test --reporter json --dart-define=GOLPO_FLAVOUR=store \
    test/flavour/no_releases_requests_test.dart); then
  echo "app store edition requests (GOLPO_FLAVOUR=store): PASS"
else
  echo "app store edition requests (GOLPO_FLAVOUR=store): FAIL"
  status=1
fi

# Store edition (open-store-plugins task 2.5): it starts without plugins and an update keeps what an
# older store installation has; a restored backup installs none. It installs any plugin (task 3.3): the
# entry points, a package file on an iPhone's settings, and an unsigned file through the real host, which
# needs the warning and the risk tick. A plugin's sign-in returns to the address the Android build of this
# edition registers (task 4.2). The app suite below runs these files as the open edition.
if (cd "$REPO_ROOT/app" &&
  watched "app store first start" flutter_cmd test --reporter json --dart-define=GOLPO_FLAVOUR=store \
    test/flavour/first_start_test.dart \
    test/flavour/backup_migration_test.dart test/features/plugins/install_sources_test.dart \
    test/features/plugins/iphone_package_file_test.dart test/features/plugins/consent_sheet_test.dart \
    test/flavour/flavour_test.dart test/flavour/nothing_remote_test.dart test/features/plugins/sign_in/sign_in_source_test.dart \
    test/features/plugins/sign_in/sign_in_flavour_test.dart test/bdd/features/build-flavours/nothing-remote-can-flip-the-flavour_test.dart \
    test/bdd/features/plugin-management/add-plugin_test.dart); then
  echo "app store edition first start and plugin installs (GOLPO_FLAVOUR=store): PASS"
else
  echo "app store edition first start and plugin installs (GOLPO_FLAVOUR=store): FAIL"
  status=1
fi

if (cd "$REPO_ROOT/app" && watched app flutter_cmd test --reporter json); then
  echo "app (flutter test): PASS"
else
  echo "app (flutter test): FAIL"
  status=1
fi

plugin_sdk_ensure_deps
if npm --prefix "$PLUGIN_SDK_DIR" test; then
  echo "plugin_sdk (vitest): PASS"
else
  echo "plugin_sdk (vitest): FAIL"
  status=1
fi

LIBRIVOX_DIR="$REPO_ROOT/plugins/org.golpo.librivox"
if [[ ! -f "$LIBRIVOX_DIR/node_modules/.package-lock.json" || "$LIBRIVOX_DIR/package-lock.json" -nt "$LIBRIVOX_DIR/node_modules/.package-lock.json" ]]; then
  npm --prefix "$LIBRIVOX_DIR" ci
fi
if (cd "$LIBRIVOX_DIR" && npx vitest run); then
  echo "plugin org.golpo.librivox (vitest): PASS"
else
  echo "plugin org.golpo.librivox (vitest): FAIL"
  status=1
fi
if (cd "$LIBRIVOX_DIR" && npx golpo-plugin test --conformance); then
  echo "plugin org.golpo.librivox (conformance): PASS"
else
  echo "plugin org.golpo.librivox (conformance): FAIL"
  status=1
fi

# The committed bundled packages (app/assets/plugins) must equal a fresh bundle of the sources
# (REF-209), or, once the app holds the owner's key, what the owner signed (REF-213: a NOTICE line names the plugins that
# need a signature before the next release).
if bundle_check="$("$REPO_ROOT/tools/bundle-plugins.sh" --check)"; then
  grep "^bundle-plugins: NOTICE" <<<"$bundle_check" || true
  echo "bundled plugins up to date: PASS"
else
  echo "bundled plugins up to date: FAIL (run make bundle-plugins)"
  status=1
fi
# The golpo-plugin agent skill: the repository's .claude/ and .agents/ copies must equal the SDK's one source
# (REF-730; `npm --prefix packages/plugin_sdk run sync:skill` regenerates them).
if npm --prefix "$PLUGIN_SDK_DIR" run --silent check:skill; then
  echo "golpo-plugin skill mirrors up to date: PASS"
else
  echo "golpo-plugin skill mirrors up to date: FAIL (run npm --prefix packages/plugin_sdk run sync:skill)"
  status=1
fi
# A release bundle never holds the development-only reference plugin (REF-515) nor Project Gutenberg (OSP-604).
if sh "$REPO_ROOT/tools/guardrails/test/bundle-plugins-release_test.sh"; then
  echo "bundle-plugins release excludes org.golpo.mockstore and org.golpo.gutenberg: PASS"
else
  echo "bundle-plugins release excludes org.golpo.mockstore and org.golpo.gutenberg: FAIL"
  status=1
fi

if sh "$REPO_ROOT/tools/guardrails/no-test-support-in-shipped-code.sh" \
  && sh "$REPO_ROOT/tools/guardrails/test/no-test-support-in-shipped-code_test.sh" >/dev/null; then
  echo "no test support in shipped code: PASS"
else
  echo "no test support in shipped code: FAIL"
  status=1
fi

OPEN_LIBRARY_DIR="$REPO_ROOT/plugins/org.golpo.openlibrary"
if [[ ! -f "$OPEN_LIBRARY_DIR/node_modules/.package-lock.json" || "$OPEN_LIBRARY_DIR/package-lock.json" -nt "$OPEN_LIBRARY_DIR/node_modules/.package-lock.json" ]]; then
  npm --prefix "$OPEN_LIBRARY_DIR" ci
fi
if (cd "$OPEN_LIBRARY_DIR" && npx vitest run); then
  echo "plugin org.golpo.openlibrary (vitest): PASS"
else
  echo "plugin org.golpo.openlibrary (vitest): FAIL"
  status=1
fi
if (cd "$OPEN_LIBRARY_DIR" && npx golpo-plugin test --conformance); then
  echo "plugin org.golpo.openlibrary (conformance): PASS"
else
  echo "plugin org.golpo.openlibrary (conformance): FAIL"
  status=1
fi

GUTENBERG_DIR="$REPO_ROOT/plugins/org.golpo.gutenberg"
if [[ ! -f "$GUTENBERG_DIR/node_modules/.package-lock.json" || "$GUTENBERG_DIR/package-lock.json" -nt "$GUTENBERG_DIR/node_modules/.package-lock.json" ]]; then
  npm --prefix "$GUTENBERG_DIR" ci
fi
if npm --prefix "$GUTENBERG_DIR" test; then
  echo "plugin org.golpo.gutenberg (vitest): PASS"
else
  echo "plugin org.golpo.gutenberg (vitest): FAIL"
  status=1
fi
if (cd "$GUTENBERG_DIR" && npx golpo-plugin test --conformance); then
  echo "plugin org.golpo.gutenberg (conformance): PASS"
else
  echo "plugin org.golpo.gutenberg (conformance): FAIL"
  status=1
fi

AUDNEXUS_DIR="$REPO_ROOT/plugins/org.golpo.audnexus"
if [[ ! -f "$AUDNEXUS_DIR/node_modules/.package-lock.json" || "$AUDNEXUS_DIR/package-lock.json" -nt "$AUDNEXUS_DIR/node_modules/.package-lock.json" ]]; then
  npm --prefix "$AUDNEXUS_DIR" ci
fi
if (cd "$AUDNEXUS_DIR" && npx vitest run); then
  echo "plugin org.golpo.audnexus (vitest): PASS"
else
  echo "plugin org.golpo.audnexus (vitest): FAIL"
  status=1
fi
if (cd "$AUDNEXUS_DIR" && npx golpo-plugin test --conformance); then
  echo "plugin org.golpo.audnexus (conformance): PASS"
else
  echo "plugin org.golpo.audnexus (conformance): FAIL"
  status=1
fi

MOCK_STORE_PLUGIN_DIR="$REPO_ROOT/plugins/org.golpo.mockstore"
if [[ ! -f "$MOCK_STORE_PLUGIN_DIR/node_modules/.package-lock.json" || "$MOCK_STORE_PLUGIN_DIR/package-lock.json" -nt "$MOCK_STORE_PLUGIN_DIR/node_modules/.package-lock.json" ]]; then
  npm --prefix "$MOCK_STORE_PLUGIN_DIR" ci
fi
if (cd "$MOCK_STORE_PLUGIN_DIR" && npx vitest run); then
  echo "plugin org.golpo.mockstore (vitest): PASS"
else
  echo "plugin org.golpo.mockstore (vitest): FAIL"
  status=1
fi

mock_store_ensure_deps
if npm --prefix "$MOCK_STORE_DIR" test; then
  echo "mock_store (vitest): PASS"
else
  echo "mock_store (vitest): FAIL"
  status=1
fi

if sh "$REPO_ROOT/tools/guardrails/gutenberg-contact.sh" >/dev/null \
  && sh "$REPO_ROOT/tools/guardrails/test/gutenberg-contact_test.sh" >/dev/null; then
  echo "gutenberg contact gate: PASS"
else
  echo "gutenberg contact gate: FAIL"
  status=1
fi

# Fake range server (SRD-301): in-process unit tests, no podman needed.
if node --test "$REPO_ROOT/tools/fake-range-server/test/server.test.mjs"; then
  echo "fake range server (node --test): PASS"
else
  echo "fake range server (node --test): FAIL"
  status=1
fi

# `make record-fixtures` itself is never run here: its tests ask a stand-in on 127.0.0.1 only (REF-608).
if node --test "$REPO_ROOT/tools/record-fixtures/test/run.test.mjs"; then
  echo "record fixtures (node --test): PASS"
else
  echo "record fixtures (node --test): FAIL"
  status=1
fi

# Release tooling (OPN-202): version name and version code from a tag, in-process unit tests.
if node --test "$REPO_ROOT/tools/release/test/version.test.mjs" "$REPO_ROOT/tools/release/test/check-version.test.mjs"; then
  echo "release version tool (node --test): PASS"
else
  echo "release version tool (node --test): FAIL"
  status=1
fi

# Placeholder release APKs of the open edition (OPN-203, OPN-204 certificate, Play services and per-ABI checks): the checks on stand-in APKs and the command with a fake flutter, no real build.
if node --test "$REPO_ROOT/tools/release/test/android-open-check.test.mjs" "$REPO_ROOT/tools/release/test/apk-check.test.mjs" "$REPO_ROOT/tools/release/test/release-android-open.test.mjs"; then
  echo "release android open (node --test): PASS"
else
  echo "release android open (node --test): FAIL"
  status=1
fi

# Signing step of the open APKs (OPN-205): throwaway keys made at run time with keytool, a fake apksigner, no real build.
if node --test "$REPO_ROOT/tools/release/test/sign-apk.test.mjs"; then
  echo "release sign-apk (node --test): PASS"
else
  echo "release sign-apk (node --test): FAIL"
  status=1
fi

# A plugin that changed after the owner signed it (REF-213): accepted with a notice, refused for a release.
if node --test "$REPO_ROOT/tools/release/test/unsigned-plugins.test.mjs"; then
  echo "release unsigned-plugins (node --test): PASS"
else
  echo "release unsigned-plugins (node --test): FAIL"
  status=1
fi
# Signing the first-party plugins (REF-211): throwaway keys in a throwaway copy of the repository, the real build of the plugins.
if node --test "$REPO_ROOT/tools/release/test/sign-first-party.test.mjs"; then
  echo "release sign-first-party (node --test): PASS"
else
  echo "release sign-first-party (node --test): FAIL"
  status=1
fi

# The verify step of make release-prepare (OPN-405; REF-212: it refuses the TEST ONLY plugin key): fixture repositories with stubs.
if node --test "$REPO_ROOT/tools/release/test/prepare.test.mjs"; then
  echo "release-prepare (node --test): PASS"
else
  echo "release-prepare (node --test): FAIL"
  status=1
fi

# The release key (OPN-207): the secret scan finds planted keystores, and the owner's runbook works with a throwaway TEST ONLY key.
if node --test "$REPO_ROOT/tools/release/test/keystore-scan.test.mjs" "$REPO_ROOT/tools/release/test/release-key-runbook.test.mjs"; then
  echo "release key runbook and keystore scan (node --test): PASS"
else
  echo "release key runbook and keystore scan (node --test): FAIL"
  status=1
fi

# Release assets of the open edition (OPN-206): asset names, SHA256SUMS made and checked, release notes with the fingerprint.
if node --test "$REPO_ROOT/tools/release/test/assets.test.mjs"; then
  echo "release assets (node --test): PASS"
else
  echo "release assets (node --test): FAIL"
  status=1
fi

# AltStore source schema pin and validator (OPN-303): in-process unit tests.
if node --test "$REPO_ROOT/tools/release/test/schema-pin.test.mjs" "$REPO_ROOT/tools/release/test/schema-validate.test.mjs"; then
  echo "AltStore source schema pin and validator (node --test): PASS"
else
  echo "AltStore source schema pin and validator (node --test): FAIL"
  status=1
fi

# AltStore source generator (OPN-304): in-process unit tests and command line.
if node --test "$REPO_ROOT/tools/release/test/altstore.test.mjs"; then
  echo "AltStore source generator (node --test): PASS"
else
  echo "AltStore source generator (node --test): FAIL"
  status=1
fi

# Artefact guard (OPN-111): nothing of the open edition in a store build, all of it in an open one; stand-in files, no real build.
if node --test "$REPO_ROOT/tools/release/test/guard.test.mjs"; then
  echo "artefact guard (node --test): PASS"
else
  echo "artefact guard (node --test): FAIL"
  status=1
fi

# Every other release test. The steps above name their files; a file nobody named was never run, and two tests failed
# on main unseen (2026-12-28: the AltStore listing lacked the speech recognition permission). So this step takes what is left.
release_rest=()
for release_test in "$REPO_ROOT"/tools/release/test/*.test.mjs; do
  grep -qF "\$REPO_ROOT/tools/release/test/$(basename "$release_test")" "$REPO_ROOT/tools/test.sh" || release_rest+=("$release_test")
done
if [ "${#release_rest[@]}" -gt 0 ] && node --test "${release_rest[@]}"; then
  echo "all other release tests (node --test): PASS"
else
  echo "all other release tests (node --test): FAIL"
  status=1
fi

# AltStore source release check (OPN-305): every check with a good source and one fault, notes against a localhost server.
if node --test "$REPO_ROOT/tools/release/test/source-check.test.mjs"; then
  echo "AltStore source release check (node --test): PASS"
else
  echo "AltStore source release check (node --test): FAIL"
  status=1
fi

# App icons (FND-724): generated files match the drawing, sizes, no alpha on iOS, no Flutter default left.
if node --test "$REPO_ROOT/tools/brand/test/brand.test.mjs"; then
  echo "app icons (node --test): PASS"
else
  echo "app icons (node --test): FAIL"
  status=1
fi

# Performance budgets use the one shared CI-allowance helper (static check).
if node --test "$REPO_ROOT/tools/guardrails/test/performance-budget-usage.test.mjs"; then
  echo "performance budget usage (node --test): PASS"
else
  echo "performance budget usage (node --test): FAIL"
  status=1
fi

# Test-removal and skip-marker detector (FND-508): fixture git repositories, no network. Not part of `make check` itself.
if node --test "$REPO_ROOT/tools/guardrails/test/test-removal.test.mjs"; then
  echo "test-removal detector (node --test): PASS"
else
  echo "test-removal detector (node --test): FAIL"
  status=1
fi

# Downloads device checklist names every owner-run downloads scenario (SRD-343): static check.
if node --test "$REPO_ROOT/tools/guardrails/test/downloads-device-checklist.test.mjs"; then
  echo "downloads device checklist (node --test): PASS"
else
  echo "downloads device checklist (node --test): FAIL"
  status=1
fi

# Release-build guardrail, no development trust (REF-415): planted-marker fixtures, no build.
if node --test "$REPO_ROOT/tools/guardrails/test/no-dev-trust.test.mjs"; then
  echo "no development trust in release artefacts (node --test): PASS"
else
  echo "no development trust in release artefacts (node --test): FAIL"
  status=1
fi

# Flavour safety parity (OPN-109, OSP-305): the comparison rules and the test set; `make flavour-parity` runs the suites.
if node --test "$REPO_ROOT"/tools/flavour-parity/test/*.test.mjs; then
  echo "flavour parity comparison (node --test): PASS"
else
  echo "flavour parity comparison (node --test): FAIL"
  status=1
fi

# Playback device checklist (add-playback 2.9): every @owner-run playback scenario has a check in docs/playback-device-checklist.md.
if node --test "$REPO_ROOT/tools/guardrails/test/playback-device-checklist.test.mjs"; then
  echo "playback device checklist (node --test): PASS"
else
  echo "playback device checklist (node --test): FAIL"
  status=1
fi

# make fuzz (add-plugin-runtime 1.10): discovery, budget, seeds and every failure path against stand-in fuzz tests. The fuzz tests
# themselves are not run here (tagged `fuzz`, excluded above).
if node --test "$REPO_ROOT/tools/fuzz/test/run.test.mjs"; then
  echo "make fuzz runner (node --test): PASS"
else
  echo "make fuzz runner (node --test): FAIL"
  status=1
fi

# Dev container definition (FND-303): static checks, no podman needed.
if sh "$REPO_ROOT/tools/container/test/containerfile_test.sh"; then
  echo "dev container definition: PASS"
else
  echo "dev container definition: FAIL"
  status=1
fi

# Dev container make targets (FND-304): ensure-image.sh and run.sh against a fake podman.
if sh "$REPO_ROOT/tools/container/test/run_test.sh"; then
  echo "dev container run scripts: PASS"
else
  echo "dev container run scripts: FAIL"
  status=1
fi

# make build-android-<flavour> (FND-307, OPN-103): fake flutter on PATH, no Gradle.
if bash "$REPO_ROOT/tools/android/test/build_android_test.sh"; then
  echo "android build script: PASS"
else
  echo "android build script: FAIL"
  status=1
fi

# make e2e-android (FND-721) and make e2e-ios (PLG-702): refusals, clean-up and the allowlists of calls against a fake
# adb and a fake xcrun; no device, no simulator, no build.
if node --test "$REPO_ROOT/tools/e2e-android/test/run.test.mjs" "$REPO_ROOT/tools/e2e-ios/test/run.test.mjs"; then
  echo "device journeys commands (node --test): PASS"
else
  echo "device journeys commands (node --test): FAIL"
  status=1
fi

# make build-check (FND-704): which paths trigger which build, failures, missing artefacts, no Xcode, ALL, BASE; fake builds only.
# And the test APK (FND-731): the checks on the finished file and the command around them, with a fake flutter.
if node --test "$REPO_ROOT/tools/build-check/test/classify.test.mjs" "$REPO_ROOT/tools/build-check/test/run.test.mjs" "$REPO_ROOT/tools/build-check/test/test-apk.test.mjs"; then
  echo "build check (node --test): PASS"
else
  echo "build check (node --test): FAIL"
  status=1
fi

# make push-report (FND-707): CODEOWNERS guard, guardrail files, weakened thresholds, removed tests, subjects, base and head; fixture repositories only.
if node --test "$REPO_ROOT/tools/push-report/test/codeowners.test.mjs" "$REPO_ROOT/tools/push-report/test/run.test.mjs"; then
  echo "push report (node --test): PASS"
else
  echo "push report (node --test): FAIL"
  status=1
fi

# Toolchain doctor (FND-302): fake binaries on a temporary PATH, no real toolchain needed.
if bash "$REPO_ROOT/tools/doctor/test/doctor_test.sh"; then
  echo "toolchain doctor: PASS"
else
  echo "toolchain doctor: FAIL"
  status=1
fi

# Pre-commit hook (FND-502, FND-503): install.sh and the secret scan in throwaway repositories, git isolated
# from the machine's configuration, with the real lefthook and gitleaks. Never touches this repository's hooks.
if bash "$REPO_ROOT/tools/hooks/test/hooks_test.sh"; then
  echo "pre-commit hook: PASS"
else
  echo "pre-commit hook: FAIL"
  status=1
fi

# make build-ios-<flavour> (FND-308, OPN-103): fake flutter, uname and Xcode tools on PATH, no Xcode needed.
if bash "$REPO_ROOT/tools/ios/test/build_ios_test.sh"; then
  echo "ios build script: PASS"
else
  echo "ios build script: FAIL"
  status=1
fi

# Kotlin unit tests of the Android app (FND-312): the script test (fake gradlew), then the real
# Gradle suite when an Android SDK and a JDK are present (one SKIPPED line, exit 0, otherwise).
if bash "$REPO_ROOT/tools/android/test/unit_test_test.sh"; then
  echo "android unit test script: PASS"
else
  echo "android unit test script: FAIL"
  status=1
fi
# (the script prints its own "android unit tests (gradle): PASS (<n> tests)" / SKIPPED / FAIL line)
if ! bash "$REPO_ROOT/tools/android/unit-test.sh"; then
  status=1
fi

# QuickJS links libm on Android (static; the built-APK part skips loudly without an APK).
if bash "$REPO_ROOT/tools/android/test/quickjs_libm_test.sh"; then
  echo "quickjs libm on android: PASS"
else
  echo "quickjs libm on android: FAIL"
  status=1
fi

# CI toolchain script versus the Containerfile (FND-714); the Android SDK install of the APK job with fake downloads (FND-731).
if sh "$REPO_ROOT/tools/ci/test/toolchain_test.sh"; then
  echo "ci toolchain script: PASS"
else
  echo "ci toolchain script: FAIL"
  status=1
fi

# Licence and vulnerability audit scripts (FND-507): fixture dependency trees and fake local services, no network.
if node --test "$REPO_ROOT/tools/audit/test/licences.test.mjs" "$REPO_ROOT/tools/audit/test/vulns.test.mjs" "$REPO_ROOT/tools/audit/test/notices.test.mjs"; then
  echo "dependency audit scripts (node --test): PASS"
else
  echo "dependency audit scripts (node --test): FAIL"
  status=1
fi

# Test-run watchdog (FND-717): a fake reporter that hangs is named and killed within its 1 s limit.
if node --test "$REPO_ROOT/tools/test-watch/test/watch.test.mjs"; then
  echo "test-run watchdog (node --test): PASS"
else
  echo "test-run watchdog (node --test): FAIL"
  status=1
fi

# make coverage (FND-506): merge, exclusions, thresholds and baseline against fixture lcov files; the real suites never run here.
if node --test "$REPO_ROOT/tools/coverage/test/coverage.test.mjs"; then
  echo "coverage (node --test): PASS"
else
  echo "coverage (node --test): FAIL"
  status=1
fi

# Hosted CI guard (FND-723): no workflow may run a torrent or debrid related test; fixture workflows, no network.
if node --test "$REPO_ROOT/tools/ci/test/no-torrent-tests.test.mjs"; then
  echo "ci workflow guard (node --test): PASS"
else
  echo "ci workflow guard (node --test): FAIL"
  status=1
fi

# The CI job that adds the test APK to the releases page (FND-732): its script from ci.yml, a fake gh, never GitHub; and the text "What's new".
if node --test "$REPO_ROOT/tools/ci/test/prerelease-job.test.mjs" "$REPO_ROOT/tools/ci/test/whats-new.test.mjs"; then
  echo "prerelease job (node --test): PASS"
else
  echo "prerelease job (node --test): FAIL"
  status=1
fi

# Repository settings script (FND-708): a fake gh, never GitHub; the dry run and the typed confirmation are proven there.
if node --test "$REPO_ROOT/tools/ci/test/repo-settings.test.mjs"; then
  echo "repo settings (node --test): PASS"
else
  echo "repo settings (node --test): FAIL"
  status=1
fi

# Documentation checker (FND-210): fixture documents, no network.
if node --test "$REPO_ROOT/tools/docs-check/test/docs-check.test.mjs"; then
  echo "docs-check (node --test): PASS"
else
  echo "docs-check (node --test): FAIL"
  status=1
fi

# Short gate for documentation-only changes (make check-docs): it must refuse every other change.
if node --test "$REPO_ROOT/tools/check-docs/test/check-docs.test.mjs"; then
  echo "check-docs (node --test): PASS"
else
  echo "check-docs (node --test): FAIL"
  status=1
fi

# tasks.md parser (FND-602): fixtures and the repository's real files, no board needed.
if node --test "$REPO_ROOT/tools/board/test/parse.test.mjs"; then
  echo "board tasks.md parser (node --test): PASS"
else
  echo "board tasks.md parser (node --test): FAIL"
  status=1
fi

exit "$status"
