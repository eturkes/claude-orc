defmodule ClaudeOrc.StateFileTest do
  use ExUnit.Case, async: true

  alias ClaudeOrc.StateFile

  @v1 %{
    "schema_version" => 1,
    "session_id" => "abc",
    "project_dir" => "/p",
    "project_name" => "p",
    "cwd" => "/p",
    "transcript_path" => "/tmp/t.jsonl",
    "started_at" => "2026-05-18T00:00:00Z",
    "updated_at" => "2026-05-18T00:00:01Z",
    "status" => "waiting_for_user",
    "last_event" => "Notification",
    "last_event_at" => "2026-05-18T00:00:01Z",
    "model" => "claude-opus-4-7",
    "prompt_count" => 2,
    "last_prompt_preview" => "hello",
    "last_notification" => %{"type" => "permission_prompt", "message" => "ok?", "at" => "..."},
    "session_end_reason" => nil,
    "resumed_count" => 0,
    "pid" => 1234,
    "process_start_time" => 56_789
  }

  setup do
    tmp = Path.join(System.tmp_dir!(), "claude-orc-test-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)
    {:ok, dir: tmp}
  end

  test "parses a well-formed v1 file", %{dir: dir} do
    path = Path.join(dir, "abc.json")
    File.write!(path, Jason.encode!(@v1))

    assert {:ok, state} = StateFile.parse(path)
    assert state.session_id == "abc"
    assert state.status == "waiting_for_user"
    assert state.prompt_count == 2
    assert state.last_notification["type"] == "permission_prompt"
    assert state.pid == 1234
    assert state.process_start_time == 56_789
  end

  test "treats pid and process_start_time as nullable", %{dir: dir} do
    raw = Map.drop(@v1, ["pid", "process_start_time"])
    path = Path.join(dir, "abc.json")
    File.write!(path, Jason.encode!(raw))

    assert {:ok, state} = StateFile.parse(path)
    assert state.pid == nil
    assert state.process_start_time == nil
  end

  test "rejects unsupported schema version", %{dir: dir} do
    raw = Map.put(@v1, "schema_version", 2)
    path = Path.join(dir, "abc.json")
    File.write!(path, Jason.encode!(raw))

    assert {:error, {:unsupported_schema_version, 2}} = StateFile.parse(path)
  end

  test "rejects file missing schema_version", %{dir: dir} do
    raw = Map.drop(@v1, ["schema_version"])
    path = Path.join(dir, "abc.json")
    File.write!(path, Jason.encode!(raw))

    assert {:error, :missing_schema_version} = StateFile.parse(path)
  end

  test "returns a decode error on malformed JSON", %{dir: dir} do
    path = Path.join(dir, "abc.json")
    File.write!(path, "{not json")

    assert {:error, %Jason.DecodeError{}} = StateFile.parse(path)
  end

  test "returns a posix error for a missing file" do
    assert {:error, :enoent} = StateFile.parse("/nonexistent/path/abc.json")
  end
end
