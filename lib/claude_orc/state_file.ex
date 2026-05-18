defmodule ClaudeOrc.StateFile do
  @moduledoc """
  Pure parsing of a per-session state JSON file written by
  `state-writer.py`. The schema contract lives in
  `orc/.claude/memory/decisions/2026-05-18-state-schema-v1.md`. Only
  `schema_version == 1` is supported; any other value returns
  `{:error, {:unsupported_schema_version, n}}`.
  """

  @supported_schema_version 1

  @type session_state :: %{
          schema_version: pos_integer(),
          session_id: String.t(),
          project_dir: String.t(),
          project_name: String.t(),
          cwd: String.t(),
          transcript_path: String.t(),
          started_at: String.t(),
          updated_at: String.t(),
          status: String.t(),
          last_event: String.t(),
          last_event_at: String.t(),
          model: String.t() | nil,
          prompt_count: non_neg_integer(),
          last_prompt_preview: String.t() | nil,
          last_notification: map() | nil,
          session_end_reason: String.t() | nil,
          resumed_count: non_neg_integer(),
          pid: integer() | nil,
          process_start_time: integer() | nil
        }

  @spec parse(Path.t()) :: {:ok, session_state()} | {:error, term()}
  def parse(path) do
    with {:ok, body} <- File.read(path),
         {:ok, raw} <- Jason.decode(body),
         {:ok, normalized} <- normalize(raw) do
      {:ok, normalized}
    end
  end

  defp normalize(%{"schema_version" => @supported_schema_version} = raw) do
    {:ok,
     %{
       schema_version: raw["schema_version"],
       session_id: raw["session_id"] || "",
       project_dir: raw["project_dir"] || "",
       project_name: raw["project_name"] || "",
       cwd: raw["cwd"] || "",
       transcript_path: raw["transcript_path"] || "",
       started_at: raw["started_at"] || "",
       updated_at: raw["updated_at"] || "",
       status: raw["status"] || "starting",
       last_event: raw["last_event"] || "",
       last_event_at: raw["last_event_at"] || "",
       model: raw["model"],
       prompt_count: raw["prompt_count"] || 0,
       last_prompt_preview: raw["last_prompt_preview"],
       last_notification: raw["last_notification"],
       session_end_reason: raw["session_end_reason"],
       resumed_count: raw["resumed_count"] || 0,
       pid: raw["pid"],
       process_start_time: raw["process_start_time"]
     }}
  end

  defp normalize(%{"schema_version" => v}), do: {:error, {:unsupported_schema_version, v}}
  defp normalize(_), do: {:error, :missing_schema_version}
end
