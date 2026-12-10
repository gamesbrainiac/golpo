#!/usr/bin/env bash
# TEST ONLY. Regenerates the throwaway RSA keys used by the secure HTTP
# client's tests (test/support/test_certificates.dart). Only keys are
# committed: the test CA and leaf certificates are minted in Dart at test
# time with short validity, because Apple platforms refuse TLS server
# certificates valid for more than 825 days even under a custom anchor, so
# a committed certificate would turn into a time bomb. Nothing here may
# ever be trusted outside tests.
#
#   test-only-ca.key            signs the test CA and the trusted leaves
#   test-only-untrusted-ca.key  signs a leaf no test trusts
#   test-only-leaf.key          the key of every leaf the servers present
set -euo pipefail
cd "$(dirname "$0")"
for name in ca untrusted-ca leaf; do
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 \
    -out "test-only-$name.key" 2>/dev/null
done
