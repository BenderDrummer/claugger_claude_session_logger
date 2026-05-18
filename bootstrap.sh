#!/usr/bin/env bash
# claugger bootstrap — installs the Claude Code session logging hooks into a
# target git repo.
#
# Usage:
#   ./bootstrap.sh                # install into current working directory
#   ./bootstrap.sh /path/to/repo  # install into the given directory
#
# Idempotent. Re-running is safe:
#   - Existing files identical to the template are left alone.
#   - Existing files with different content are NOT clobbered; a copy of the
#     template lands at <name>.session-log-template with a merge hint.
#   - .gitignore entries are appended only if not already present.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_DIR="$SCRIPT_DIR/template"

if [ ! -d "$SRC_DIR" ]; then
  echo "ERROR: template/ not found next to bootstrap.sh" >&2
  echo "  expected: $SRC_DIR" >&2
  exit 1
fi

TARGET="${1:-$(pwd)}"
if [ ! -d "$TARGET" ]; then
  echo "ERROR: target is not a directory: $TARGET" >&2
  exit 1
fi
TARGET="$(cd "$TARGET" && pwd)"

# Must be inside a git repo.
if ! git -C "$TARGET" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "ERROR: $TARGET is not inside a git repo." >&2
  echo "  run 'git init' there first, then re-run this script." >&2
  exit 1
fi
GIT_ROOT="$(git -C "$TARGET" rev-parse --show-toplevel)"
if [ "$GIT_ROOT" != "$TARGET" ]; then
  echo "note: target is inside a git repo but not at its root."
  echo "      installing into the repo root: $GIT_ROOT"
  TARGET="$GIT_ROOT"
fi

echo "claugger bootstrap"
echo "  source: $SRC_DIR"
echo "  target: $TARGET"
echo

# --- 1. Copy template files (without clobbering) -----------------------------

copy_file() {
  local rel="$1"
  local src="$SRC_DIR/$rel"
  local dst="$TARGET/$rel"
  mkdir -p "$(dirname "$dst")"
  if [ -e "$dst" ]; then
    if cmp -s "$src" "$dst"; then
      echo "  unchanged: $rel"
    else
      cp -p "$src" "$dst.session-log-template"
      echo "  CONFLICT:  $rel exists with different content"
      echo "             template copied to $rel.session-log-template — merge manually"
    fi
  else
    cp -p "$src" "$dst"
    echo "  installed: $rel"
  fi
}

echo "Files:"
copy_file ".githooks/install.sh"
copy_file ".githooks/pre-commit"
copy_file ".claude/hooks/log-session.py"
copy_file ".claude/settings.json"
copy_file ".cursor/settings.json"
copy_file "CLAUDE.md"

# --- 2. chmod ----------------------------------------------------------------

chmod +x "$TARGET/.githooks/install.sh" \
         "$TARGET/.githooks/pre-commit" \
         "$TARGET/.claude/hooks/log-session.py" 2>/dev/null || true

# --- 3. .gitignore (idempotent) ---------------------------------------------

GITIGNORE="$TARGET/.gitignore"
touch "$GITIGNORE"

append_block() {
  local marker="$1"
  local block="$2"
  if grep -Fq "$marker" "$GITIGNORE"; then
    echo "  unchanged: .gitignore already contains '$marker'"
  else
    # Ensure file ends with newline before appending.
    if [ -s "$GITIGNORE" ] && [ "$(tail -c 1 "$GITIGNORE" | wc -l)" -eq 0 ]; then
      printf '\n' >> "$GITIGNORE"
    fi
    printf '\n%s\n' "$block" >> "$GITIGNORE"
    echo "  appended:  .gitignore block for '$marker'"
  fi
}

echo
echo ".gitignore:"

SESSION_BLOCK=$(cat <<'EOF'
# Claude Code session snapshots (auto-captured by .githooks/pre-commit)
SESSION_LOG_*.jsonl

# Generated session history (replaced each turn by the Stop hook).
.claude/session-history.md
.claude/session-*.md
.claude/session-log-hook.error
.claude/settings.local.json
EOF
)
append_block "SESSION_LOG_*.jsonl" "$SESSION_BLOCK"

# If the target has a *.json blanket-ignore rule, add explicit exceptions so
# our tracked settings files are not hidden.
if grep -Eq '^\*\.json[[:space:]]*$' "$GITIGNORE"; then
  EXCEPTIONS_BLOCK=$(cat <<'EOF'
# Allow tracked config JSONs that the *.json blanket rule above would hide.
!.claude/settings.json
!.cursor/settings.json
EOF
)
  append_block "!.claude/settings.json" "$EXCEPTIONS_BLOCK"
fi

# --- 4. Activate hooks -------------------------------------------------------

echo
echo "Hook activation:"
git -C "$TARGET" config core.hooksPath .githooks
echo "  core.hooksPath = $(git -C "$TARGET" config core.hooksPath)"

# --- 5. Done -----------------------------------------------------------------

cat <<EOF

Done.

Next steps:
  1. Edit $TARGET/CLAUDE.md for this project. The shipped one is a starter;
     keep the "Session log convention" section, edit the rest.
  2. Make any commit. You should see:
       pre-commit: snapshotted N Claude session file(s) to repo root
     N=0 is fine if you have not started a Claude Code session here yet.
  3. SESSION_LOG_*.jsonl files are local-only by design — never commit them.

Customize:
  - Slug logic in .githooks/pre-commit if absolute paths contain unusual chars.
  - Stop-hook output filename in .claude/hooks/log-session.py.
  - .cursor/settings.json — drop this file if you don't use Cursor.
EOF
