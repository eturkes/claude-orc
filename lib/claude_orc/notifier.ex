defmodule ClaudeOrc.Notifier do
  @moduledoc """
  Fires a desktop notification (`notify-send`) when any session transitions
  into `waiting_for_user`. Pure shell-out; no LLM in the loop. If `notify-send`
  is absent (headless / non-Linux), logs at info level instead.
  """

  use GenServer

  require Logger

  @spec start_link(term()) :: GenServer.on_start()
  def start_link(_), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  @spec notify_waiting(map()) :: :ok
  def notify_waiting(session_state), do: GenServer.cast(__MODULE__, {:waiting, session_state})

  @impl true
  def init(_) do
    notify_send = System.find_executable("notify-send")
    {:ok, %{notify_send: notify_send}}
  end

  @impl true
  def handle_cast({:waiting, session_state}, %{notify_send: nil} = s) do
    Logger.info("[claude-orc] #{summary(session_state)}")
    {:noreply, s}
  end

  def handle_cast({:waiting, session_state}, %{notify_send: bin} = s) do
    title = "claude-orc: #{session_state.project_name} waiting"
    body = body_for(session_state)

    Task.start(fn ->
      System.cmd(bin, ["--app-name=claude-orc", "--urgency=normal", title, body],
        stderr_to_stdout: true
      )
    end)

    {:noreply, s}
  end

  defp summary(session_state) do
    "#{session_state.project_name} session #{short(session_state.session_id)} waiting for user"
  end

  defp body_for(session_state) do
    case session_state.last_notification do
      %{"message" => msg} when is_binary(msg) and msg != "" -> msg
      _ -> "session #{short(session_state.session_id)} needs you"
    end
  end

  defp short(id) when is_binary(id), do: String.slice(id, 0, 8)
  defp short(_), do: "?"
end
