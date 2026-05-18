# Memory

Persistent notes across sessions for this project. The `SessionStart` hook injects this file and `index.json` into every new session, so keep this short.

## Reading

- `index.json` lists every entry with `id`, `title`, `kind`, `tags`, `applies-to`, `importance`, `status`, `file`.
- When you start work on a path, glob each entry's `applies-to` against that path; read the entries that match.
- Always read `status: active`, `importance: high` entries before starting non-trivial work.
- Ignore `status: superseded` and `status: archived` unless tracing history.

## Writing

Create an entry whenever you learn something the next session would benefit from. Pick the directory by intent:

- `conventions/` — patterns this codebase uses (positive: "when X, use Y")
- `decisions/` — why one approach was chosen over another (ADR-style)
- `gotchas/` — surprising tool, library, or codebase behaviors
- `lessons/` — mistakes made and how to repeat success instead
- `todo/` — deferred work with rationale (explanations, not checklists)
- `session-log/` — append-only end-of-session summaries

Copy `TEMPLATE.md` as the starting shape. Phrase guidance as positive imperatives ("when working on X, always Y") — avoids the pink-elephant problem. The `PostToolUse` hook regenerates `index.json` automatically; you never edit it by hand.

## Compaction

When you supersede a previous entry, set its `status` to `superseded` and reference the replacement in `supersedes`. Move low-importance entries older than ~90 days to `archive/` to keep the index tight.

## Format

Markdown body with JSON frontmatter inside an HTML comment at the top of the file. JSON is unambiguous for machine parsing; the HTML comment keeps the rendered Markdown clean. See `TEMPLATE.md`.
