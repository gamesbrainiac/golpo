#!/usr/bin/env bash
# The signing step of the open edition (add-open-distribution task 2.5): signs the four APKs of a placeholder build with
# the owner's release key. Run ONLY by the owner, on the owner's Mac, in a terminal:
#
#   tools/release/sign-apk.sh v1.4.0 --keystore /path/to/the/encrypted/keystore.p12
#
# It asks for the keystore password (nothing is shown while typing). Options, refusals and the way of the key and the
# password are described at the top of tools/release/sign-apk.mjs and in docs/releasing.md.
#
# This wrapper only sets what the process and all its children inherit: no core dumps (a dump would hold the password),
# files readable by the owner only, and no Node or Java options from the environment that could write memory or
# arguments somewhere.
set -euo pipefail
ulimit -c 0
umask 077
unset NODE_OPTIONS NODE_DEBUG NODE_V8_COVERAGE NODE_REDIRECT_WARNINGS JAVA_TOOL_OPTIONS _JAVA_OPTIONS JDK_JAVA_OPTIONS
exec node "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/sign-apk.mjs" "$@"
