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

dart_cmd analyze --fatal-infos

# Every plugin limit is a named constant in policy.dart (task 2.17, design D17).
bash "$REPO_ROOT/packages/golpo_plugin_host/tool/check_no_inline_limits.sh"

# Containers are podman only: no docker command or Docker file in tracked files (REF-403).
sh "$REPO_ROOT/tools/guardrails/no-docker.sh"
sh "$REPO_ROOT/tools/guardrails/test/no-docker_test.sh"

plugin_sdk_ensure_deps
npm --prefix "$PLUGIN_SDK_DIR" run lint
npm --prefix "$PLUGIN_SDK_DIR" run typecheck
# The author-facing types (types/*.d.ts): valid and wrong-shape fixtures (REF-103).
npm --prefix "$PLUGIN_SDK_DIR" run test:types
# policy/limits.json must be what the Dart generator writes now (REF-105).
npm --prefix "$PLUGIN_SDK_DIR" run check:policy

# Mock store (tools/mock-store): lint and strict typecheck.
mock_store_ensure_deps
npm --prefix "$MOCK_STORE_DIR" run lint
npm --prefix "$MOCK_STORE_DIR" run typecheck
