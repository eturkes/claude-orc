defmodule ClaudeOrc.ProcessLiveness do
  @moduledoc """
  Linux-only deterministic check for whether a recorded `(pid, start_time)`
  pair still corresponds to a live process on this host. Uses `/proc/<pid>/stat`
  field 22 (`starttime`, clock ticks since boot); pairing the PID with starttime
  defends against PID reuse, so a match is a definitive "alive" answer and a
  mismatch (or `ENOENT`) is a definitive "dead" answer.

  Returns `:unknown` whenever the input is incomplete (either field nil) or the
  host has no readable `/proc` — never let `:unknown` get reported as `:dead`,
  since absence of evidence is not evidence of death.

  Schema contract: `pid` and `process_start_time` are additive nullable fields
  on schema v1, populated by `orc/.claude/tools/state-writer.py` on every event.
  """

  @type liveness :: :alive | :dead | :unknown

  @spec check(pid :: integer() | nil, start_time :: integer() | nil) :: liveness()
  def check(nil, _), do: :unknown
  def check(_, nil), do: :unknown

  def check(pid, expected_start_time)
      when is_integer(pid) and is_integer(expected_start_time) do
    case read_start_time(pid) do
      {:ok, ^expected_start_time} -> :alive
      {:ok, _other} -> :dead
      {:error, :enoent} -> :dead
      {:error, _} -> :unknown
    end
  end

  @doc """
  Read field 22 (`starttime`) from `/proc/<pid>/stat`.

  The `comm` field (field 2) is parenthesized and may itself contain `)`
  characters, so the canonical parse is to slice from the LAST `)` in the line
  and split the remainder; field 22 lives at index (22 - 3) = 19 in that list.
  """
  @spec read_start_time(integer()) :: {:ok, integer()} | {:error, term()}
  def read_start_time(pid) when is_integer(pid) do
    with {:ok, body} <- File.read("/proc/#{pid}/stat"),
         {:ok, after_comm} <- split_after_comm(body),
         fields = String.split(after_comm, " ", trim: true),
         true <- length(fields) >= 20 || {:error, :short_stat_line},
         start_time_str = Enum.at(fields, 19),
         {start_time, ""} <- Integer.parse(start_time_str) do
      {:ok, start_time}
    else
      {:error, _} = err -> err
      :error -> {:error, :unparseable_start_time}
      {_, _rest} -> {:error, :unparseable_start_time}
      false -> {:error, :short_stat_line}
    end
  end

  defp split_after_comm(body) do
    case :binary.matches(body, ")") do
      [] ->
        {:error, :no_comm_close_paren}

      matches ->
        {rparen, _len} = List.last(matches)
        # skip ") "
        {:ok, binary_part(body, rparen + 2, byte_size(body) - rparen - 2)}
    end
  end
end
