defmodule ClaudeOrc do
  @moduledoc """
  Cross-project Claude Code session observer.

  Reads each watched project's `.claude/state/*.json` (schema_version 1),
  surfaces a unified view of every session, and triggers `notify-send` when any
  session transitions to `waiting_for_user`.

  The config file path is taken from `Application.get_env(:claude_orc, :projects_config)`
  (default: `~/.config/claude-orc/projects.toml`).
  """

  @doc "Return the current state of every known session, grouped by project path."
  def sessions, do: ClaudeOrc.Aggregator.snapshot()
end
