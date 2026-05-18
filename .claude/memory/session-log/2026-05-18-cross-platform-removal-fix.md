<!--
{
  "id": "2026-05-18-cross-platform-removal-fix",
  "created": "2026-05-18",
  "tags": ["session-log", "file_system", "session_monitor", "verification", "bugfix"],
  "applies-to": ["lib/claude_orc/session_monitor.ex", "test/claude_orc/"],
  "importance": "medium",
  "status": "active",
  "supersedes": []
}
-->

# Session log: 2026-05-18 — cross-platform removal-event fix

## Context

This session's job was the verification work pointed to by the orc todo
`2026-05-18-workflow-remaining-after-mvp` items 1 and 2: live-test the
state hooks in a fresh orc session, then run claude-orc long-running and
exercise the full pipeline.

## The learning

- The new state-emission pipeline works end-to-end. SessionStart →
  UserPromptSubmit transitions write a valid schema-v1 state file. `mix
  orc.status` from claude-orc against `~/.config/claude-orc/projects.toml`
  pointing at orc sees the live session correctly.
- Started long-running dashboard via `mise exec -- elixir --sname orcdash
  --erl "-noshell" --erl "-noinput" -S mix run --no-halt`. Could
  `:rpc.call` into `ClaudeOrc.Aggregator.snapshot/0` from a sibling
  elixir process using `--sname peek`. This pattern is useful for any
  future live introspection.
- Found a real bug: removing a state file did not prune the Aggregator on
  Linux. Root cause: `session_monitor.ex` matched only the macOS atoms
  `:removed`/`:renamed`. Linux inotify emits `:deleted`/`:moved_from`/
  `:moved_to`. Captured the fix as a gotcha in
  `gotchas/2026-05-18-file-system-event-atoms-differ-by-backend.md`.
- Fix: `@removal_events` MapSet covering every removal atom across
  backends; the cond now uses `Enum.any?(events, &MapSet.member?(...))`.
  Added `test/claude_orc/session_monitor_test.exs` with 6 cases including
  every removal variant plus `:moved_to` publish + non-json ignore. Full
  suite: `mise exec -- mix test` → 18 tests, 0 failures.
- `notify-send` is not installed on the dev container; `Notifier` falls
  back to `Logger.info` cleanly. Confirmed via the
  `"orc session test-syn waiting for user"` log line on the transition.

## How to use this

When verifying any future change to `SessionMonitor` or the
file_system-event handling on Linux, drive the dashboard end-to-end via:

1. Start dashboard: `mise exec -- elixir --sname orcdash --erl "-noshell"
   --erl "-noinput" -S mix run --no-halt > /tmp/orc-dash.log 2>&1 &`
2. Synthesise a state file under
   `<watched-project>/.claude/state/<id>.json` with
   `status: "waiting_for_user"`.
3. Verify Aggregator via `mise exec -- elixir --sname peek -S mix run
   /tmp/peek_dash.exs` (script does `Node.connect` + `:rpc.call`).
4. `rm` the file and re-query; the session must disappear from
   `snapshot/0`.

When testing on macOS later, repeat steps 2–4 — the `:removed`/`:renamed`
branch of `@removal_events` must still match. Tests give static coverage;
live verification gives backend coverage.
