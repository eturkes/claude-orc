defmodule ClaudeOrc.SessionMonitor do
  @moduledoc """
  Watches one project's `.claude/state/` directory. On every JSON change,
  re-reads the file, parses it via `ClaudeOrc.StateFile`, and casts the result
  to `ClaudeOrc.Aggregator`. One monitor process per project.

  Removal events trigger an explicit `{:state_gone, ...}` cast so the aggregator
  can prune the session from its in-memory map.
  """

  use GenServer

  require Logger

  alias ClaudeOrc.{Aggregator, StateFile}

  defstruct [:project, :state_dir, :watcher]

  @spec start_link(map()) :: GenServer.on_start()
  def start_link(%{path: _, name: _} = project) do
    GenServer.start_link(__MODULE__, project, name: via(project.path))
  end

  defp via(path), do: {:global, {__MODULE__, path}}

  @impl true
  def init(project) do
    state_dir = Path.join([project.path, ".claude", "state"])
    File.mkdir_p!(state_dir)

    {:ok, watcher} = FileSystem.start_link(dirs: [state_dir])
    FileSystem.subscribe(watcher)

    state = %__MODULE__{project: project, state_dir: state_dir, watcher: watcher}
    {:ok, state, {:continue, :initial_scan}}
  end

  @impl true
  def handle_continue(:initial_scan, state) do
    state.state_dir
    |> Path.join("*.json")
    |> Path.wildcard()
    |> Enum.each(&publish(&1, state))

    {:noreply, state}
  end

  @impl true
  def handle_info({:file_event, watcher, {path, events}}, %{watcher: watcher} = state) do
    cond do
      not String.ends_with?(path, ".json") ->
        {:noreply, state}

      :removed in events or :renamed in events ->
        session_id = session_id_from(path)
        if session_id, do: Aggregator.session_gone(state.project.path, session_id)
        {:noreply, state}

      true ->
        publish(path, state)
        {:noreply, state}
    end
  end

  def handle_info({:file_event, watcher, :stop}, %{watcher: watcher} = state) do
    Logger.warning("file_system stopped watching #{state.state_dir}")
    {:noreply, state}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  defp publish(path, state) do
    case StateFile.parse(path) do
      {:ok, session_state} ->
        Aggregator.session_update(state.project.path, session_state)

      {:error, reason} ->
        Logger.debug(fn -> "skip #{path}: #{inspect(reason)}" end)
    end
  end

  defp session_id_from(path), do: Path.basename(path, ".json")
end
