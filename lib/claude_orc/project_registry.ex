defmodule ClaudeOrc.ProjectRegistry do
  @moduledoc """
  Loads `projects.toml` once at startup and spawns one
  `ClaudeOrc.SessionMonitor` into `ClaudeOrc.ProjectSupervisor` per watched
  project. A missing config file is a no-op (zero projects); the dashboard
  comes up cleanly so `mix orc.status` is usable for diagnostics.
  """

  use GenServer

  require Logger

  alias ClaudeOrc.{ProjectsConfig, SessionMonitor}

  @spec start_link(term()) :: GenServer.on_start()
  def start_link(_), do: GenServer.start_link(__MODULE__, :ok, name: __MODULE__)

  @impl true
  def init(:ok) do
    send(self(), :load)
    {:ok, %{projects: []}}
  end

  @impl true
  def handle_info(:load, state) do
    case ProjectsConfig.load() do
      {:ok, []} ->
        Logger.info("[claude-orc] no projects configured (#{ProjectsConfig.default_path()})")
        {:noreply, %{state | projects: []}}

      {:ok, projects} ->
        Enum.each(projects, &start_monitor/1)
        Logger.info("[claude-orc] watching #{length(projects)} project(s)")
        {:noreply, %{state | projects: projects}}

      {:error, reason} ->
        Logger.error("[claude-orc] failed to load projects.toml: #{inspect(reason)}")
        {:noreply, state}
    end
  end

  defp start_monitor(project) do
    spec = {SessionMonitor, project}

    case DynamicSupervisor.start_child(ClaudeOrc.ProjectSupervisor, spec) do
      {:ok, _pid} ->
        :ok

      {:error, {:already_started, _}} ->
        :ok

      {:error, reason} ->
        Logger.error("[claude-orc] cannot start monitor for #{project.path}: #{inspect(reason)}")
    end
  end
end
