#!/usr/bin/env bash
# Signs Golpo's own plugins with the owner's first-party plugin key (add-reference-plugins task 2.11), makes that key and
# prints its public half. Run ONLY by the owner, on the owner's Mac, in a terminal; `make sign-first-party KEY=<file>`
# starts `sign`. Everything is described at the top of tools/release/sign-first-party.mjs and in docs/first-party-key.md.
#
# This wrapper only sets what the process and its children inherit: no core dumps (a dump would hold the key), files
# readable by the owner only, and no Node options from the environment that could write memory or arguments somewhere.
set -euo pipefail
ulimit -c 0
umask 077
unset NODE_OPTIONS NODE_DEBUG NODE_V8_COVERAGE NODE_REDIRECT_WARNINGS
exec node "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/sign-first-party.mjs" "$@"
