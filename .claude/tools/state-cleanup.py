#!/usr/bin/env python3
"""Remove state files for sessions that have already ended.

Invoked opportunistically from the SessionStart hook. Stays silent on the happy
path; logs anomalies to stderr; always exits 0 so a cleanup hiccup never blocks
claude.
"""

from __future__ import annotations

import json
import os
import sys
from pathlib import Path


def resolve_project_dir() -> Path:
    env = os.environ.get("CLAUDE_PROJECT_DIR")
    return Path(env) if env else Path.cwd()


def main() -> int:
    state_dir = resolve_project_dir() / ".claude" / "state"
    if not state_dir.is_dir():
        return 0

    removed = 0
    for path in state_dir.glob("*.json"):
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (json.JSONDecodeError, OSError) as exc:
            print(f"state-cleanup: cannot read {path.name}: {exc}", file=sys.stderr)
            continue
        if data.get("status") == "ended":
            try:
                path.unlink()
                removed += 1
            except OSError as exc:
                print(f"state-cleanup: cannot remove {path.name}: {exc}", file=sys.stderr)

    if removed:
        print(f"state-cleanup: removed {removed} ended state file(s)", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
