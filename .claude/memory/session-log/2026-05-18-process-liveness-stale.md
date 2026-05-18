<!--
{
  "id": "2026-05-18-process-liveness-stale",
  "created": "2026-05-18",
  "tags": ["session-log", "aggregator", "process_liveness", "stale", "snapshot"],
  "applies-to": ["lib/claude_orc/process_liveness.ex", "lib/claude_orc/aggregator.ex", "lib/claude_orc/state_file.ex", "lib/mix/tasks/orc.status.ex"],
  "importance": "medium",
  "status": "active",
  "supersedes": []
}
-->

# Session log: 2026-05-18 — process-liveness-based stale detection

## Context

Item 3 of orc's workflow roadmap was originally framed as a wall-clock
timeout on `updated_at`. The user asked for a non-arbitrary signal, so
the design pivoted to deterministic process-liveness via PID +
`/proc/<pid>/stat` start-time fingerprinting. Eval is fully on-demand
inside `Aggregator.snapshot/0` — no periodic tick.

## The learning

What landed in claude-orc this session:

- **`ClaudeOrc.ProcessLiveness`** (new) — pure
  `check(pid, start_time)` returning `:alive | :dead | :unknown`.
  `:unknown` is non-negotiable when either input is nil (absence of
  evidence is not evidence of death). Uses `File.read("/proc/#{pid}/stat")`
  + the canonical `rfind(")")` slice (see
  `gotchas/2026-05-18-proc-stat-comm-field-needs-rparen-slice.md`).
- **`ClaudeOrc.StateFile`** — added nullable `pid` and
  `process_start_time` to `@type session_state` and the parse, with
  `nil` defaults so older state files (or non-Linux writers) continue
  to parse.
- **`ClaudeOrc.Aggregator`** — `handle_call(:snapshot, ...)` now
  enriches each session with `:stale`. Stale policy is status-aware:
  only `starting` / `processing` can be stale; `idle` /
  `waiting_for_user` / `ended` are never stale even if their PID is
  dead. The GenServer's actual state is unchanged — derivation runs
  every call.
- **`Mix.Tasks.Orc.Status`** — `status_label/1` appends `(stale)` when
  the enriched snapshot reports it. Status column pad bumped 17 → 20
  to fit `"processing (stale)"` (18 chars).
- **Templates re-sync** — `templates/.claude/tools/state-writer.py`
  re-copied verbatim per `conventions/2026-05-18-templates-sync.md`,
  since the orc-side writer added pid/start-time capture.

Tests: full suite is 44/44. Added `process_liveness_test.exs` (7
tests), 4 stale-enrichment tests to `aggregator_test.exs`, and
extended `state_file_test.exs` to cover both pid-present and
pid-absent files.

End-to-end smoke: three synthesized state files in `/tmp` against PID
1 with real / bogus start_time / idle-status — only the
`processing` + bogus session was marked `(stale)` in `mix orc.status`.

## How to use this

When the dashboard grows a derived field that depends on external
mutable state (filesystem, processes), prefer on-demand evaluation in
`Aggregator.snapshot/0` over a periodic-tick GenServer pattern: the
authoritative state stays small, derivation is always fresh, and there
is no scheduling failure mode to debug. When a new schema field is
nullable, default to `nil` in both `StateFile.parse` and the type
spec, and write at least one test that exercises the absent case so
older state files keep round-tripping.
