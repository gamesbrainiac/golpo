#!/usr/bin/env bash
# Installs the pre-commit hook (bootstrap-foundation 5.2, FND-502). Called last by `make setup`
# (tools/setup.sh); runnable alone: bash tools/hooks/install.sh
#
# It changes nothing but the `pre-commit` file in this repository's hooks folder, which lefthook writes
# (git worktrees share that folder with the main checkout, so one install covers every worktree).
# It stops, changing nothing, and says what it found when:
#   - `core.hooksPath` is set (git would not read the hooks folder; lefthook would need to unset it), or
#   - a `pre-commit` hook already exists that lefthook did not write (lefthook would move it aside to
#     `pre-commit.old` and run it after the scan; a contributor's own hook is not taken over silently).
# Re-running it when lefthook's hook is already there just refreshes it.
set -uo pipefail

if ! git rev-parse --git-dir >/dev/null 2>&1; then
  echo "hooks: not inside a git repository (a container copy has no .git); the pre-commit hook was not installed."
  exit 0
fi

top="$(git rev-parse --show-toplevel)"
if [ ! -f "$top/lefthook.yml" ]; then
  echo "hooks: no lefthook.yml in $top; the pre-commit hook was not installed." >&2
  exit 1
fi

if ! command -v lefthook >/dev/null 2>&1; then
  version="$(sed -n 's/^LEFTHOOK_VERSION=\([^#]*\).*/\1/p' "$top/tools/versions.env" 2>/dev/null | head -1 | tr -d ' \t\r')"
  echo "hooks: lefthook is not installed, so the pre-commit secret scan was not installed." >&2
  echo "  Install it: brew install lefthook   (pinned: ${version:-see tools/versions.env}), then run 'make setup' again." >&2
  exit 1
fi

hookspath="$(git config --get core.hooksPath || true)"
if [ -n "$hookspath" ]; then
  {
    echo "hooks: NOT installed. git config core.hooksPath is set to '$hookspath', so git ignores the hooks folder."
    echo "  Nothing was changed. To use the secret scan, either unset it ('git config --unset core.hooksPath')"
    echo "  and run 'make setup' again, or call 'bash tools/hooks/secret-scan.sh' from your own hook."
  } >&2
  exit 1
fi

hooks="$(git rev-parse --git-path hooks)"
existing="$hooks/pre-commit"
if [ -e "$existing" ] || [ -L "$existing" ]; then
  if ! grep -q 'lefthook' "$existing" 2>/dev/null; then
    {
      echo "hooks: NOT installed. A pre-commit hook of your own already exists: $existing"
      echo "  Nothing was changed. Either move it away and run 'make setup' again, or add this line to it:"
      echo "    bash tools/hooks/secret-scan.sh || exit 1"
    } >&2
    exit 1
  fi
fi

if ! (cd "$top" && lefthook install >/dev/null 2>&1); then
  echo "hooks: 'lefthook install' failed. Run it by hand in $top to see why." >&2
  exit 1
fi
echo "hooks: pre-commit secret scan installed in $hooks (skip once with: git commit --no-verify)."
