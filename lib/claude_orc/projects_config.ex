defmodule ClaudeOrc.ProjectsConfig do
  @moduledoc """
  Load the user-managed `projects.toml` listing every project this dashboard
  watches. Format:

      [[project]]
      path = "/absolute/path/to/project"
      name = "optional override"   # defaults to basename(path)

  Missing config file is not an error; the registry simply runs with zero
  watched projects. Use `mix orc.status` to confirm what was loaded.
  """

  @type project :: %{path: String.t(), name: String.t()}

  @spec default_path() :: Path.t()
  def default_path do
    Application.get_env(:claude_orc, :projects_config) ||
      Path.expand("~/.config/claude-orc/projects.toml")
  end

  @spec load(Path.t() | nil) :: {:ok, [project()]} | {:error, term()}
  def load(path \\ nil) do
    path = path || default_path()

    cond do
      not File.exists?(path) -> {:ok, []}
      true -> parse(path)
    end
  end

  defp parse(path) do
    with {:ok, decoded} <- Toml.decode_file(path) do
      projects =
        decoded
        |> Map.get("project", [])
        |> Enum.map(&normalize/1)
        |> Enum.filter(& &1)

      {:ok, projects}
    end
  end

  defp normalize(%{"path" => path} = entry) when is_binary(path) do
    expanded = Path.expand(path)
    name = entry["name"] || Path.basename(expanded)
    %{path: expanded, name: name}
  end

  defp normalize(_), do: nil
end
