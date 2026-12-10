SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help
include tools/versions.env

.PHONY: check trace help setup bdd format format-fix analyze test run build-android-host install-android run-android test-tools-android test-tools-bench bench-cold-start plugin-fixtures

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

build-android-host: ## Build the debug APK on this machine and print its path
	tools/android/build.sh

install-android: ## Build, install and launch on the one attached Android device
	tools/android/install.sh

run-android: ## flutter run (hot reload) on the one attached Android device
	tools/android/run.sh $(ARGS)

test-tools-android: ## Test the Android install and cold-start bench scripts against a fake adb
	tools/android/test/install_android_test.sh
	tools/bench/test/cold_start_test.sh

test-tools-bench: ## Test the cold-start bench script against a fake adb
	tools/bench/test/cold_start_test.sh

bench-cold-start: ## Owner-run: cold-start benchmark in profile mode on the attached Android device
	tools/bench/cold-start.sh $(ARGS)

plugin-fixtures: ## Regenerate the TEST ONLY plugin package fixtures and hostile corpus
	tools/plugin-fixtures.sh

bdd: ## Run all BDD suites (domain, widget, tooling) and write build/bdd/results.json
	node tools/bdd/run.mjs

trace: ## Check spec scenarios have feature scenarios
	node tools/trace/trace.mjs

check: ## Run every local gate (format, analyze, test, bdd, trace)
	tools/check.sh

# --- TXT-412: Project Gutenberg release gate (start) ---
# Bundling refuses while the owner's sign-off in plugins/org.golpo.gutenberg/POLICY.md is missing.
# The bundling script itself is add-reference-plugins task 2.9 (tools/bundle-plugins.sh); until it
# exists this target only runs the gate. Tasks 2.9 and add-companion-texts 4.13 should call the
# gate per plugin instead, so that only the Gutenberg plugin's inclusion is gated.
.PHONY: bundle-plugins
bundle-plugins: ## Bundle first-party plugins into app/assets/plugins (refuses without the Gutenberg policy sign-off)
	tools/guardrails/gutenberg-policy-signoff.sh
	@if [ -x tools/bundle-plugins.sh ]; then tools/bundle-plugins.sh; else echo "no plugin bundling script yet (add-reference-plugins 2.9 adds tools/bundle-plugins.sh)"; fi
# --- TXT-412: Project Gutenberg release gate (end) ---

# --- mock store containers (REF-403, podman only) BEGIN ---
.PHONY: mock-store-up mock-store-kube mock-store-down

mock-store-up: ## Build the mock store image and run it with podman on https://127.0.0.1:8443
	sh tools/mock-store/container.sh up

mock-store-kube: ## Build the image and start the mock store with podman kube play (127.0.0.1:8443)
	sh tools/mock-store/container.sh kube

mock-store-down: ## Stop and remove the mock store container or pod (whichever runs)
	sh tools/mock-store/container.sh down
# --- mock store containers (REF-403, podman only) END ---
