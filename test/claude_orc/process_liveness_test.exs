defmodule ClaudeOrc.ProcessLivenessTest do
  use ExUnit.Case, async: true

  alias ClaudeOrc.ProcessLiveness

  @moduletag :linux

  describe "check/2" do
    test "returns :unknown when pid is nil" do
      assert ProcessLiveness.check(nil, 12_345) == :unknown
    end

    test "returns :unknown when start_time is nil" do
      assert ProcessLiveness.check(1, nil) == :unknown
    end

    test "returns :alive for our own OS pid + start_time" do
      pid = os_pid()
      {:ok, start_time} = ProcessLiveness.read_start_time(pid)
      assert ProcessLiveness.check(pid, start_time) == :alive
    end

    test "returns :dead when start_time mismatches a live pid" do
      pid = os_pid()
      {:ok, real} = ProcessLiveness.read_start_time(pid)
      bogus = real + 999_999
      assert ProcessLiveness.check(pid, bogus) == :dead
    end

    test "returns :dead for a pid that does not exist" do
      # /proc/sys/kernel/pid_max is typically ~4M; anything above it cannot exist.
      dead_pid = 2_147_483_646
      assert ProcessLiveness.check(dead_pid, 1) == :dead
    end
  end

  describe "read_start_time/1" do
    test "returns an integer for our own pid" do
      assert {:ok, ticks} = ProcessLiveness.read_start_time(os_pid())
      assert is_integer(ticks)
      assert ticks > 0
    end

    test "returns {:error, :enoent} for a nonexistent pid" do
      assert {:error, :enoent} = ProcessLiveness.read_start_time(2_147_483_646)
    end
  end

  defp os_pid do
    System.pid() |> String.to_integer()
  end
end
