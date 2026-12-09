SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help
include tools/versions.env

.PHONY: help setup format format-fix analyze test run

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

test: ## Run golpo_core and app test suites
	tools/test.sh

run: ## Run the app (extra flags via ARGS=...)
	tools/run.sh $(ARGS)
