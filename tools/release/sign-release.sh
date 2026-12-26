#!/usr/bin/env bash
# Signs SHA256SUMS and provenance.json of a release with the owner's ed25519 release signing key (add-open-distribution
# task 4.4). Run ONLY by the owner, on the owner's Mac, in a terminal:
#
#   tools/release/sign-release.sh v1.4.0 --dir <release folder> --key /path/to/the/encrypted/golpo-release.key
#
# It asks for the passphrase (nothing is shown while typing). Options, refusals and the way of the key and the passphrase
# are described at the top of tools/release/sign-release.mjs and in docs/releasing.md.
#
# This wrapper only sets what the process and all its children inherit: no core dumps (a dump would hold the key), files
# readable by the owner only, and no Node or Java options from the environment that could write memory or arguments
# somewhere.
set -euo pipefail
ulimit -c 0
umask 077
unset NODE_OPTIONS NODE_DEBUG NODE_V8_COVERAGE NODE_REDIRECT_WARNINGS JAVA_TOOL_OPTIONS _JAVA_OPTIONS JDK_JAVA_OPTIONS
exec node "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/sign-release.mjs" "$@"
