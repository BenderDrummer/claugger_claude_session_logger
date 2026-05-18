#!/usr/bin/env python3
"""Stop-hook: regenerate a human-readable markdown log of the current Claude
Code session from its JSONL transcript.

Why regenerate (not append): the JSONL is the source of truth and is persisted
by Claude Code itself. Re-converting on every Stop event keeps the markdown
always-correct and immune to dropped/dup hook firings. A few hundred KB
session takes <100ms to convert.

Output: <project_root>/.claude/session-history.md

Hook input on stdin (JSON):
    {"transcript_path": "/Users/.../<session-id>.jsonl",
     "session_id": "...",
     "cwd": "..."}
"""
import json
import sys
from pathlib import Path
from datetime import datetime


def summarize_tool_use(tool_use: dict) -> str:
    """One-line description of a tool call for the log."""
    name = tool_use.get("name", "?")
    inp = tool_use.get("input", {}) or {}
    # Pick the most useful single field to display.
    for key in ("description", "file_path", "command", "path", "pattern", "query", "prompt"):
        if key in inp:
            val = str(inp[key]).replace("\n", " ").strip()
            if len(val) > 140:
                val = val[:137] + "..."
            return f"{name}: {val}"
    # Fallback: show keys present.
    keys = ", ".join(sorted(inp.keys()))
    return f"{name}({keys})" if keys else name


def extract_text_blocks(content) -> list[str]:
    """Pull text from a content list (or string)."""
    if isinstance(content, str):
        return [content] if content.strip() else []
    if not isinstance(content, list):
        return []
    out = []
    for block in content:
        if isinstance(block, dict) and block.get("type") == "text":
            text = block.get("text", "").strip()
            if text:
                out.append(text)
    return out


def extract_tool_uses(content) -> list[dict]:
    if not isinstance(content, list):
        return []
    return [b for b in content if isinstance(b, dict) and b.get("type") == "tool_use"]


def is_user_text_prompt(entry: dict) -> bool:
    """True if this user entry is an actual user message (not a tool result)."""
    if entry.get("type") != "user":
        return False
    msg = entry.get("message") or entry
    content = msg.get("content")
    if isinstance(content, str):
        return bool(content.strip())
    if isinstance(content, list):
        # If any block is a tool_result, this is a tool callback, not a user prompt.
        for b in content:
            if isinstance(b, dict) and b.get("type") == "tool_result":
                return False
        # Otherwise, it's a user text prompt if it has any text block.
        return any(
            isinstance(b, dict) and b.get("type") == "text" and b.get("text", "").strip()
            for b in content
        )
    return False


def render_jsonl_to_md(jsonl_path: Path) -> str:
    out: list[str] = []
    out.append(f"# Session log")
    out.append(f"")
    out.append(f"_Source: `{jsonl_path}`_")
    out.append(f"_Generated: {datetime.now().isoformat(timespec='seconds')}_")
    out.append(f"")
    out.append(f"---")
    out.append(f"")

    with jsonl_path.open() as f:
        for line_no, line in enumerate(f, start=1):
            line = line.strip()
            if not line:
                continue
            try:
                entry = json.loads(line)
            except json.JSONDecodeError:
                continue

            etype = entry.get("type")
            msg = entry.get("message") or {}
            content = msg.get("content", entry.get("content"))

            if etype == "user" and is_user_text_prompt(entry):
                texts = extract_text_blocks(content)
                if texts:
                    out.append("## You")
                    out.append("")
                    for t in texts:
                        out.append(t)
                    out.append("")

            elif etype == "assistant":
                texts = extract_text_blocks(content)
                tools = extract_tool_uses(content)
                if texts or tools:
                    out.append("## Claude")
                    out.append("")
                    for t in texts:
                        out.append(t)
                        out.append("")
                    for tu in tools:
                        out.append(f"> [tool] {summarize_tool_use(tu)}")
                    if tools:
                        out.append("")
            # Skip system entries, tool_results, and other internal events.

    return "\n".join(out) + "\n"


def main():
    # Read hook input from stdin
    try:
        hook_input = json.loads(sys.stdin.read())
    except Exception:
        hook_input = {}

    transcript_path = hook_input.get("transcript_path")
    if not transcript_path:
        # No transcript info — exit silently so we never block the assistant.
        sys.exit(0)

    jsonl = Path(transcript_path)
    if not jsonl.exists():
        sys.exit(0)

    # Output goes to project's .claude/session-history.md.
    project_root = Path(__file__).resolve().parent.parent.parent
    output_dir = project_root / ".claude"
    output_dir.mkdir(parents=True, exist_ok=True)

    # Per-session file (so multiple sessions don't clobber each other).
    session_id = jsonl.stem  # the UUID
    per_session_md = output_dir / f"session-{session_id}.md"
    # Plus a "current" symlink-style file always pointing at the latest session.
    current_md = output_dir / "session-history.md"

    try:
        rendered = render_jsonl_to_md(jsonl)
        per_session_md.write_text(rendered)
        current_md.write_text(rendered)
    except Exception as e:
        # Hooks must never block the assistant. Swallow and exit 0.
        # Optionally log the failure to a sibling file for debugging.
        try:
            (output_dir / "session-log-hook.error").write_text(
                f"{datetime.now().isoformat()}: {type(e).__name__}: {e}\n"
            )
        except Exception:
            pass
        sys.exit(0)


if __name__ == "__main__":
    main()
