<!--
{
  "id": "2026-05-18-aggregator-tests-share-live-state",
  "created": "2026-05-18",
  "tags": ["test", "aggregator", "supervisor", "application", "gotcha"],
  "applies-to": ["test/claude_orc/aggregator_test.exs", "lib/claude_orc/aggregator.ex"],
  "importance": "high",
  "status": "active",
  "supersedes": []
}
-->

# Aggregator tests run against the live application — assert membership, not size

## Context

`test/claude_orc/aggregator_test.exs` is `async: false` and uses the
application-started `ClaudeOrc.Aggregator` GenServer (rather than a
test-only one). When `~/.config/claude-orc/projects.toml` points at any
real project that already has state files in `.claude/state/`, the
application's `SessionMonitor.initial_scan` populates the aggregator
before the test body runs.

Symptom: a test that inserts N synthetic projects and asserts
`map_size(snap) == N` will see N+1 (or more), because the live orc
session is already there.

## The learning

The fix is to write tests that are agnostic to ambient state: use
unmistakably synthetic project keys (e.g. `"/p1"`, `"/p2"`) and assert
key membership and per-project shape, never exact `map_size` on the
top-level snapshot. The aggregator-test `on_exit` block already drains
everything via `session_gone`, so cross-test pollution between
aggregator tests is not the issue — the issue is pre-existing scanned
state at the moment the first test in the file runs.

Concretely:

```elixir
# Wrong — depends on a clean Aggregator:
assert map_size(snap) == 2

# Right — depends only on what this test inserted:
assert Map.has_key?(snap, "/p1")
assert Map.has_key?(snap, "/p2")
assert map_size(snap["/p1"]) == 2
```

`map_size(snap["/p1"])` is still safe because `/p1` is synthetic — no
real project will ever be at that path, so the per-project map only
contains what this test put there.

## How to use this

When writing a new aggregator (or any application-GenServer) test,
always pick synthetic project paths and assert membership / per-project
shape rather than top-level map size. When investigating an aggregator
test failure where the count is off by one, suspect ambient scanned
state and check `~/.config/claude-orc/projects.toml`.

If we ever want fully clean Aggregator tests, the architectural move is
to start a private `Aggregator` via `start_supervised!/2` per test —
but that requires the Aggregator to accept a name, which today it
doesn't. Document that as a follow-up if the membership-assertion
discipline ever feels too restrictive.
