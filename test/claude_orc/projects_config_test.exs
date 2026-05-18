defmodule ClaudeOrc.ProjectsConfigTest do
  use ExUnit.Case, async: true

  alias ClaudeOrc.ProjectsConfig

  setup do
    tmp = Path.join(System.tmp_dir!(), "claude-orc-cfg-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)
    {:ok, dir: tmp}
  end

  test "treats a missing file as zero projects" do
    assert {:ok, []} = ProjectsConfig.load("/nope.toml")
  end

  test "parses [[project]] blocks", %{dir: dir} do
    path = Path.join(dir, "projects.toml")

    File.write!(path, """
    [[project]]
    path = "/abs/path/one"

    [[project]]
    path = "/abs/path/two"
    name = "two-pretty"
    """)

    {:ok, projects} = ProjectsConfig.load(path)
    assert length(projects) == 2

    [a, b] = projects
    assert a.path == "/abs/path/one"
    assert a.name == "one"
    assert b.path == "/abs/path/two"
    assert b.name == "two-pretty"
  end

  test "ignores entries without a path", %{dir: dir} do
    path = Path.join(dir, "projects.toml")

    File.write!(path, """
    [[project]]
    path = "/abs/path/keep"

    [[project]]
    name = "skip-me"
    """)

    {:ok, projects} = ProjectsConfig.load(path)
    assert [%{name: "keep"}] = projects
  end
end
