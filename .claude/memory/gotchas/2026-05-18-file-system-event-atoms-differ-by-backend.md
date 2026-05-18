<!--
{
  "id": "2026-05-18-file-system-event-atoms-differ-by-backend",
  "created": "2026-05-18",
  "tags": ["elixir", "file_system", "linux", "macos", "session_monitor", "gotcha"],
  "applies-to": ["lib/claude_orc/session_monitor.ex"],
  "importance": "high",
  "status": "active",
  "supersedes": []
}
-->

# Match every `file_system` removal atom — they vary by backend

## Context

`ClaudeOrc.SessionMonitor` watches each project's `.claude/state/` via the
`file_system` hex package and translates remove/rename events into
`Aggregator.session_gone/2` calls. The first revision matched only
`:removed` and `:renamed` (which are the atoms emitted by the macOS
FSEvents backend). On Linux, `rm` of a watched state file silently failed
to prune the Aggregator: the session stayed visible in `mix orc.status` and
in `Aggregator.snapshot()` even after the file was gone.

## The learning

`file_system` emits different atoms per backend:

| Backend | Module | Removal/rename atoms |
|---|---|---|
| macOS FSEvents | `FileSystem.Backends.FSMac` | `:removed`, `:renamed` |
| Linux inotify | `FileSystem.Backends.FSInotify` | `:deleted`, `:moved_from`, `:moved_to` |
| Poll fallback | `FileSystem.Backends.FSPoll` | `:deleted` |

Critically, `:moved_to` means a file was renamed *into* the watched
directory — that is a **creation**, not a removal. Only `:moved_from`
means the file left.

`session_monitor.ex` uses a `@removal_events` MapSet
`[:removed, :deleted, :renamed, :moved_from]` to match every removal-style
atom across backends. The cond compares with
`Enum.any?(events, &MapSet.member?(@removal_events, &1))`.

`test/claude_orc/session_monitor_test.exs` parametrises the four removal
atoms plus a `:moved_to` (publish) and a non-json (ignore) case. Run
`mise exec -- mix test` after any change to the handler.

## How to use this

When extending `SessionMonitor.handle_info/2` for `{:file_event, _, {path,
events}}`, always treat `:removed | :deleted | :renamed | :moved_from` as
session removal and `:moved_to` as a publish. When adding support for a
new `file_system` backend (e.g., Windows ReadDirectoryChangesW), inspect
that backend's `convert_flag/1` mapping and extend `@removal_events`
accordingly. When the Aggregator looks "stuck" with stale sessions after
real files are gone, suspect a backend-specific atom this matcher missed
and add it.
