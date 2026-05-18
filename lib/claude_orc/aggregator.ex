defmodule ClaudeOrc.Aggregator do
  @moduledoc """
  Holds the current state of every session across every watched project.

  Receives `session_update` and `session_gone` casts from
  `ClaudeOrc.SessionMonitor` processes; on every status transition into
  `waiting_for_user`, hands the session to `ClaudeOrc.Notifier`.
  """

  use GenServer

  alias ClaudeOrc.{Notifier, ProcessLiveness}

  @waiting "waiting_for_user"
  @stale_candidate_statuses ~w(starting processing)

  @spec start_link(term()) :: GenServer.on_start()
  def start_link(_), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  @spec session_update(String.t(), map()) :: :ok
  def session_update(project_path, session_state) do
    GenServer.cast(__MODULE__, {:update, project_path, session_state})
  end

  @spec session_gone(String.t(), String.t()) :: :ok
  def session_gone(project_path, session_id) do
    GenServer.cast(__MODULE__, {:gone, project_path, session_id})
  end

  @doc """
  Return `%{project_path => %{session_id => session_state}}`. Each session map
  is enriched on every call with a derived `:stale` boolean — `true` iff the
  recorded `pid` + `process_start_time` no longer point at a live process AND
  the session's status is one that is supposed to be short-lived (`starting`,
  `processing`). Long-lived statuses (`idle`, `waiting_for_user`, `ended`) are
  never marked stale.
  """
  @spec snapshot() :: %{optional(String.t()) => %{optional(String.t()) => map()}}
  def snapshot, do: GenServer.call(__MODULE__, :snapshot)

  @impl true
  def init(_), do: {:ok, %{}}

  @impl true
  def handle_call(:snapshot, _from, state) do
    enriched =
      Map.new(state, fn {project_path, sessions} ->
        {project_path,
         Map.new(sessions, fn {sid, session} -> {sid, enrich(session)} end)}
      end)

    {:reply, enriched, state}
  end

  @impl true
  def handle_cast({:update, project_path, %{session_id: sid} = session_state}, state) do
    previous = get_in(state, [project_path, sid])
    new_state = put_in_nested(state, project_path, sid, session_state)

    if waiting_transition?(previous, session_state) do
      Notifier.notify_waiting(session_state)
    end

    {:noreply, new_state}
  end

  def handle_cast({:gone, project_path, sid}, state) do
    sessions = Map.get(state, project_path, %{})
    new_sessions = Map.delete(sessions, sid)

    new_state =
      if new_sessions == %{} do
        Map.delete(state, project_path)
      else
        Map.put(state, project_path, new_sessions)
      end

    {:noreply, new_state}
  end

  defp put_in_nested(state, project_path, sid, session_state) do
    Map.update(state, project_path, %{sid => session_state}, &Map.put(&1, sid, session_state))
  end

  defp enrich(session) do
    Map.put(session, :stale, stale?(session))
  end

  defp stale?(%{status: status} = session) when status in @stale_candidate_statuses do
    ProcessLiveness.check(Map.get(session, :pid), Map.get(session, :process_start_time)) == :dead
  end

  defp stale?(_), do: false

  defp waiting_transition?(nil, %{status: @waiting}), do: true
  defp waiting_transition?(%{status: @waiting}, _), do: false
  defp waiting_transition?(_, %{status: @waiting}), do: true
  defp waiting_transition?(_, _), do: false
end
