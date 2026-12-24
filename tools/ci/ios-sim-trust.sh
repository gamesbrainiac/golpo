#!/usr/bin/env bash
# DEVELOPMENT AND CI ONLY (add-reference-plugins design D9 point 1, D11; task 4.20): prepares the
# BOOTED iOS simulator for the mock-store journeys.
#
#   tools/ci/ios-sim-trust.sh [--dry-run] [--ca FILE] [--address IPV4] [--fixtures]
#
# - Adds the development CA (default tools/mock-store/pki/ca.pem, made by
#   `sh tools/mock-store/pki/gen.sh`; the public certificate only, never its key) to the booted
#   simulator's keychain: `xcrun simctl keychain booted add-root-cert`. URLSession (the download
#   engine) and ASWebAuthenticationSession (sign-in) then trust it ON THAT SIMULATOR only. The app
#   carries no trust override on iOS.
# - The simulator resolves names through the Mac, so the development names must map to the
#   configured address (default 127.0.0.1) in the Mac's /etc/hosts. Changing that file needs sudo:
#   this script NEVER runs sudo and never writes /etc/hosts. It prints the lines for the owner (or a
#   CI step) to add, and reports whether /etc/hosts already maps each name to the address.
#
# --dry-run prints the exact simctl command and the hosts lines and changes nothing (no simulator
# is needed). Without it, the CA is added to the booted simulator only; no simulator is booted.
# --fixtures adds the recorded LibriVox hosts of fixtures mode (they then stop reaching the real
# sites from this Mac until the lines are removed).
#
# The names are the fixed list of golpo_plugin_host's devHostNames()
# (packages/golpo_plugin_host/lib/src/services/dev_hosts.dart); app/test/platform/downloads/
# ios_dev_hosts_test.dart keeps the two in step. GOLPO_HOSTS_FILE replaces /etc/hosts for tests.
#
# Exit codes: 0 done (or dry run); 2 bad arguments; 3 no CA file or not a certificate; 4 xcrun or
# simctl missing; 5 no booted simulator; 6 simctl failed; 7 the CA was added but /etc/hosts does
# not map every name to the address yet (the lines to add are printed).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

MOCK_STORE_NAMES=(mock-store.golpo.test)
FIXTURE_NAMES=(librivox.org archive.org dn720001.ca.archive.org)
HOSTS_MARK="# golpo development hosts (tools/ci/ios-sim-trust.sh)"

dry_run=0
fixtures=0
ca="$REPO_ROOT/tools/mock-store/pki/ca.pem"
address="127.0.0.1"

usage() { sed -n '4,5p' "$0" | sed 's/^# \{0,1\}//' >&2; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) dry_run=1; shift ;;
    --fixtures) fixtures=1; shift ;;
    --ca)
      [[ $# -ge 2 ]] || { echo "error: --ca needs a file" >&2; exit 2; }
      ca="$2"; shift 2 ;;
    --address)
      [[ $# -ge 2 ]] || { echo "error: --address needs an IPv4 address" >&2; exit 2; }
      address="$2"; shift 2 ;;
    -h | --help) usage; exit 0 ;;
    *) echo "error: unknown argument: $1" >&2; usage; exit 2 ;;
  esac
done

# The configured address: an IPv4 loopback or private dotted quad (the same rule as the app's).
valid_address() {
  local a="$1" IFS=.
  [[ "$a" =~ ^(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})$ ]] || return 1
  # shellcheck disable=SC2206 # split on dots on purpose
  local p=($a)
  local x
  for x in "${p[@]}"; do ((x <= 255)) || return 1; done
  ((p[0] == 127)) && return 0
  ((p[0] == 10)) && return 0
  ((p[0] == 172 && p[1] >= 16 && p[1] <= 31)) && return 0
  ((p[0] == 192 && p[1] == 168)) && return 0
  return 1
}
if ! valid_address "$address"; then
  echo "error: --address must be an IPv4 loopback or private address (got '$address')" >&2
  exit 2
fi

names=("${MOCK_STORE_NAMES[@]}")
if [[ "$fixtures" -eq 1 ]]; then names+=("${FIXTURE_NAMES[@]}"); fi

ca_state="ok"
if [[ ! -f "$ca" ]]; then
  ca_state="missing"
elif ! grep -q -- '-----BEGIN CERTIFICATE-----' "$ca" || grep -q -- 'PRIVATE KEY-----' "$ca"; then
  ca_state="invalid"
fi

# shellcheck disable=SC2016 # printed for a human, not expanded here
quote() { printf "'%s'" "${1//\'/\'\\\'\'}"; }

simctl_cmd="xcrun simctl keychain booted add-root-cert $(quote "$ca")"

hosts_file="${GOLPO_HOSTS_FILE:-/etc/hosts}"
# The addresses hosts_file gives NAME (comments ignored), one per line.
mapped_addresses() {
  [[ -r "$hosts_file" ]] || return 0
  awk -v n="$1" '{ sub(/#.*/, ""); for (i = 2; i <= NF; i++) if ($i == n) print $1 }' "$hosts_file"
}

missing=()
report_hosts() {
  echo "hosts: the simulator resolves names through this Mac; $hosts_file must map:"
  local n got
  for n in "${names[@]}"; do
    got="$(mapped_addresses "$n" | sort -u | tr '\n' ' ' | sed 's/ $//')"
    if [[ "$got" == "$address" ]]; then
      echo "  $n -> $address: already in $hosts_file"
    elif [[ -z "$got" ]]; then
      echo "  $n -> $address: NOT in $hosts_file"
      missing+=("$n")
    else
      echo "  $n -> $address: $hosts_file maps it to '$got' instead (fix that line)"
      missing+=("$n")
    fi
  done
  echo "hosts line (add it yourself; this script never runs sudo):"
  echo "  $address ${names[*]} $HOSTS_MARK"
  echo "hosts command (for you to run):"
  echo "  echo $(quote "$address ${names[*]} $HOSTS_MARK") | sudo tee -a /etc/hosts"
}

if [[ "$dry_run" -eq 1 ]]; then
  echo "dry run: nothing is changed"
  echo "simctl command (adds the development CA to the booted simulator's keychain):"
  echo "  $simctl_cmd"
  case "$ca_state" in
    missing) echo "  note: $ca does not exist yet (sh tools/mock-store/pki/gen.sh makes it)" ;;
    invalid) echo "  note: $ca is not a certificate file or holds a private key; it would be refused" ;;
  esac
  report_hosts
  exit 0
fi

case "$ca_state" in
  missing) echo "error: no CA at $ca (sh tools/mock-store/pki/gen.sh makes it)" >&2; exit 3 ;;
  invalid) echo "error: $ca is not a certificate file or holds a private key; refused" >&2; exit 3 ;;
esac
if ! command -v xcrun >/dev/null 2>&1 || ! xcrun simctl help >/dev/null 2>&1; then
  echo "error: xcrun simctl is not available (macOS with Xcode needed)" >&2
  exit 4
fi
if ! xcrun simctl list devices booted | grep -q '(Booted)'; then
  echo "error: no booted simulator (boot one first; this script never boots one)" >&2
  exit 5
fi
echo "running: $simctl_cmd"
if ! xcrun simctl keychain booted add-root-cert "$ca"; then
  echo "error: simctl could not add the CA" >&2
  exit 6
fi
echo "the development CA is in the booted simulator's keychain"
report_hosts
if [[ ${#missing[@]} -gt 0 ]]; then
  echo "error: $hosts_file does not map ${missing[*]} to $address yet; add the line above" >&2
  exit 7
fi
