defmodule ClaudeOrcTest do
  use ExUnit.Case, async: false

  test "sessions/0 returns a map" do
    assert is_map(ClaudeOrc.sessions())
  end
end
