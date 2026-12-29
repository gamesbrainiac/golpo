#!/usr/bin/env bash
# Signs and publishes a release of the open edition (add-open-distribution task 4.9). Run ONLY by the owner, on the owner's
# Mac, in a terminal, after reading the plan of `make release-prepare`:
#
#   make release-publish TAG=v1.4.0 KEYSTORE=<the Android keystore> SIGNING_KEY=<the release signing key>
#
# What it does, asks and refuses is described at the top of tools/release/release-publish.mjs and in docs/releasing.md.
#
# This wrapper only sets what the process and all its children inherit: no core dumps (a dump would hold the token), files
# readable by the owner only, no token of another program, and no Node or Java options from the environment that could write
# memory or arguments somewhere, load other code or switch off the check of a server's certificate.
set -euo pipefail
ulimit -c 0
umask 077
unset NODE_OPTIONS NODE_DEBUG NODE_V8_COVERAGE NODE_REDIRECT_WARNINGS NODE_TLS_REJECT_UNAUTHORIZED NODE_EXTRA_CA_CERTS NODE_USE_ENV_PROXY SSLKEYLOGFILE
unset JAVA_TOOL_OPTIONS _JAVA_OPTIONS JDK_JAVA_OPTIONS GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN
exec node "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/release-publish.mjs" "$@"
