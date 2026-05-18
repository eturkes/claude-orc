defmodule ClaudeOrc.SessionMonitorTest do
  use ExUnit.Case, async: false

  alias ClaudeOrc.{Aggregator, SessionMonitor}

  setup do
    on_exit(fn ->
      Aggregator.snapshot()
      |> Enum.each(fn {project, sessions} ->
        Enum.each(sessions, fn {sid, _} -> Aggregator.session_gone(project, sid) end)
      end)

      :sys.get_state(Aggregator)
    end)

    project = %{path: "/tmp/sm-test-project", name: "sm-test-project"}
    state_dir = Path.join([project.path, ".claude", "state"])
    File.mkdir_p!(state_dir)

    watcher = self()
    mon_state = %SessionMonitor{project: project, state_dir: state_dir, watcher: watcher}

    session_state = %{
      schema_version: 1,
      session_id: "abc",
      project_dir: project.path,
      project_name: project.name,
      cwd: project.path,
      transcript_path: "",
      started_at: "",
      updated_at: "",
      status: "idle",
      last_event: "Stop",
      last_event_at: "",
      model: nil,
      prompt_count: 0,
      last_prompt_preview: nil,
      last_notification: nil,
      session_end_reason: nil,
      resumed_count: 0
    }

    Aggregator.session_update(project.path, session_state)
    :sys.get_state(Aggregator)

    {:ok, project: project, state_dir: state_dir, watcher: watcher, mon_state: mon_state}
  end

  for atom <- [:removed, :deleted, :renamed, :moved_from] do
    test "treats #{atom} event as session removal", %{
      project: project,
      state_dir: state_dir,
      watcher: watcher,
      mon_state: mon_state
    } do
      path = Path.join(state_dir, "abc.json")
      msg = {:file_event, watcher, {path, [unquote(atom)]}}

      {:noreply, ^mon_state} = SessionMonitor.handle_info(msg, mon_state)
      :sys.get_state(Aggregator)

      refute Map.has_key?(Aggregator.snapshot(), project.path)
    end
  end

  test "moved_to event publishes a fresh state file", %{
    state_dir: state_dir,
    watcher: watcher,
    mon_state: mon_state,
    project: project
  } do
    path = Path.join(state_dir, "fresh.json")

    File.write!(path, ~s|{
      "schema_version": 1,
      "session_id": "fresh",
      "project_dir": "#{project.path}",
      "project_name": "#{project.name}",
      "cwd": "#{project.path}",
      "transcript_path": "",
      "started_at": "",
      "updated_at": "",
      "status": "starting",
      "last_event": "SessionStart",
      "last_event_at": "",
      "model": null,
      "prompt_count": 0,
      "last_prompt_preview": null,
      "last_notification": null,
      "session_end_reason": null,
      "resumed_count": 0
    }|)

    msg = {:file_event, watcher, {path, [:moved_to]}}
    {:noreply, ^mon_state} = SessionMonitor.handle_info(msg, mon_state)
    :sys.get_state(Aggregator)

    snap = Aggregator.snapshot()
    assert get_in(snap, [project.path, "fresh"]).status == "starting"

    File.rm!(path)
  end

  test "non-json paths are ignored", %{watcher: watcher, mon_state: mon_state} do
    msg = {:file_event, watcher, {"/tmp/not-relevant.txt", [:deleted]}}
    {:noreply, ^mon_state} = SessionMonitor.handle_info(msg, mon_state)
    :sys.get_state(Aggregator)

    assert Aggregator.snapshot()[mon_state.project.path][~c"abc"] |> is_nil() == true
  end
end
