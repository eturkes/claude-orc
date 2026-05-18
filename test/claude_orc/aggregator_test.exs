defmodule ClaudeOrc.AggregatorTest do
  use ExUnit.Case, async: false

  alias ClaudeOrc.Aggregator

  setup do
    # The application starts the aggregator and notifier. Reset between tests
    # by replaying gone-events for everything we added.
    on_exit(fn ->
      Aggregator.snapshot()
      |> Enum.each(fn {project, sessions} ->
        Enum.each(sessions, fn {sid, _} -> Aggregator.session_gone(project, sid) end)
      end)

      # cast queue drain
      :sys.get_state(Aggregator)
    end)

    :ok
  end

  defp session(sid, status, overrides \\ %{}) do
    Map.merge(
      %{
        schema_version: 1,
        session_id: sid,
        project_dir: "/p",
        project_name: "p",
        cwd: "/p",
        transcript_path: "",
        started_at: "",
        updated_at: "",
        status: status,
        last_event: "Stop",
        last_event_at: "",
        model: nil,
        prompt_count: 0,
        last_prompt_preview: nil,
        last_notification: nil,
        session_end_reason: nil,
        resumed_count: 0
      },
      overrides
    )
  end

  test "snapshot stores updates by project + session" do
    # Use synthetic project keys to avoid colliding with whatever the running
    # application already scanned in from the user's projects.toml.
    Aggregator.session_update("/p1", session("s1", "starting"))
    Aggregator.session_update("/p1", session("s2", "idle"))
    Aggregator.session_update("/p2", session("s3", "processing"))

    snap = Aggregator.snapshot()
    assert Map.has_key?(snap, "/p1")
    assert Map.has_key?(snap, "/p2")
    assert map_size(snap["/p1"]) == 2
    assert snap["/p2"]["s3"].status == "processing"
  end

  test "session_gone removes the entry, and an empty project map is pruned" do
    Aggregator.session_update("/p1", session("s1", "idle"))
    Aggregator.session_gone("/p1", "s1")

    snap = Aggregator.snapshot()
    refute Map.has_key?(snap, "/p1")
  end

  test "transitions overwrite older snapshots for the same session" do
    Aggregator.session_update("/p", session("s", "starting"))
    Aggregator.session_update("/p", session("s", "idle"))

    assert Aggregator.snapshot()["/p"]["s"].status == "idle"
  end

  describe "stale enrichment in snapshot/0" do
    test "marks stale when processing + recorded pid+start_time mismatch a live process" do
      live_pid = os_pid()
      {:ok, real_start} = ClaudeOrc.ProcessLiveness.read_start_time(live_pid)

      Aggregator.session_update(
        "/stale-p",
        session("s-stale", "processing", %{pid: live_pid, process_start_time: real_start + 1})
      )

      assert Aggregator.snapshot()["/stale-p"]["s-stale"].stale == true
    end

    test "never marks idle or waiting_for_user as stale even with a dead pid" do
      Aggregator.session_update(
        "/idle-p",
        session("s-idle", "idle", %{pid: 2_147_483_646, process_start_time: 1})
      )

      Aggregator.session_update(
        "/wait-p",
        session("s-wait", "waiting_for_user", %{pid: 2_147_483_646, process_start_time: 1})
      )

      snap = Aggregator.snapshot()
      assert snap["/idle-p"]["s-idle"].stale == false
      assert snap["/wait-p"]["s-wait"].stale == false
    end

    test "treats nil pid as not stale (unknown liveness must not be reported dead)" do
      Aggregator.session_update(
        "/nil-p",
        session("s-nil", "processing", %{pid: nil, process_start_time: nil})
      )

      assert Aggregator.snapshot()["/nil-p"]["s-nil"].stale == false
    end

    test "marks our own live pid as not stale even when processing" do
      live_pid = os_pid()
      {:ok, start} = ClaudeOrc.ProcessLiveness.read_start_time(live_pid)

      Aggregator.session_update(
        "/live-p",
        session("s-live", "processing", %{pid: live_pid, process_start_time: start})
      )

      assert Aggregator.snapshot()["/live-p"]["s-live"].stale == false
    end
  end

  defp os_pid, do: System.pid() |> String.to_integer()
end
