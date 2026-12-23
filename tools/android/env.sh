#!/usr/bin/env bash
# Sourced. Resolves the Android SDK, exports ANDROID_HOME, puts platform-tools on
# PATH and defines adb_cmd. Returns non-zero with a one-line message on failure.

android_sdk_resolve() {
  local candidate
  for candidate in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" "$HOME/Library/Android/sdk" "$HOME/Android/Sdk"; do
    if [[ -n "$candidate" && -d "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

android_env_init() {
  local sdk
  if ! sdk="$(android_sdk_resolve)"; then
    echo "error: Android SDK not found (set ANDROID_HOME, or install it at ~/Library/Android/sdk or ~/Android/Sdk)" >&2
    return 1
  fi
  if [[ "${GOLPO_ANDROID_SDK_ONLY:-}" != "1" && ! -x "$sdk/platform-tools/adb" ]]; then
    echo "error: adb not found at $sdk/platform-tools/adb (install 'Android SDK Platform-Tools' with sdkmanager)" >&2
    return 1
  fi
  export ANDROID_HOME="$sdk"
  [[ "${GOLPO_ANDROID_SDK_ONLY:-}" == "1" ]] && return 0
  case ":$PATH:" in
    *":$sdk/platform-tools:"*) ;;
    *) export PATH="$sdk/platform-tools:$PATH" ;;
  esac
}

adb_cmd() {
  adb "$@"
}

android_env_init || return 1 2>/dev/null || exit 1
