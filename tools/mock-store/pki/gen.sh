#!/bin/sh
# Generates the Golpo DEVELOPMENT certificate authority and the mock store's server certificate.
#
#   sh tools/mock-store/pki/gen.sh [--out DIR] [--force]
#
# Output (default: this directory; every generated file is git-ignored):
#   ca.pem       CA certificate (public; what development builds trust)
#   ca.key       CA private key (mode 0600)
#   server.pem   server certificate for mock-store.golpo.test and localhost (names only, no IP addresses)
#   server.key   server private key (mode 0600)
#
# Idempotent: an existing CA is NEVER replaced (replacing it would invalidate the trust already
# installed in emulators, simulators and devices); a missing or soon-expiring server certificate is
# reissued from it. --force regenerates the CA and the server certificate.
# For development only: never install the CA in a system or browser trust store used for browsing.
# The CA carries critical name constraints (golpo.test, localhost, loopback, 10.0.2.2), so a leaked
# CA key cannot be used to impersonate any other site for a client that honours them.
# Works with OpenSSL 1.1.1 or newer and LibreSSL 3.x (only `req`, `x509`, `ecparam` and config files).
# Never prints key material.

set -eu

CA_DAYS=3650
SERVER_DAYS=397 # Apple platforms reject server certificates valid for more than 398 days
RENEW_WITHIN=2592000 # reissue the server certificate when it expires within 30 days (seconds)

script_dir=$(cd "$(dirname "$0")" && pwd)
out=$script_dir
force=0

while [ $# -gt 0 ]; do
  case $1 in
    --out)
      [ $# -ge 2 ] || { echo "gen.sh: --out needs a directory" >&2; exit 2; }
      out=$2
      shift 2
      ;;
    --force)
      force=1
      shift
      ;;
    -h | --help)
      sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "gen.sh: unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

if ! command -v openssl >/dev/null 2>&1; then
  echo "gen.sh: openssl is required but was not found on PATH" >&2
  exit 1
fi
version=$(openssl version 2>/dev/null || true)
case $version in
  "OpenSSL 1.1.1"* | "OpenSSL "[2-9]* | "OpenSSL "[1-9][0-9]* | "LibreSSL "[3-9]*) ;;
  *)
    echo "gen.sh: unsupported openssl ($version); need OpenSSL 1.1.1+ or LibreSSL 3+" >&2
    exit 1
    ;;
esac

umask 077
mkdir -p "$out"
out=$(cd "$out" && pwd)
ca_key=$out/ca.key
ca_pem=$out/ca.pem
server_key=$out/server.key
server_pem=$out/server.pem

work=$(mktemp -d "${TMPDIR:-/tmp}/golpo-pki.XXXXXX")
trap 'rm -rf "$work"' EXIT INT TERM

# A random positive 128-bit serial (the first hex digit is forced below 8).
serial() { echo "0x$(openssl rand -hex 16 | sed 's/^[89a-f]/1/')"; }

# Writes an EC P-256 private key, mode 0600.
new_key() {
  openssl ecparam -name prime256v1 -genkey -noout -out "$1" 2>/dev/null
  chmod 600 "$1"
}

if [ "$force" -eq 1 ]; then
  rm -f "$ca_key" "$ca_pem" "$server_key" "$server_pem"
fi

if [ -e "$ca_pem" ] || [ -e "$ca_key" ]; then
  if [ ! -f "$ca_pem" ] || [ ! -f "$ca_key" ]; then
    echo "gen.sh: $out holds only part of a CA (need both ca.pem and ca.key); fix it or use --force" >&2
    exit 1
  fi
  echo "keeping the existing CA (use --force to replace it; that invalidates installed trust)"
else
  cat >"$work/ca.cnf" <<'CNF'
[req]
distinguished_name = dn
prompt = no
x509_extensions = v3_ca
[dn]
CN = Golpo Development CA (do not trust for browsing)
O = Golpo development
[v3_ca]
basicConstraints = critical, CA:TRUE, pathlen:0
keyUsage = critical, keyCertSign, cRLSign
subjectKeyIdentifier = hash
nameConstraints = critical, permitted;DNS:golpo.test, permitted;DNS:localhost, permitted;IP:127.0.0.0/255.0.0.0, permitted;IP:::1/ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff, permitted;IP:10.0.2.2/255.255.255.255
CNF
  new_key "$ca_key"
  openssl req -x509 -new -key "$ca_key" -config "$work/ca.cnf" -days "$CA_DAYS" -sha256 -set_serial "$(serial)" -out "$ca_pem"
  chmod 644 "$ca_pem"
  echo "generated a new development CA"
fi

if [ -f "$server_pem" ] && [ -f "$server_key" ] &&
  openssl x509 -in "$server_pem" -noout -checkend "$RENEW_WITHIN" >/dev/null 2>&1 &&
  openssl verify -CAfile "$ca_pem" "$server_pem" >/dev/null 2>&1 &&
  ! openssl x509 -in "$server_pem" -noout -ext subjectAltName 2>/dev/null | grep -q "IP Address"; then
  echo "keeping the existing server certificate"
else
  cat >"$work/server.cnf" <<'CNF'
[req]
distinguished_name = dn
prompt = no
[dn]
CN = mock-store.golpo.test
O = Golpo development
[v3_server]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = serverAuth
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid
# DNS names only. With IP addresses in this list, the TLS library inside Flutter on Android refuses the
# chain ("unsupported name constraint type", seen on the emulator 2026-12-24), because the CA carries IP
# name constraints. Clients reach the store by name (curl: --resolve, or https://localhost).
subjectAltName = DNS:mock-store.golpo.test, DNS:localhost
CNF
  new_key "$server_key"
  openssl req -new -key "$server_key" -config "$work/server.cnf" -out "$work/server.csr"
  openssl x509 -req -in "$work/server.csr" -CA "$ca_pem" -CAkey "$ca_key" -days "$SERVER_DAYS" -sha256 \
    -set_serial "$(serial)" -extfile "$work/server.cnf" -extensions v3_server -out "$server_pem" 2>/dev/null
  chmod 644 "$server_pem"
  openssl verify -CAfile "$ca_pem" "$server_pem" >/dev/null
  echo "issued the server certificate ($SERVER_DAYS days)"
fi

chmod 600 "$ca_key" "$server_key"
echo "CA certificate: $ca_pem"
openssl x509 -in "$ca_pem" -noout -fingerprint -sha256 | sed 's/^[^=]*=/CA SHA-256 fingerprint: /'
echo "server certificate: $server_pem"
echo "server key: $server_key (mode 0600; never commit or share it)"
