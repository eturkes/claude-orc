defmodule Mix.Tasks.Orc.Status do
  @shortdoc "Print the current state of every watched Claude Code session"
  @moduledoc """
  Start the OTP application, wait briefly for the initial scan to complete,
  and print one row per session.

      mix orc.status

  Use `--projects PATH` to point at a non-default `projects.toml`.
  Returns a non-zero exit code only on internal error; an empty list is a
  successful no-op.
  """

  use Mix.Task

  @impl true
  def run(argv) do
    {opts, _, _} = OptionParser.parse(argv, strict: [projects: :string])

    if opts[:projects] do
      Application.put_env(:claude_orc, :projects_config, opts[:projects])
    end

    Mix.Task.run("app.start")

    # Give SessionMonitor processes a moment to populate via the initial scan.
    Process.sleep(250)

    case ClaudeOrc.Aggregator.snapshot() do
      snapshot when map_size(snapshot) == 0 ->
        Mix.shell().info("no sessions observed")

      snapshot ->
        snapshot
        |> Enum.sort_by(fn {path, _} -> path end)
        |> Enum.each(&print_project/1)
    end
  end

  defp print_project({project_path, sessions}) do
    Mix.shell().info("\n#{project_path}")

    sessions
    |> Map.values()
    |> Enum.sort_by(& &1.updated_at, :desc)
    |> Enum.each(&print_session/1)
  end

  defp print_session(s) do
    Mix.shell().info(
      "  [#{pad(status_label(s), 20)}] #{String.slice(s.session_id, 0, 8)}  " <>
        "updated=#{s.updated_at}  prompts=#{s.prompt_count}" <>
        notif_suffix(s.last_notification)
    )
  end

  defp status_label(%{status: status, stale: true}), do: "#{status} (stale)"
  defp status_label(%{status: status}), do: status

  defp notif_suffix(%{"type" => t}), do: "  notif=#{t}"
  defp notif_suffix(_), do: ""

  defp pad(str, n) when is_binary(str) do
    String.pad_trailing(str, n)
  end
end
