SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help
include tools/versions.env

.PHONY: check trace help setup bdd format format-fix analyze test run build-android brand-icons build-android-store build-android-open build-ios build-ios-store build-ios-open test-ios-rules ios-smoke build-android-host build-android-dev install-android install-android-store install-android-open run-android run-android-store run-android-open test-tools-android check-play-services android-smoke test-tools-bench bench-cold-start plugin-fixtures docs-check check-docs sdk-pack-check docs-site landing-shots

help: ## Show this help
	@awk 'BEGIN { FS = ":.*## " } /^[a-zA-Z_-]+:.*## / { printf "%-12s %s\n", $$1, $$2 }' $(abspath $(firstword $(MAKEFILE_LIST))) | sort

setup: ## Resolve dependencies with the pinned toolchain
	tools/setup.sh

format: ## Check Dart formatting (no changes)
	tools/format.sh

format-fix: ## Rewrite files to Dart formatting
	tools/format.sh --fix

analyze: ## Run dart analyze with fatal infos
	tools/analyze.sh

test: ## Run the Dart package (golpo_core, golpo_bdd, golpo_plugin_host) and app test suites
	tools/test.sh

run: ## Run the app (extra flags via ARGS=...)
	tools/run.sh $(ARGS)

# Build flavours (add-open-distribution D1, task 1.3): every build names its flavour, store or open;
# tools/lib/flavour.sh passes --flavor and the agreeing defines. A target without a flavour
# (build-android, build-ios, install-android, run-android, container-build-android) or with an unknown
# one (build-android-beta) fails with the list of valid flavours and builds nothing.
brand-icons: ## Regenerate every app icon file from docs/brand/logo.svg (needs Chrome or Chromium; see tools/brand/README.md)
	node tools/brand/generate.mjs

build-android-store: ## Debug APK of the store flavour ($(APP_ID)); prints its path ($(APK_DEBUG_PATH_STORE))
	tools/android/build.sh store

build-android-open: ## Debug APK of the open flavour ($(APP_ID_OPEN), "Golpo Open"); prints its path ($(APK_DEBUG_PATH_OPEN))
	tools/android/build.sh open

build-android:
	tools/android/build.sh

build-android-%:
	tools/android/build.sh "$*"

# bootstrap-foundation 7.31 (FND-731): the TEST build of the open edition that the GitHub job `apk` makes and the owner tries on
# the tablet. Optimised (profile), signed with this machine's debug key, checked, never a release. It installs nothing.
.PHONY: build-android-open-test
build-android-open-test: ## Optimised TEST APK of the open flavour, checked; prints its path in build/test-apk (not a release)
	tools/android/build-test.sh open

# The host build check of the task briefs ("the app builds for Android"): the store flavour, the one CI
# is to build. Not a third flavour; install and run need install-android-<flavour>, run-android-<flavour>.
build-android-host: build-android-store

# DEVELOPMENT ONLY (add-reference-plugins D9, task 4.19): the debug APK with GOLPO_DEV_HOSTS for the
# local mock store on the emulator. No store, release or other target depends on it.
# An open flavour build (owner-recorded reading, openspec/config.yaml, 2026-12-24).
build-android-dev: ## Development debug APK (open flavour, $(APP_ID_OPEN)) for the mock store: DEV_HOST_ADDRESS=10.0.2.2 DEV_CA=tools/mock-store/pki/ca.pem [DEV_FIXTURES=1]
	DEV_HOST_ADDRESS="$(DEV_HOST_ADDRESS)" DEV_CA="$(DEV_CA)" DEV_FIXTURES="$(DEV_FIXTURES)" tools/android/build-dev.sh

build-ios-store: ## Unsigned iOS simulator debug build of the store flavour (macOS with Xcode only); prints its path ($(IOS_SIM_APP_PATH))
	tools/ios/build.sh store

build-ios-open: ## Unsigned iOS simulator debug build of the open flavour
	tools/ios/build.sh open

build-ios:
	tools/ios/build.sh

build-ios-%:
	tools/ios/build.sh "$*"

# bootstrap-foundation 7.4 (FND-704): the builds that matter for what changed since BASE, built with the targets above and
# checked (ids, labels, bundled plugins, development trust, icons, iOS version and extension), for both flavours, then
# guard-flavours and flavour-parity (add-open-distribution 1.12). Run before a push, on this Mac.
# BASE=<ref> (default origin/main), ALL=1 builds everything, SKIP_IOS=1 on a machine without Xcode (reported as NOT CHECKED).
.PHONY: build-check test-tools-build-check
build-check: ## Build and check what changed since BASE (default origin/main); ALL=1 everything, SKIP_IOS=1 without Xcode; run before a push
	@node tools/build-check/run.mjs

test-tools-build-check: ## Test make build-check with fake build commands (no real build)
	node --test tools/build-check/test/classify.test.mjs tools/build-check/test/run.test.mjs tools/build-check/test/test-apk.test.mjs

# bootstrap-foundation 7.7 (FND-707): the owner's list before a push: changed guardrail files (CODEOWNERS), removed tests, commit subjects.
# BASE=<ref> (default origin/main), HEAD=<commit> (default HEAD; the lead pushes an exact commit). Reads git only; exit 1 only for a
# non-conventional subject or a report that could not be made.
.PHONY: push-report test-tools-push-report whats-new-check
push-report: ## What the owner should look at before a push (guardrail files, removed tests, commit subjects); BASE=, HEAD=; does not hold a push up
	@node tools/push-report/run.mjs

# bootstrap-foundation 7.32 (FND-732): the text that GitHub puts on the releases page with the test build of the push.
whats-new-check: ## Show and check docs/whats-new.md, and warn when the app changed since BASE (default origin/main) and the notes did not; run before a push
	@node tools/ci/whats-new.mjs check "$(or $(BASE),origin/main)" "$(or $(HEAD),HEAD)"

test-tools-push-report: ## Test make push-report against fixture repositories
	node --test tools/push-report/test/*.test.mjs

# add-open-distribution 2.7 (OPN-207): the commit hook's secret scan (gitleaks and keystores) over the commits about to be pushed.
# BASE=<ref> (default origin/main), HEAD=<commit> (default HEAD); ALL=1 the whole history (about half a minute). Reads git only.
.PHONY: secret-scan
secret-scan: ## Look for secrets and keystores in the commits BASE..HEAD (default origin/main..HEAD), or in the whole history with ALL=1; run before a push
	@bash tools/hooks/secret-scan.sh $(if $(ALL),--all,--range "$(or $(BASE),origin/main)..$(or $(HEAD),HEAD)")

# bootstrap-foundation 5.6 (FND-506): line coverage of the Dart and Flutter packages. Developer machine only (the suites hold torrent and
# debrid tests; it refuses to run on CI) and in no workflow and not in `make check`. BASELINE=<file> (default tools/coverage/baseline.json).
.PHONY: coverage coverage-baseline test-tools-coverage
coverage: ## Line coverage against tools/coverage/thresholds.json and the baseline (developer machine only, slow); BASELINE=<file>
	@node tools/coverage/run.mjs $(if $(BASELINE),--baseline $(BASELINE))

coverage-baseline: ## Rewrite tools/coverage/baseline.json from a fresh coverage run (the lead commits it with a release)
	@node tools/coverage/run.mjs --write-baseline

test-tools-coverage: ## Test make coverage against fixture lcov files (no suite runs)
	node --test tools/coverage/test/*.test.mjs

test-ios-rules: ## Compile and run the iOS transfer engine's security rules against the shared vectors, the Live Activity's text checks, the linked-file (bookmark) checks, the listening checks and the read-aloud checks (macOS swiftc; no simulator)
	app/ios/RunnerTests/TransferRules/run.sh
	app/ios/RunnerTests/LiveActivity/run.sh
	app/ios/RunnerTests/LinkedDocuments/run.sh
	app/ios/RunnerTests/Listening/run.sh
	app/ios/RunnerTests/ReadAloud/run.sh

ios-smoke: ## Run the opt-in "Building for the simulator" scenario (a real Xcode build, minutes; macOS)
	GOLPO_IOS_SCENARIOS=1 npm --prefix tools test -- --name "Building for the simulator"

install-android-store: ## Build, install and launch the store flavour ($(APP_ID)) on the one attached Android device
	tools/android/install.sh store

install-android-open: ## Build, install and launch the open flavour ($(APP_ID_OPEN), installs beside the store one)
	tools/android/install.sh open

install-android:
	tools/android/install.sh

install-android-%:
	tools/android/install.sh "$*"

run-android-store: ## flutter run (hot reload) of the store flavour on the one attached Android device
	tools/android/run.sh store $(ARGS)

run-android-open: ## flutter run (hot reload) of the open flavour on the one attached Android device
	tools/android/run.sh open $(ARGS)

run-android:
	tools/android/run.sh

run-android-%:
	tools/android/run.sh "$*" $(ARGS)

android-smoke: ## Run the opt-in "Building the APK" scenario (a real Gradle build, minutes)
	GOLPO_ANDROID_SCENARIOS=1 npm --prefix tools test -- --name "Building the APK"

# Device journeys in a separate test copy of the app (bootstrap-foundation 7.21, add-plugin-runtime 7.2;
# docs/device-tests.md). One list of journeys for both commands (tools/e2e-android/journeys.mjs). Never on CI.
.PHONY: e2e-android e2e-android-clean e2e-ios e2e-ios-clean test-tools-e2e
e2e-android: ## Run the device journeys on the attached Android device in a separate test copy ("Golpo test"), then remove it; TARGET=emulator (the mock-store journeys) DEVICE=<serial> ONLY=a,b KEEP=1 MODE=profile SPEECH_DATA=1
	@TARGET="$(TARGET)" DEVICE="$(DEVICE)" ONLY="$(ONLY)" KEEP="$(KEEP)" MODE="$(MODE)" SPEECH_DATA="$(SPEECH_DATA)" node tools/e2e-android/run.mjs

e2e-android-clean: ## Remove a test copy ("Golpo test") an interrupted make e2e-android left on the device
	@TARGET="$(TARGET)" DEVICE="$(DEVICE)" node tools/e2e-android/run.mjs --clean

e2e-ios: ## Run the device journeys on an iOS simulator this command makes and deletes (Mac with Xcode); ONLY=a,b KEEP=1 SPEECH_DATA=1
	@ONLY="$(ONLY)" KEEP="$(KEEP)" MODE="$(MODE)" SPEECH_DATA="$(SPEECH_DATA)" node tools/e2e-ios/run.mjs

e2e-ios-clean: ## Delete a simulator an interrupted make e2e-ios (or KEEP=1) left behind, and no other
	@node tools/e2e-ios/run.mjs --clean

test-tools-e2e: ## Test make e2e-android and make e2e-ios against a fake adb and a fake xcrun (no device, no build)
	node --test tools/e2e-android/test/run.test.mjs tools/e2e-ios/test/run.test.mjs

# Fuzz tests (add-plugin-runtime 1.10; docs/ci.md, "Fuzz tests"): every Dart test tagged `fuzz`, each under a time budget with
# fresh seeds. Developer machine only, before a release and after a change to a parser or the sandbox shim; not in make check.
.PHONY: fuzz test-tools-fuzz
FUZZ_MINUTES ?= 15
fuzz: ## Run every fuzz test of the repository for FUZZ_MINUTES each (default 15) with fresh seeds; prints cases, seeds, PASS or FAIL
	@FUZZ_MINUTES="$(FUZZ_MINUTES)" node tools/fuzz/run.mjs

test-tools-fuzz: ## Test make fuzz against stand-in fuzz tests (no Dart, no fuzzing)
	node --test tools/fuzz/test/run.test.mjs

# Re-recording of the LibriVox and Open Library fixtures (add-reference-plugins 6.8; plugins/*/fixtures/README.md). Developer
# machine only, before a release, never in make check. Writes only build/record-fixtures; asks the real services one request
# at a time, and never gutenberg or the debrid services. The test asks a stand-in on 127.0.0.1 only.
.PHONY: record-fixtures test-tools-record
record-fixtures: ## Re-record the LibriVox and Open Library fixtures from the real services into build/record-fixtures and print what differs (writes nothing else)
	node tools/record-fixtures/run.mjs

test-tools-record: ## Test make record-fixtures against a stand-in service on 127.0.0.1 (no real service is asked)
	node --test tools/record-fixtures/test/run.test.mjs

test-tools-android: ## Test the Android install and cold-start bench scripts against a fake adb
	tools/android/test/install_android_test.sh
	tools/android/test/play_services_test.sh
	tools/bench/test/cold_start_test.sh

check-play-services: build-android-open ## The open APK has no hard dependency on Google Play services (add-open-distribution 2.11)
	tools/android/check-play-services.sh "$(APK_DEBUG_PATH_OPEN)"

test-tools-bench: ## Test the cold-start bench script against a fake adb
	tools/bench/test/cold_start_test.sh

bench-cold-start: ## Owner-run: cold-start benchmark in profile mode on the attached Android device
	tools/bench/cold-start.sh $(ARGS)

plugin-fixtures: ## Regenerate the TEST ONLY plugin package fixtures and hostile corpus
	tools/plugin-fixtures.sh

bdd: ## Run all BDD suites (domain, widget, tooling) and write build/bdd/results.json
	node tools/bdd/run.mjs

# Flavour safety parity (add-open-distribution 1.9, OPN-109): the sandbox, host API, bundled-plugin consent and
# spend-confirmation tests once with the store defines and once with the open defines; fails on any difference.
# About 7 minutes; not part of make check (owner decision): the lead gate runs it.
.PHONY: flavour-parity
flavour-parity: ## Run the safety test set against the store and the open flavour and fail if the results differ
	node tools/flavour-parity/parity.mjs $(ARGS)

# Licence audit (offline, tools/audit/allowed-licences.txt) then vulnerability audit (needs the network; exit 3 =
# could not run, never "clean"). Both always run; the target fails when either does. Not part of make check.
.PHONY: audit
audit: ## Licence audit (offline) and vulnerability audit (network) of every dependency; not part of make check
	@status=0; \
	node tools/audit/licence-audit.mjs || status=1; \
	node tools/audit/vuln-audit.mjs || status=1; \
	exit $$status

# Third-party notices on the app's licences page (tools/audit/notices.mjs). `notices` regenerates the two committed
# assets from the repository (fast, offline); `notices-refresh` also re-reads the Android libraries from Gradle (slow;
# needs one `make build-android-store` first) and is what `make audit` asks for when a build.gradle(.kts) or pubspec.lock changed.
.PHONY: notices notices-refresh
notices: ## Regenerate the third-party notice assets of the licences page (app/assets/licences)
	node tools/audit/notices.mjs --write

notices-refresh: ## Re-read the Android libraries from Gradle (slow), then regenerate the notice assets
	node tools/audit/android-libraries.mjs
	node tools/audit/notices.mjs --write

trace: ## Check spec scenarios have feature scenarios and every D12 threat has a tagged test
	node tools/trace/trace.mjs
	node tools/trace/threat-trace.mjs

sdk-pack-check: ## Build the plugin SDK tarball, fail on any file outside its allowlist, install it into an empty project and run init, validate and test (never publishes)
	node packages/plugin_sdk/scripts/sdk-pack-check.mjs

docs-check: ## Run the fenced shell blocks of every document marked <!-- docs-check --> (not part of make check); ARGS="docs/x.md"
	node tools/docs-check/docs-check.mjs $(ARGS)

docs-site: ## Build the project site (landing page + docs/plugins) into build/docs-site, add .nojekyll, check it; see docs/publishing-the-docs-site.md
	rm -rf $(CURDIR)/build/docs-site
	npm --prefix packages/plugin_sdk run docs:build -- --landing --out $(CURDIR)/build/docs-site
	touch $(CURDIR)/build/docs-site/.nojekyll
	npm --prefix packages/plugin_sdk run check:docs-site -- --site $(CURDIR)/build/docs-site

landing-shots: ## Renew the pictures of the landing page (app/test/landing/goldens); look at them, then check the page's words
	tools/landing-shots.sh

check-docs: ## Short gate for a change to README.md and docs/**/*.md only; refuses any other change
	node tools/check-docs/check-docs.mjs $(ARGS)

check: ## Run every local gate (format, analyze, test, bdd, trace)
	tools/check.sh

# --- REF-209: the plugins inside the app (start) ---
# RELEASE=1 makes what a finished version has: never Project Gutenberg, which only development bundles hold (OSP-604,
# the fixed rule in packages/golpo_plugin_host/lib/src/install/never_released.dart).
# Usage: make bundle-plugins [RELEASE=1] [PLUGINS="org.golpo.librivox org.golpo.openlibrary"]
# Once the app holds the owner's key, RELEASE=1 takes the plugins that `make sign-first-party` signed.
.PHONY: bundle-plugins
bundle-plugins: ## Pack the first-party plugins into app/assets/plugins, for development builds (RELEASE=1: also take the signed ones into app/release_plugins, for release builds)
	RELEASE=$(RELEASE) tools/bundle-plugins.sh $(PLUGINS)
# --- REF-209: the plugins inside the app (end) ---

# --- REF-211: signing Golpo's own plugins with the owner's key (start) ---
# docs/first-party-key.md. KEY and DRY_RUN are untrusted text: `value` keeps make from expanding them, and they reach the
# command through the environment, so no shell reads them. KEY names a file; the key itself is never in a variable.
.PHONY: sign-first-party
# (make would otherwise expand them once more to hand them to the recipe under their own names)
unexport KEY DRY_RUN
sign-first-party: export GOLPO_SIGN_KEY = $(value KEY)
sign-first-party: export GOLPO_SIGN_DRY_RUN = $(value DRY_RUN)
sign-first-party: ## OWNER ONLY: build and sign the first-party plugins into build/first-party: KEY=<encrypted key file> [DRY_RUN=1]
	@tools/release/sign-first-party.sh sign
# --- REF-211: signing Golpo's own plugins with the owner's key (end) ---

# --- REF-415: release-build guardrail, no development trust (start) ---
# add-reference-plugins design D9: builds the RELEASE APK of both flavours (no development define)
# and fails if either holds the development CA, a development host name, the dev-hosts code path or
# a debug network security config. Scan other artefacts (an IPA, a .app, the development APK as a
# canary that must fail) with tools/guardrails/no-dev-trust.sh ARTEFACT... (see its header). The
# fixture self-test runs in make check.
.PHONY: guard-dev-trust
guard-dev-trust: ## Build the store and open release APKs and fail if either holds development trust (minutes)
	tools/guardrails/no-dev-trust.sh --build-android
# --- REF-415: release-build guardrail, no development trust (end) ---

# --- OPN-111: artefact guard, store and open editions apart (start) ---
# add-open-distribution task 1.11; docs/flavours.md. Without arguments it builds both release APKs once, through the
# guard above (so both guards run on them); with STORE= and/or OPEN= it checks files you already have and builds nothing.
.PHONY: guard-flavours
guard-flavours: ## Build both release APKs and fail if store holds open-only code or addresses, or open lacks any (minutes); STORE=<file> OPEN=<file> checks existing release files
ifeq ($(STORE)$(OPEN),)
	tools/guardrails/no-dev-trust.sh --build-android
	node tools/release/guard/guard.mjs --flavour store build/guardrails/no-dev-trust/app-store-release.apk --flavour open build/guardrails/no-dev-trust/app-open-release.apk
else
	tools/guardrails/no-dev-trust.sh $(STORE) $(OPEN)
	node tools/release/guard/guard.mjs $(if $(STORE),--flavour store $(STORE)) $(if $(OPEN),--flavour open $(OPEN))
endif
# --- OPN-111: artefact guard, store and open editions apart (end) ---

# --- OPN-203: placeholder release APKs of the open edition (start) ---
# add-open-distribution task 2.3; docs/releasing.md. Builds natively, signs with the DEBUG key as a placeholder,
# never tags, pushes or publishes. TAG is the version source (v1.4.0, v1.5.0-rc.1); LEDGER= a checksums/ directory.
.PHONY: release-android-open
release-android-open: ## PLACEHOLDER release APKs of the open edition (universal + 3 ABIs, debug key) in build/release/android-open: TAG=v1.4.0 [LEDGER=<checksums dir>]
	tools/release/build-android-open.sh "$(TAG)" $(LEDGER)
# --- OPN-203: placeholder release APKs of the open edition (end) ---

# --- OPN-302: unsigned IPA of the open edition (start) ---
# add-open-distribution task 3.2; docs/releasing.md. Builds on this Mac (macOS with Xcode), signs nothing, never tags, pushes
# or publishes. TAG is the version source (v1.4.0, v1.5.0-rc.1); LEDGER= a checksums/ directory.
.PHONY: release-ios-open
release-ios-open: ## UNSIGNED IPA of the open edition (for AltStore or SideStore) in build/release/ios-open, macOS with Xcode only: TAG=v1.4.0 [LEDGER=<checksums dir>]
	tools/release/make-ipa.sh "$(TAG)" $(LEDGER)
# --- OPN-302: unsigned IPA of the open edition (end) ---

# --- OPN-305: release check of the AltStore source (start) ---
# add-open-distribution task 3.5. Reads files, never writes, never publishes. The one request it makes is the look at
# AltStore's published format notes (10 s timeout, generic client name); a difference or no answer is a warning only.
# TAG=v1.4.0 [SOURCE=<source.json>] [ASSETS=<release assets dir>] [ART=<icon and screenshots dir>]
SOURCE ?= build/release/altstore/source.json
ASSETS ?= build/release/assets
.PHONY: release-check-source altstore-art
altstore-art: ## Regenerate the placeholder screenshots of the AltStore source (needs Chrome or Chromium); the icon comes from make brand-icons
	node tools/release/altstore-art.mjs
release-check-source: ## Check the AltStore source against the pinned schema and the release assets (size, URL, IPA hash), warn on changed format notes: TAG=v1.4.0 [SOURCE=] [ASSETS=] [ART=]
	@test -n "$(TAG)" || { echo "release-check-source: give TAG=v<version> (for example TAG=v1.4.0)" >&2; exit 2; }
	@node tools/release/source-check.mjs --source "$(SOURCE)" --assets "$(ASSETS)" --version "$(patsubst v%,%,$(TAG))" $(if $(ART),--art "$(ART)") --notes-url official
# --- OPN-305: release check of the AltStore source (end) ---

# --- mock store containers (REF-403, podman only) BEGIN ---
.PHONY: mock-store-dns mock-store-dns-stop mock-store-emulator-up mock-store-emulator-down mock-store-node mock-store-node-stop mock-store-conformance mock-store-plugin mock-store-up mock-store-kube mock-store-down

mock-store-plugin: ## Build the development-signed reference plugin package the mock store serves (tools/mock-store/plugin-dist)
	sh tools/mock-store/scripts/build-plugin.sh

mock-store-node: ## Run the mock store as plain Node on https://127.0.0.1:8443 (no podman; MOCK_STORE_BIND=0.0.0.0 for all interfaces, MOCK_STORE_ALLOW_NETWORK=1 for other computers)
	sh tools/mock-store/node.sh start

mock-store-node-stop: ## Stop the plain-Node mock store this checkout started (pid file build/mock-store-node.pid)
	sh tools/mock-store/node.sh stop

mock-store-conformance: ## Conformance (search, source, account) of the reference plugin against the live mock store as plain Node; starts and stops it
	sh tools/mock-store/conformance.sh

mock-store-dns: ## Start the development DNS responder (plain Node, udp 0.0.0.0:53; MOCK_STORE_DNS_ADDRESS, _BIND, _PORT)
	sh tools/mock-store/dns/dns.sh start

mock-store-dns-stop: ## Stop the development DNS responder this checkout started (pid file build/mock-store-dns.pid)
	sh tools/mock-store/dns/dns.sh stop

mock-store-emulator-up: ## Mock store on port 443 on all interfaces plus the DNS responder, for the Android emulator journey
	MOCK_STORE_PORT=443 MOCK_STORE_BIND=0.0.0.0 sh tools/mock-store/node.sh start
	sh tools/mock-store/dns/dns.sh start
	@echo "Reminder: the mock store (tcp 443) and the DNS responder (udp 53) run on all interfaces, for this computer only, until you run make mock-store-emulator-down."

mock-store-emulator-down: ## Stop the mock store and the DNS responder started by mock-store-emulator-up
	sh tools/mock-store/node.sh stop
	sh tools/mock-store/dns/dns.sh stop

mock-store-up: ## Build the mock store image and run it with podman on https://127.0.0.1:8443
	sh tools/mock-store/container.sh up

mock-store-kube: ## Build the image and start the mock store with podman kube play (127.0.0.1:8443)
	sh tools/mock-store/container.sh kube

mock-store-down: ## Stop and remove the mock store container or pod (whichever runs)
	sh tools/mock-store/container.sh down
# --- mock store containers (REF-403, podman only) END ---

# --- fake range server container (SRD-301, podman only) BEGIN ---
.PHONY: fake-range-server-up fake-range-server-down

fake-range-server-up: ## Build the fake range server image and run it with podman on http://127.0.0.1:8080
	sh tools/fake-range-server/container.sh up

fake-range-server-down: ## Stop and remove the fake range server container
	sh tools/fake-range-server/container.sh down
# --- fake range server container (SRD-301, podman only) END ---

# --- dev container targets (FND-304, podman only) BEGIN ---
.PHONY: container-build container-build-android container-build-android-store container-build-android-open container-check container-shell container-clean container-smoke

container-build: ## Build the golpo-dev image with podman when missing or out of date
	sh tools/container/ensure-image.sh

container-check: ## Run `make check` inside the golpo-dev container (podman)
	sh tools/container/run.sh make check

container-shell: ## Open a shell in the golpo-dev container on a copy of the working tree
	sh tools/container/run.sh bash

container-build-android-store: ## Store debug APK in the podman container; exported to build/container-out/$(APK_DEBUG_PATH_STORE)
	sh tools/container/build-android.sh store

container-build-android-open: ## Open debug APK in the podman container; exported to build/container-out/$(APK_DEBUG_PATH_OPEN)
	sh tools/container/build-android.sh open

container-build-android:
	sh tools/container/build-android.sh

# (before container-%: make 3.81 takes the first matching pattern)
container-build-android-%:
	sh tools/container/build-android.sh "$*"

container-clean: ## Remove this working tree's golpo-work-* volume (podman)
	sh tools/container/clean.sh

container-smoke: ## Run the opt-in "Containerised check on a clean host" scenario (needs podman and the built image)
	GOLPO_CONTAINER_SCENARIOS=1 npm --prefix tools test -- --name "Containerised check on a clean host"

# container-<target> runs `make <target>` in the container, e.g. make container-format
container-%:
	sh tools/container/run.sh make $*
# --- dev container targets (FND-304, podman only) END ---

# --- OPN-405, OPN-416: release-prepare (verify) and release-bump (start) ---
# docs/releasing.md. The values reach the scripts through the environment, never through a shell string: a tag or a
# version is untrusted text. Nothing here publishes anything; a release is built on the owner's Mac.
.PHONY: release-prepare release-bump
release-prepare: export GOLPO_TAG = $(value TAG)
release-prepare: export GOLPO_DRY_RUN = $(value DRY_RUN)
release-prepare: export GOLPO_CODE_REPO = $(value CODE_REPO)
release-prepare: export GOLPO_NOTES = $(value NOTES)
release-prepare: ## Check the owner-approved notes, verify that a tag may be released (tag, version, make check, flavour-parity, coverage, audit, guards), build the four artefact groups into build/release/<version>/, then print the plan summary and AltStore source preview and stop (publishes nothing): TAG=v1.4.0 [DRY_RUN=1] [NOTES=<approved notes file>] [CODE_REPO=owner/name]
	@node tools/release/prepare.mjs

release-bump: export GOLPO_BUMP_VERSION = $(value VERSION)
release-bump: export GOLPO_BUMP_NOTES = $(value NOTES)
release-bump: ## Set the version in app/pubspec.yaml and put the owner-approved notes at the top of CHANGELOG.md, no commit: VERSION=1.4.0 [NOTES=<approved notes file>]
	@node tools/release/bump.mjs
# --- OPN-405, OPN-416: release-prepare (verify) and release-bump (end) ---

# --- OPN-409: release-publish (start) ---
# docs/releasing.md "Publishing". Every value is untrusted text and reaches the command through the environment, so no shell
# reads it (`value` keeps make from expanding it). KEYSTORE and SIGNING_KEY name files; no key, password or token is in a variable.
.PHONY: release-publish
unexport KEYSTORE SIGNING_KEY ALIAS
release-publish: export GOLPO_TAG = $(value TAG)
release-publish: export GOLPO_NOTES = $(value NOTES)
release-publish: export GOLPO_PUBLISH_KEYSTORE = $(value KEYSTORE)
release-publish: export GOLPO_PUBLISH_SIGNING_KEY = $(value SIGNING_KEY)
release-publish: export GOLPO_PUBLISH_ALIAS = $(value ALIAS)
release-publish: ## OWNER ONLY, at a terminal, after reading the plan of release-prepare: sign and PUBLISH a release: TAG=v1.4.0 KEYSTORE=<Android keystore> SIGNING_KEY=<release signing key> [NOTES=<approved notes file>] [ALIAS=<name>]
	@tools/release/release-publish.sh
# --- OPN-409: release-publish (end) ---

# --- OPN-411: release-withdraw (start) ---
# docs/releasing.md "Withdrawing". TAG is untrusted text and reaches the command through the environment, as above.
.PHONY: release-withdraw
release-withdraw: export GOLPO_TAG = $(value TAG)
release-withdraw: ## OWNER ONLY, at a terminal: take a published release back (draft again, out of the AltStore source): TAG=v1.4.0
	@tools/release/release-withdraw.sh
# --- OPN-411: release-withdraw (end) ---

# --- OPN-403: the change list of a release, drafted by a command, approved by the owner (start) ---
# docs/releasing.md "The change list of a release". Nothing here publishes anything; only the owner approves.
.PHONY: release-notes-draft release-notes-check release-notes-approve
release-notes-draft: ## Draft the change list since the last stable release tag into build/release/notes-draft.md (NOT APPROVED): [OUT=<file>] [FORCE=1]
	node tools/release/release-notes.mjs draft $(if $(OUT),--out "$(OUT)") $(if $(FORCE),--force)
release-notes-check: ## Check that a notes file is approved and unchanged since: FILE=<notes file>
	@test -n "$(FILE)" || { echo "release-notes-check: give FILE=<notes file>" >&2; exit 2; }
	node tools/release/release-notes.mjs check "$(FILE)"
release-notes-approve: ## OWNER ONLY, at a terminal: read a notes file and approve it: FILE=<notes file>
	@test -n "$(FILE)" || { echo "release-notes-approve: give FILE=<notes file>" >&2; exit 2; }
	node tools/release/release-notes.mjs approve "$(FILE)"
# --- OPN-403: the change list of a release, drafted by a command, approved by the owner (end) ---
