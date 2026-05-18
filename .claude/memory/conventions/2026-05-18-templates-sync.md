<!--
{
  "id": "2026-05-18-templates-sync",
  "created": "2026-05-18",
  "tags": ["templates", "bootstrap", "orc-sync", "workflow"],
  "applies-to": ["templates/", "lib/mix/tasks/orc.init.ex"],
  "importance": "high",
  "status": "active",
  "supersedes": []
}
-->

# Re-sync `templates/` after any orc baseline change

## Context

`templates/` is the curated source for `mix orc.init`. It is a snapshot
of orc's `.claude/` plus `CLAUDE.md` and `.gitignore` at the time
`mix orc.init` was built. It is intentionally NOT a live symlink — that
keeps init decoupled from orc's filesystem location and lets us treat
templates as a stable, reviewable artifact. The trade-off is drift: if
orc evolves and templates do not, new projects start from a stale
baseline.

## The learning

The canonical templates source files and their orc origins:

| Template path                            | orc origin                                |
|------------------------------------------|-------------------------------------------|
| `templates/CLAUDE.md`                    | `<orc>/CLAUDE.md`                         |
| `templates/.gitignore`                   | `<orc>/.gitignore`                        |
| `templates/.claude/settings.json`        | `<orc>/.claude/settings.json`             |
| `templates/.claude/tools/memory-index.py`| `<orc>/.claude/tools/memory-index.py`     |
| `templates/.claude/tools/state-cleanup.py`| `<orc>/.claude/tools/state-cleanup.py`   |
| `templates/.claude/tools/state-writer.py`| `<orc>/.claude/tools/state-writer.py`     |
| `templates/.claude/memory/README.md`     | `<orc>/.claude/memory/README.md`          |
| `templates/.claude/memory/TEMPLATE.md`   | `<orc>/.claude/memory/TEMPLATE.md`        |

Files generated locally (never copied):

- `templates/.claude/memory/index.json` — always `{"entries": []}\n`.
  Downstream projects regenerate via the `PostToolUse` hook.
- `templates/.claude/memory/{conventions,decisions,gotchas,lessons,todo,
  session-log,archive}/.gitkeep` — empty placeholders to keep the
  subdir structure under version control.

Files intentionally excluded:

- orc's own memory entries (orc-specific, never templated).
- `KICKOFF.md` (orc-specific orchestration prompt).
- `.claude/state/*.json` (per-session ephemera, gitignored).
- `mise.toml` from claude-orc (Elixir toolchain is claude-orc-specific).

## How to use this

When you change any of the eight templated files in orc, refresh the
matching template in claude-orc with a verbatim `cp`. Run the tests
afterward (`mise exec -- mix test`) — the byte-equality assertions in
`orc.init_test.exs` will catch the most obvious drift, but the test
only verifies that the template matches itself, not that it matches
orc. A scripted check would have to take orc's path as input; consider
a future `mix orc.sync_templates --from <orc-path>` task if drift
becomes a recurring pain.

When you add a new template file (a new memory subdir, a new tool, a
new top-level config), update this table above and add a matching
`File.exists?` assertion to the "seeds the full baseline tree" test in
`test/mix/tasks/orc.init_test.exs`.
