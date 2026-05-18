# claude-orc

Cross-project observer for Claude Code sessions.

Watches each configured project's `.claude/state/*.json` (schema v1, written
by `state-writer.py` in every observed project) and surfaces a unified view
of every session. Triggers a desktop notification via `notify-send` whenever
any session transitions into `waiting_for_user`.

## How it fits

This is the second deliverable of the workflow stack the user runs across N
parallel projects:

1. **Per-project memory** (`<project>/.claude/memory/`) — handled by each project.
2. **Per-project state emission** (`<project>/.claude/state/<session>.json`) — written by
   `<project>/.claude/tools/state-writer.py` from lifecycle hooks.
3. **This project** — observes (2) across many projects.

The state schema is documented in the `orc` project at
`.claude/memory/decisions/2026-05-18-state-schema-v1.md`. Treat that file as
the contract; bump `schema_version` in lockstep with the consumer here.

## Setup

Requirements: mise (auto-installs Erlang 28.5 + Elixir 1.19.5 from `mise.toml`).

```sh
mise install
mise exec -- mix deps.get
mise exec -- mix test
```

Create your watched-projects config:

```sh
mkdir -p ~/.config/claude-orc
cp projects.example.toml ~/.config/claude-orc/projects.toml
# Edit ~/.config/claude-orc/projects.toml to list your projects.
```

## Use

Print a one-shot snapshot:

```sh
mise exec -- mix orc.status
```

Long-running observer (notifications fire on transitions):

```sh
mise exec -- iex -S mix
```

Override the config path:

```sh
mise exec -- mix orc.status --projects /tmp/projects.toml
```

## Architecture

```
ClaudeOrc.Supervisor (Application)
├── ClaudeOrc.Notifier            (GenServer; notify-send shell-out)
├── ClaudeOrc.Aggregator          (GenServer; %{project_path => %{session_id => state}})
├── ClaudeOrc.ProjectSupervisor   (DynamicSupervisor)
│   └── ClaudeOrc.SessionMonitor  (one per project; file_system watcher on .claude/state/)
└── ClaudeOrc.ProjectRegistry     (one-shot loader for projects.toml)
```

Each `SessionMonitor` casts `session_update` / `session_gone` to the
`Aggregator`. The `Aggregator` detects transitions into `waiting_for_user`
and casts to the `Notifier`, which fires `notify-send` (or logs at info level
when `notify-send` is missing).

No HTTP/TUI yet — those are intentional follow-ups once the notification path
proves it solves the pain point.
