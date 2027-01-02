#!/usr/bin/env bash
# Checks the surface of a built libgolpo_speech: it exports the functions that native/golpo_speech.h declares and nothing else,
# it uses no function for networks or for starting programs, and it names no folder of the computer that built it.
# usage: packages/golpo_speech/tool/check_exports.sh <libgolpo_speech.dylib | .so | golpo_speech>...
# test/library_test.dart runs it on this computer's library; by hand, run it on what is in an APK or an app.
set -euo pipefail
[ "$#" -gt 0 ] || { echo "usage: $0 <library>..." >&2; exit 2; }
header="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../native/golpo_speech.h"
expected="$(grep -oE '\bgolpo_speech_[a-z_]+\(' "$header" | tr -d '(' | sort -u)"
forbidden='^(socket|connect|bind|listen|accept|getaddrinfo|gethostbyname|popen|system|fork|vfork|posix_spawn|posix_spawnp|execl|execle|execlp|execv|execve|execvp|dlopen)$'
status=0
for lib in "$@"; do
  if [ "$(head -c 4 "$lib" | od -An -tx1 | tr -d ' \n')" = 7f454c46 ]; then
    defined="$(nm -D --defined-only "$lib" | awk 'NF >= 3 { print $3 }' | sed 's/@.*//' | sort -u)"
    undefined="$(nm -D --undefined-only "$lib" | awk '{ print $NF }' | sed 's/@.*//' | sort -u)"
  else
    defined="$(nm -gU "$lib" | awk 'NF >= 3 { print $3 }' | sed 's/^_//' | sort -u)"
    undefined="$(nm -gu "$lib" | awk '{ print $NF }' | sed 's/^_//' | sort -u)"
  fi
  bad="$(printf '%s\n' "$undefined" | grep -E "$forbidden" || true)"
  # (into a variable first: `grep -q` closing the pipe early would fail under pipefail)
  texts="$(LC_ALL=C grep -aoE '/(Users|home)/[A-Za-z0-9._-]+/' "$lib" | sort -u || true)"
  if [ "$defined" != "$expected" ] || [ -n "$bad" ] || [ -n "$texts" ]; then
    status=1
    echo "FAIL $lib" >&2
    diff <(printf '%s\n' "$expected") <(printf '%s\n' "$defined") | sed 's/^</  not exported:/; s/^>/  not in the header:/' >&2 || true
    [ -z "$bad" ] || printf '  forbidden imports:\n%s\n' "$bad" >&2
    [ -z "$texts" ] || echo "  holds a path below a home folder" >&2
  else
    echo "OK $lib: $(printf '%s\n' "$defined" | wc -l | tr -d ' ') golpo_speech_* functions and no others"
  fi
done
exit "$status"
