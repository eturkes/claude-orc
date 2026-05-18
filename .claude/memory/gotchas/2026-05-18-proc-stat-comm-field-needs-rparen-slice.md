<!--
{
  "id": "2026-05-18-proc-stat-comm-field-needs-rparen-slice",
  "created": "2026-05-18",
  "tags": ["linux", "proc", "parsing", "process_liveness", "gotcha"],
  "applies-to": ["lib/claude_orc/process_liveness.ex"],
  "importance": "high",
  "status": "active",
  "supersedes": []
}
-->

# Parse `/proc/<pid>/stat` by slicing after the LAST `)`, never by splitting on space

## Context

`ClaudeOrc.ProcessLiveness.read_start_time/1` reads field 22 of
`/proc/<pid>/stat` to fingerprint a process. The first instinct is
`String.split(body, " ")` and pick index 21 — but field 2 (`comm`) is
parenthesized and CAN legitimately contain spaces or `)` characters,
silently corrupting all downstream field indices.

## The learning

The canonical parse (matches what kernel docs prescribe):

```elixir
matches = :binary.matches(body, ")")
{rparen, _len} = List.last(matches)
after_comm = binary_part(body, rparen + 2, byte_size(body) - rparen - 2)
fields = String.split(after_comm, " ", trim: true)
# After `comm`, the first remaining field is `state` (field 3 overall),
# so field N is at index N - 3 in `fields`. Field 22 (`starttime`) → index 19.
start_time = Enum.at(fields, 19) |> Integer.parse() |> elem(0)
```

Same pattern in the Python writer (`orc/.claude/tools/state-writer.py`,
`capture_parent_identity/0`). Both implementations live on opposite
ends of the schema-v1 contract, so they MUST agree on the parse.

## How to use this

When reading any field past `comm` from `/proc/<pid>/stat`, always
slice from the LAST `)` first; do not split the whole line on
whitespace. When adding tests, exercise at least one PID whose `comm`
contains an unusual character (e.g. a wrapped shell with parens in
its name) if you can synthesize one — otherwise the bug only surfaces
in production. Field-index math is `N - 3` after the slice; document
this inline whenever you change the field you're reading.
