#!/usr/bin/env bash
# Copies @widget features into app/test/bdd/features/ (build_runner cannot read
# outside the app package) and regenerates the widget tests from them.
#
#   sync-features.sh          sync copies, remove stale ones, run build_runner, format
#   sync-features.sh --check  change nothing; exit 1 listing differences when the
#                             copies or the committed generated tests are stale
set -euo pipefail

# shellcheck disable=SC1091 # sourced via script dir, resolved at runtime
source "$(dirname "${BASH_SOURCE[0]}")/../lib/toolchain.sh"

SRC="$REPO_ROOT/features"
APP="$REPO_ROOT/app"
DEST="$APP/test/bdd/features"
STEPS="$APP/test/steps"

mode="sync"
case "${1:-}" in
  "") ;;
  --check) mode="check" ;;
  *)
    echo "usage: sync-features.sh [--check]" >&2
    exit 2
    ;;
esac

# True when a tag line (a line that starts with @) carries the @widget tag.
is_widget() {
  grep -Eq '^[[:space:]]*@.*(^|[[:space:]])@widget([[:space:]]|$)' "$1"
}

# Prints a feature copy: notice header, then the source with the task id tag
# after @wip dropped ("@wip @FND-208" becomes "@wip"). The generated tests would
# otherwise carry one Flutter test tag per task id, and undeclared tags make
# flutter test warn. make bdd reads task ids from the original features.
render_copy() {
  local rel="$1"
  echo "# Generated copy of features/$rel - do not edit; run tools/bdd/sync-features.sh"
  sed -E '/^[[:space:]]*@/ s/@wip[[:space:]]+@[A-Za-z]+-[0-9]+/@wip/g' "$SRC/$rel"
}

sync_copies() {
  local f rel
  mkdir -p "$DEST"
  while IFS= read -r f; do
    rel="${f#"$SRC"/}"
    if is_widget "$f"; then
      mkdir -p "$DEST/$(dirname "$rel")"
      render_copy "$rel" >"$DEST/$rel"
    fi
  done < <(find "$SRC" -name '*.feature' | sort)

  # Remove copies (and their generated tests) whose source is gone or not @widget.
  while IFS= read -r f; do
    rel="${f#"$DEST"/}"
    if [[ ! -f "$SRC/$rel" ]] || ! is_widget "$SRC/$rel"; then
      rm -f "$f" "${f%.feature}_test.dart"
    fi
  done < <(find "$DEST" -name '*.feature' | sort)
  find "$DEST" -mindepth 1 -type d -empty -delete
}

generate() {
  (
    cd "$APP"
    dart_cmd run build_runner build >/dev/null
    # The generator writes step imports as '../' when it has just created the step
    # file and as './../' on later runs. Normalise so the output does not depend on
    # the build cache (a fresh clone and a warm tree must agree).
    find test/bdd -name '*_test.dart' -exec \
      sed -i.bak -E "s#^import '\.\./#import './../#" {} +
    find test/bdd -name '*.bak' -delete
    dart_cmd format test/bdd test/steps >/dev/null
  )
}

if [[ "$mode" == "sync" ]]; then
  sync_copies
  generate
  exit 0
fi

# --check: run the real sync and generation, compare with a snapshot, restore it.
snap="$(mktemp -d)"
trap 'rm -rf "$snap"' EXIT
mkdir -p "$snap/features" "$snap/steps"
cp -R "$DEST/." "$snap/features/" 2>/dev/null || true
cp -R "$STEPS/." "$snap/steps/" 2>/dev/null || true

restore() {
  rm -rf "$DEST" "$STEPS"
  mkdir -p "$DEST" "$STEPS"
  cp -R "$snap/features/." "$DEST/"
  cp -R "$snap/steps/." "$STEPS/"
}

if ! { sync_copies && generate; }; then
  restore
  echo "error: could not regenerate widget tests" >&2
  exit 1
fi

status=0
diff_out="$(diff -r "$snap/features" "$DEST" || true)$(diff -r "$snap/steps" "$STEPS" || true)"
if [[ -n "$diff_out" ]]; then
  status=1
  {
    echo "widget feature copies or generated tests are stale; run: bash tools/bdd/sync-features.sh"
    diff -rq "$snap/features" "$DEST" | sed "s#$snap/features#app/test/bdd/features#g; s#$DEST#app/test/bdd/features#g" || true
    diff -rq "$snap/steps" "$STEPS" | sed "s#$snap/steps#app/test/steps#g; s#$STEPS#app/test/steps#g" || true
  } >&2
fi
restore
exit "$status"
