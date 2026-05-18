defmodule ClaudeOrc.Application do
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    children = [
      ClaudeOrc.Notifier,
      ClaudeOrc.Aggregator,
      {DynamicSupervisor, name: ClaudeOrc.ProjectSupervisor, strategy: :one_for_one},
      ClaudeOrc.ProjectRegistry
    ]

    opts = [strategy: :one_for_one, name: ClaudeOrc.Supervisor]
    Supervisor.start_link(children, opts)
  end
end
