#!/usr/bin/env python3
"""Per-session state writer for Claude Code lifecycle hooks.

Reads a hook stdin JSON payload, derives the new session state, and writes it
atomically to `$CLAUDE_PROJECT_DIR/.claude/state/<session-id>.json`. The on-disk
schema is the contract the cross-project dashboard consumes.

Schema (schema_version 1):
{
  "schema_version": 1,
  "session_id": str,
  "project_dir": str,           # absolute path of the project root
  "project_name": str,          # basename(project_dir)
  "cwd": str,                   # claude's current working directory
  "transcript_path": str,
  "started_at": str,            # ISO-8601 UTC, set on first SessionStart, preserved across resume
  "updated_at": str,            # ISO-8601 UTC, updated on every event
  "status": str,                # starting | processing | waiting_for_user | idle | ended
  "last_event": str,            # hook_event_name of most recent event
  "last_event_at": str,         # ISO-8601 UTC of most recent event
  "model": str | None,          # populated from SessionStart payload
  "prompt_count": int,          # number of UserPromptSubmit events seen
  "last_prompt_preview": str | None,   # first 200 chars of most recent prompt
  "last_notification": {        # most recent Notification, regardless of type
    "type": str,
    "message": str,
    "at": str
  } | None,
  "session_end_reason": str | None,    # populated on SessionEnd
  "resumed_count": int,         # number of SessionStart events with source != "startup"
  "pid": int | None,            # claude process PID (parent of the hook subprocess); Linux-only, refreshed every event
  "process_start_time": int | None  # /proc/<pid>/stat field 22 (clock ticks since boot); pairs with pid to detect PID reuse
}

All diagnostic output goes to stderr. Stdout is left untouched because the
SessionStart hook treats stdout as injected context for the model.
"""

from __future__ import annotations

import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path

SCHEMA_VERSION = 1
PROMPT_PREVIEW_CHARS = 200
WAITING_NOTIFICATIONS = frozenset({"permission_prompt", "idle_prompt", "elicitation_dialog"})
STARTUP_SOURCES_FRESH = frozenset({"startup"})


def utcnow() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def capture_parent_identity() -> tuple[int | None, int | None]:
    """Return (parent_pid, parent_start_time_ticks) for the claude process that spawned this hook.

    The hook subprocess's parent IS the claude process. `/proc/<pid>/stat` field 22
    (1-indexed) is `starttime` in clock ticks since boot — combined with the PID it
    uniquely fingerprints a live process for the duration of this boot, so a later
    `(pid, start_time)` mismatch from the dashboard is a definitive death signal
    even after PID reuse. Returns (None, None) on non-Linux or unreadable /proc.
    """
    try:
        pid = os.getppid()
    except OSError:
        return (None, None)

    try:
        stat_line = Path(f"/proc/{pid}/stat").read_text(encoding="utf-8", errors="replace")
    except OSError:
        return (pid, None)

    # The `comm` field (#2) is parenthesized and may itself contain ')'; the
    # canonical parse is to slice from the LAST ')' and split the remainder.
    rparen = stat_line.rfind(")")
    if rparen == -1:
        return (pid, None)
    fields = stat_line[rparen + 2 :].split()
    # After comm we have fields 3..N; field 22 lives at index (22 - 3) = 19.
    if len(fields) < 20:
        return (pid, None)
    try:
        return (pid, int(fields[19]))
    except ValueError:
        return (pid, None)


def resolve_project_dir() -> Path:
    env = os.environ.get("CLAUDE_PROJECT_DIR")
    return Path(env) if env else Path.cwd()


def state_path_for(session_id: str) -> Path:
    return resolve_project_dir() / ".claude" / "state" / f"{session_id}.json"


def read_payload() -> dict:
    raw = sys.stdin.read()
    if not raw.strip():
        return {}
    return json.loads(raw)


def load_existing(path: Path) -> dict:
    if not path.exists():
        return {}
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (json.JSONDecodeError, OSError) as exc:
        print(f"state-writer: discarding unreadable state {path.name}: {exc}", file=sys.stderr)
        return {}


def write_atomic(path: Path, state: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(state, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, path)


def base_state(payload: dict, existing: dict) -> dict:
    now = utcnow()
    proj_dir = str(resolve_project_dir())
    pid, start_time = capture_parent_identity()
    return {
        "schema_version": SCHEMA_VERSION,
        "session_id": payload.get("session_id") or existing.get("session_id", ""),
        "project_dir": proj_dir,
        "project_name": Path(proj_dir).name,
        "cwd": payload.get("cwd", existing.get("cwd", "")),
        "transcript_path": payload.get("transcript_path", existing.get("transcript_path", "")),
        "started_at": existing.get("started_at", now),
        "updated_at": now,
        "status": existing.get("status", "starting"),
        "last_event": payload.get("hook_event_name", existing.get("last_event", "")),
        "last_event_at": now,
        "model": existing.get("model"),
        "prompt_count": existing.get("prompt_count", 0),
        "last_prompt_preview": existing.get("last_prompt_preview"),
        "last_notification": existing.get("last_notification"),
        "session_end_reason": existing.get("session_end_reason"),
        "resumed_count": existing.get("resumed_count", 0),
        "pid": pid if pid is not None else existing.get("pid"),
        "process_start_time": start_time if start_time is not None else existing.get("process_start_time"),
    }


def handle_session_start(payload: dict, state: dict, fresh: bool) -> dict:
    state["status"] = "starting"
    if payload.get("model"):
        state["model"] = payload["model"]
    if fresh:
        state["prompt_count"] = 0
        state["last_prompt_preview"] = None
        state["last_notification"] = None
        state["session_end_reason"] = None
        state["resumed_count"] = 0
    else:
        state["resumed_count"] = (state.get("resumed_count") or 0) + 1
    return state


def handle_user_prompt_submit(payload: dict, state: dict) -> dict:
    state["status"] = "processing"
    state["prompt_count"] = (state.get("prompt_count") or 0) + 1
    prompt = payload.get("prompt") or ""
    state["last_prompt_preview"] = prompt[:PROMPT_PREVIEW_CHARS] if prompt else None
    return state


def handle_notification(payload: dict, state: dict) -> dict:
    notif_type = payload.get("type", "")
    state["last_notification"] = {
        "type": notif_type,
        "message": payload.get("message", ""),
        "at": state["last_event_at"],
    }
    if notif_type in WAITING_NOTIFICATIONS:
        state["status"] = "waiting_for_user"
    return state


def handle_stop(payload: dict, state: dict) -> dict:
    state["status"] = "idle"
    return state


def handle_session_end(payload: dict, state: dict) -> dict:
    state["status"] = "ended"
    state["session_end_reason"] = payload.get("reason", "")
    return state


def dispatch(event: str, payload: dict, state: dict) -> dict:
    if event == "SessionStart":
        source = payload.get("source", "startup")
        fresh = source in STARTUP_SOURCES_FRESH
        return handle_session_start(payload, state, fresh)
    if event == "UserPromptSubmit":
        return handle_user_prompt_submit(payload, state)
    if event == "Notification":
        return handle_notification(payload, state)
    if event == "Stop":
        return handle_stop(payload, state)
    if event == "SessionEnd":
        return handle_session_end(payload, state)
    raise ValueError(f"unhandled event {event!r}")


def main() -> int:
    try:
        payload = read_payload()
    except json.JSONDecodeError as exc:
        print(f"state-writer: invalid stdin JSON: {exc}", file=sys.stderr)
        return 0
    if not payload:
        return 0

    session_id = payload.get("session_id")
    if not session_id:
        print("state-writer: payload missing session_id", file=sys.stderr)
        return 0

    event = payload.get("hook_event_name", "")
    if event not in {"SessionStart", "UserPromptSubmit", "Notification", "Stop", "SessionEnd"}:
        print(f"state-writer: unhandled event {event!r}", file=sys.stderr)
        return 0

    path = state_path_for(session_id)
    try:
        existing = load_existing(path)
        state = base_state(payload, existing)
        state = dispatch(event, payload, state)
        write_atomic(path, state)
    except OSError as exc:
        print(f"state-writer: filesystem error: {exc}", file=sys.stderr)
        return 0

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
