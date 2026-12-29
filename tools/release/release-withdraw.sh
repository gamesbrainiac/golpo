#!/usr/bin/env bash
# Takes a published release of the open edition back (add-open-distribution task 4.11). Run ONLY by the owner, on the owner's
# Mac, in a terminal:
#
#   make release-withdraw TAG=v1.4.0
#
# What it does, asks and refuses is described at the top of tools/release/release-withdraw.mjs and in docs/releasing.md.
#
# This wrapper only sets what the process and all its children inherit, as release-publish.sh does: no core dumps (a dump would
# hold the token), no token of another program, and no Node options from the environment that could write memory or arguments
# somewhere, load other code or switch off the check of a server's certificate.
set -euo pipefail
ulimit -c 0
umask 077
unset NODE_OPTIONS NODE_DEBUG NODE_V8_COVERAGE NODE_REDIRECT_WARNINGS NODE_TLS_REJECT_UNAUTHORIZED NODE_EXTRA_CA_CERTS NODE_USE_ENV_PROXY SSLKEYLOGFILE
unset GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN
exec node "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/release-withdraw.mjs" "$@"
