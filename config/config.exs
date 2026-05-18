import Config

# Override at runtime with the CLI flag (`mix orc.status --projects PATH`) or
# the `CLAUDE_ORC_PROJECTS` env var pattern of your choice. The default lives
# under XDG-style ~/.config so a single config is shared across instances of
# this dashboard on one machine.
config :claude_orc,
  projects_config: System.get_env("CLAUDE_ORC_PROJECTS") || Path.expand("~/.config/claude-orc/projects.toml")
