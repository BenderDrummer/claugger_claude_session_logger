# Project Instructions

## Git commits

- Do NOT include `Co-Authored-By` lines in commit messages
- Do NOT reference Claude, AI, or any assistant in commit messages or code comments
- Write commit messages as if a human developer wrote them

## Session log convention

This repo snapshots the live Claude Code session transcript into the working
tree on every commit. The snapshots are local-only (gitignored) — they never
get pushed. The purpose is to keep a readable copy of "the conversation that
produced this commit" alongside the commit itself on disk.

### How it works

- A tracked pre-commit hook at `.githooks/pre-commit` locates this project's
  session files under `~/.claude/projects/<slug>/` (where `<slug>` is the
  absolute path with `/`, `_`, and `.` replaced by `-`) and copies
  each `<uuid>.jsonl` to `SESSION_LOG_<uuid>.jsonl` in the repo root.
- The hook checks two candidate slugs: the repo root and its immediate
  parent directory. That covers sessions launched from one level above
  the repo (a common case). UUID filenames are globally unique, so no
  collisions across the two locations.
- `.gitignore` excludes `SESSION_LOG_*.jsonl`.
- The hook must be activated once per clone by running:

  ```
  bash .githooks/install.sh
  ```

  That sets `git config core.hooksPath .githooks`. Without this step the hook
  is inert because git only reads hooks from `.git/hooks/` by default.

### If you are a future Claude session in this repo

- If `git config core.hooksPath` returns empty, run `bash .githooks/install.sh`
  before the user's first commit this session — otherwise the snapshot will
  not be captured.
- Do not commit `SESSION_LOG_*.jsonl` files. They are intentionally gitignored.
- **Never `rm`, move, or truncate `SESSION_LOG_*.jsonl` files** — not for
  "cleanup," not for test setup, not ever without explicit user permission.
  They are local-only backups of Claude sessions; some may be irreplaceable
  if the corresponding file under `~/.claude/projects/<slug>/` has been
  pruned. Test the hook non-destructively (check mtime/size changes), not by
  deleting the output.
- Do not modify `.githooks/pre-commit` without confirming with the user —
  changing the slug logic or copy target will silently break the capture.
- The hook itself only ever **copies**. It never deletes. If a
  `SESSION_LOG_*.jsonl` goes missing, something outside the hook did it.
