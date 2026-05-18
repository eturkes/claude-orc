defmodule Mix.Tasks.Orc.Init do
  @shortdoc "Seed a new Claude Code project from the orc baseline"
  @moduledoc """
  Copy the bundled `templates/` tree into `<path>`, optionally registering the
  new project with the dashboard.

      mix orc.init PATH [--name NAME] [--register] [--projects FILE] [--force]

  Templates include `CLAUDE.md`, `.gitignore`, `.claude/settings.json`, the
  three Python lifecycle hooks under `.claude/tools/`, and the memory scaffold
  (`README.md`, `TEMPLATE.md`, empty `index.json`, subdir `.gitkeep` markers).

  Options:

    * `--name NAME` — friendly project name used when `--register`. Defaults to
      `Path.basename(PATH)`.
    * `--register` — append a `[[project]]` block to the projects file.
    * `--projects FILE` — projects file to read/write (default
      `~/.config/claude-orc/projects.toml`).
    * `--force` — overwrite existing target files instead of aborting.

  Without `--force`, init refuses if any file in the template tree already
  exists in the target. With `--force`, individual files are overwritten;
  unrelated files in the target are left untouched.
  """

  use Mix.Task

  alias ClaudeOrc.ProjectsConfig

  @templates_dir Path.expand("../../../templates", __DIR__)

  @impl true
  def run(argv) do
    {opts, args, _} =
      OptionParser.parse(argv,
        strict: [
          name: :string,
          register: :boolean,
          projects: :string,
          force: :boolean
        ]
      )

    target =
      case args do
        [path] ->
          Path.expand(path)

        _ ->
          Mix.raise(
            "usage: mix orc.init PATH [--name NAME] [--register] [--projects FILE] [--force]"
          )
      end

    unless File.dir?(@templates_dir) do
      Mix.raise("templates dir missing: #{@templates_dir}")
    end

    force = opts[:force] == true
    File.mkdir_p!(target)

    copied = copy_tree(@templates_dir, target, force)
    chmod_tools(target)

    Mix.shell().info(
      "orc.init: seeded #{length(copied)} files into #{target}"
    )

    if opts[:register] do
      name = opts[:name] || Path.basename(target)
      projects_file = projects_file(opts)
      register_project(projects_file, target, name)
    end

    :ok
  end

  defp copy_tree(src, dst, force) do
    src
    |> Path.join("**")
    |> Path.wildcard(match_dot: true)
    |> Enum.reduce([], fn entry, acc ->
      rel = Path.relative_to(entry, src)
      target = Path.join(dst, rel)

      cond do
        File.dir?(entry) ->
          File.mkdir_p!(target)
          acc

        File.exists?(target) and not force ->
          Mix.raise("orc.init: refusing to overwrite #{target} (use --force)")

        true ->
          File.mkdir_p!(Path.dirname(target))
          File.cp!(entry, target)
          [rel | acc]
      end
    end)
  end

  defp chmod_tools(target) do
    tools_dir = Path.join([target, ".claude", "tools"])

    case File.ls(tools_dir) do
      {:ok, names} ->
        for name <- names, String.ends_with?(name, ".py") do
          File.chmod!(Path.join(tools_dir, name), 0o755)
        end

      _ ->
        :ok
    end
  end

  defp projects_file(opts) do
    opts[:projects] || Path.expand("~/.config/claude-orc/projects.toml")
  end

  defp register_project(path, project_dir, name) do
    validate_toml_safe!("path", project_dir)
    validate_toml_safe!("name", name)

    File.mkdir_p!(Path.dirname(path))

    {:ok, existing_projects} = ProjectsConfig.load(path)

    if Enum.any?(existing_projects, fn p -> p.path == project_dir end) do
      Mix.shell().info("orc.init: #{project_dir} already registered in #{path}")
    else
      append_project_block(path, project_dir, name)
      Mix.shell().info("orc.init: registered '#{name}' in #{path}")
    end
  end

  defp append_project_block(path, project_dir, name) do
    existing = if File.exists?(path), do: File.read!(path), else: ""

    separator =
      cond do
        existing == "" -> ""
        String.ends_with?(existing, "\n\n") -> ""
        String.ends_with?(existing, "\n") -> "\n"
        true -> "\n\n"
      end

    block = """
    [[project]]
    path = "#{project_dir}"
    name = "#{name}"
    """

    File.write!(path, existing <> separator <> block)
  end

  defp validate_toml_safe!(label, value) do
    if String.contains?(value, ["\"", "\\"]) do
      Mix.raise(
        "orc.init: #{label} #{inspect(value)} contains an unsupported character " <>
          "(double-quote or backslash); pass a simpler --name or rename the directory"
      )
    end
  end
end
