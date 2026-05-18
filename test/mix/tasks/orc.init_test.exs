defmodule Mix.Tasks.Orc.InitTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureIO

  @templates_dir Path.expand("../../../templates", __DIR__)

  setup do
    tmp = Path.join(System.tmp_dir!(), "orc-init-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)
    {:ok, tmp: tmp}
  end

  defp run(argv), do: capture_io(fn -> Mix.Tasks.Orc.Init.run(argv) end)

  test "seeds the full baseline tree into a fresh directory", %{tmp: tmp} do
    target = Path.join(tmp, "newproj")
    output = run([target])

    assert output =~ "seeded"
    assert output =~ target

    for rel <- [
          "CLAUDE.md",
          ".gitignore",
          ".claude/settings.json",
          ".claude/tools/memory-index.py",
          ".claude/tools/state-cleanup.py",
          ".claude/tools/state-writer.py",
          ".claude/memory/README.md",
          ".claude/memory/TEMPLATE.md",
          ".claude/memory/index.json",
          ".claude/memory/conventions/.gitkeep",
          ".claude/memory/decisions/.gitkeep",
          ".claude/memory/gotchas/.gitkeep",
          ".claude/memory/lessons/.gitkeep",
          ".claude/memory/todo/.gitkeep",
          ".claude/memory/session-log/.gitkeep",
          ".claude/memory/archive/.gitkeep"
        ] do
      assert File.exists?(Path.join(target, rel)), "expected #{rel} to exist"
    end
  end

  test "copied files match templates byte-for-byte", %{tmp: tmp} do
    target = Path.join(tmp, "newproj")
    run([target])

    for rel <- [
          "CLAUDE.md",
          ".gitignore",
          ".claude/settings.json",
          ".claude/tools/memory-index.py",
          ".claude/tools/state-cleanup.py",
          ".claude/tools/state-writer.py",
          ".claude/memory/README.md",
          ".claude/memory/TEMPLATE.md"
        ] do
      src = Path.join(@templates_dir, rel)
      dst = Path.join(target, rel)
      assert File.read!(src) == File.read!(dst), "content mismatch for #{rel}"
    end
  end

  test "index.json is a valid empty registry", %{tmp: tmp} do
    target = Path.join(tmp, "newproj")
    run([target])

    parsed = target |> Path.join(".claude/memory/index.json") |> File.read!() |> Jason.decode!()
    assert parsed == %{"entries" => []}
  end

  test "python tools are executable", %{tmp: tmp} do
    target = Path.join(tmp, "newproj")
    run([target])

    for tool <- ["memory-index.py", "state-cleanup.py", "state-writer.py"] do
      path = Path.join([target, ".claude", "tools", tool])
      %File.Stat{mode: mode} = File.stat!(path)
      # owner-execute bit must be set
      assert Bitwise.band(mode, 0o100) == 0o100, "#{tool} not executable"
    end
  end

  test "refuses to clobber existing files without --force", %{tmp: tmp} do
    target = Path.join(tmp, "newproj")
    File.mkdir_p!(target)
    File.write!(Path.join(target, "CLAUDE.md"), "preexisting\n")

    assert_raise Mix.Error, ~r/refusing to overwrite/, fn ->
      capture_io(fn -> Mix.Tasks.Orc.Init.run([target]) end)
    end

    # untouched
    assert File.read!(Path.join(target, "CLAUDE.md")) == "preexisting\n"
  end

  test "--force overwrites existing files", %{tmp: tmp} do
    target = Path.join(tmp, "newproj")
    File.mkdir_p!(target)
    File.write!(Path.join(target, "CLAUDE.md"), "preexisting\n")

    run([target, "--force"])

    expected = File.read!(Path.join(@templates_dir, "CLAUDE.md"))
    assert File.read!(Path.join(target, "CLAUDE.md")) == expected
  end

  test "leaves unrelated files in the target untouched", %{tmp: tmp} do
    target = Path.join(tmp, "newproj")
    File.mkdir_p!(target)
    File.write!(Path.join(target, "OWN.md"), "keep me\n")

    run([target])

    assert File.read!(Path.join(target, "OWN.md")) == "keep me\n"
    assert File.exists?(Path.join(target, "CLAUDE.md"))
  end

  test "--register appends a [[project]] block with basename name", %{tmp: tmp} do
    target = Path.join(tmp, "newproj")
    projects = Path.join(tmp, "projects.toml")

    run([target, "--register", "--projects", projects])

    {:ok, decoded} = Toml.decode_file(projects)
    assert [%{"path" => path, "name" => "newproj"}] = decoded["project"]
    assert path == target
  end

  test "--name overrides the registered friendly name", %{tmp: tmp} do
    target = Path.join(tmp, "newproj")
    projects = Path.join(tmp, "projects.toml")

    run([target, "--register", "--projects", projects, "--name", "pretty-name"])

    {:ok, decoded} = Toml.decode_file(projects)
    assert [%{"name" => "pretty-name"}] = decoded["project"]
  end

  test "--register appends to a projects.toml with existing entries", %{tmp: tmp} do
    projects = Path.join(tmp, "projects.toml")

    File.write!(projects, """
    [[project]]
    path = "/some/other/project"
    """)

    target = Path.join(tmp, "newproj")
    run([target, "--register", "--projects", projects])

    {:ok, decoded} = Toml.decode_file(projects)
    paths = decoded["project"] |> Enum.map(& &1["path"])
    assert "/some/other/project" in paths
    assert target in paths
  end

  test "--register is idempotent for the same path", %{tmp: tmp} do
    target = Path.join(tmp, "newproj")
    projects = Path.join(tmp, "projects.toml")

    run([target, "--register", "--projects", projects])
    output2 = run([target, "--register", "--projects", projects, "--force"])

    assert output2 =~ "already registered"

    {:ok, decoded} = Toml.decode_file(projects)
    assert length(decoded["project"]) == 1
  end

  test "creates the projects file directory if missing", %{tmp: tmp} do
    target = Path.join(tmp, "newproj")
    projects = Path.join([tmp, "nested", "dir", "projects.toml"])

    run([target, "--register", "--projects", projects])

    assert File.exists?(projects)
  end

  test "rejects --name with a TOML-unsafe character", %{tmp: tmp} do
    target = Path.join(tmp, "newproj")
    projects = Path.join(tmp, "projects.toml")

    assert_raise Mix.Error, ~r/unsupported character/, fn ->
      capture_io(fn ->
        Mix.Tasks.Orc.Init.run([
          target,
          "--register",
          "--projects",
          projects,
          "--name",
          "bad\"name"
        ])
      end)
    end
  end

  test "raises with usage message when no path given" do
    assert_raise Mix.Error, ~r/usage:/, fn ->
      capture_io(fn -> Mix.Tasks.Orc.Init.run([]) end)
    end
  end
end
