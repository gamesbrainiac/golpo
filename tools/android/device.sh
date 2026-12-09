#!/usr/bin/env bash
# Sourced after tools/android/env.sh. Provides require_one_device, which sets
# DEVICE_SERIAL (and exports ANDROID_SERIAL) or prints a clear error and returns 1.

require_one_device() {
  local serial state ready=() unauthorized=() other=()
  while IFS=$'\t' read -r serial state; do
    [[ -z "${serial:-}" || "$serial" == "List of devices attached" || "$serial" == \** ]] && continue
    state="${state%$'\r'}"
    if [[ -n "${ANDROID_SERIAL:-}" && "$serial" != "$ANDROID_SERIAL" ]]; then
      continue
    fi
    case "$state" in
      device) ready+=("$serial") ;;
      unauthorized) unauthorized+=("$serial") ;;
      *) other+=("$serial ($state)") ;;
    esac
  done < <(adb_cmd devices)

  if ((${#ready[@]} > 1)); then
    echo "error: several devices attached (${ready[*]}); set ANDROID_SERIAL=<serial> to pick one" >&2
    return 1
  fi
  if ((${#ready[@]} == 1)); then
    DEVICE_SERIAL="${ready[0]}"
    export ANDROID_SERIAL="$DEVICE_SERIAL"
    return 0
  fi
  if ((${#unauthorized[@]} > 0)); then
    echo "error: device ${unauthorized[0]} is unauthorised; accept the 'Allow USB debugging' prompt on the tablet, then retry" >&2
    return 1
  fi
  if ((${#other[@]} > 0)); then
    echo "error: device ${other[0]} is not ready; unplug and replug it, then retry" >&2
    return 1
  fi
  if [[ -n "${ANDROID_SERIAL:-}" ]]; then
    echo "error: no device with serial $ANDROID_SERIAL attached (check 'adb devices')" >&2
  else
    echo "error: no device attached; connect the tablet by USB, enable USB debugging and check 'adb devices'" >&2
  fi
  return 1
}
