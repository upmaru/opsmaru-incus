defmodule Opsmaru.Incus.InstancePlanReferenceTest do
  @moduledoc """
  The submitted request against the pinned Go request type, and the limits for
  memory and disk against the pinned size parser. That Incus treats an empty
  profile list as no profiles is read from its source (see the change's design),
  not tested here.
  """
  use ExUnit.Case, async: true
  alias Opsmaru.Incus.Operations.InstancePlan
  alias Opsmaru.TestSupport.{InstancePlanBackend, OperationsFixture}

  @driver Path.expand("../.integration/instance-plan-driver", __DIR__)
  @sizes ["1", "1024", "10B", "10 bytes"] ++
           ["512kB", "2MB", "3GB", "1TB", "1PB", "1EB"] ++
           ["512KiB", "2MiB", "3GiB", "1TiB", "1PiB", "7EiB"] ++
           ["0", "0GiB", "8EiB", "10EB", "9223372036854775807", "9223372036854775808"] ++
           ["50%", "", "GiB", "1 GiB", "1gib", "1.5GiB", "-1GiB", "1GiB\n"]

  setup do
    {output, status} =
      System.cmd(
        "mise",
        ["exec", "--", "go", "build", "-mod=readonly", "-o", @driver, "./instanceplan"],
        cd: Path.expand("reference", __DIR__),
        env: [{"GOTOOLCHAIN", "local"}],
        stderr_to_stdout: true
      )

    assert status == 0, output
    root = OperationsFixture.root()
    on_exit(fn -> File.rm_rf!(root) end)
    %{root: root}
  end

  defp native(root, input) do
    path = Path.join(root, "input.json")
    File.write!(path, Jason.encode!(input))
    {output, 0} = System.cmd(@driver, [path], stderr_to_stdout: true)
    Jason.decode!(output)
  end

  test "Incus decodes an explicitly empty profile list, also when a member forwards it", %{
    root: root
  } do
    backend = InstancePlanBackend.start(root)
    input = InstancePlanBackend.input()
    {:ok, prepared} = InstancePlan.prepare(input, backend.opts)
    {:ok, _} = InstancePlan.submit(prepared["plan"], prepared["digest"], backend.opts)
    [post] = InstancePlanBackend.writes(backend)
    sent = Jason.decode!(post.body)

    assert [planned, without] =
             native(root, %{"requests" => [sent, Map.delete(sent, "profiles")], "sizes" => []})[
               "requests"
             ]

    assert %{"nil_profiles" => false, "forwarded_nil_profiles" => false} = planned
    # A missing list is what makes Incus fall back to a profile.
    assert %{"nil_profiles" => true, "forwarded_nil_profiles" => true} = without

    # The pinned type knows every field that is sent, and changes none.
    for {field, value} <- Map.delete(sent, "source"),
        do: assert(planned["forwarded"][field] == value, field)

    assert Map.take(planned["forwarded"]["source"], Map.keys(sent["source"])) == sent["source"]
  end

  test "memory and disk sizes are read as the pinned parser reads them", %{root: root} do
    native = native(root, %{"requests" => [], "sizes" => @sizes})["sizes"]

    for value <- @sizes do
      disk = %{"type" => "disk", "path" => "/", "pool" => "default", "size" => value}
      config = %{"limits.memory" => value}
      plan = InstancePlanBackend.plan(%{"config" => config, "devices" => %{"root" => disk}})
      limits = InstancePlan.effects(plan)["limits"]
      assert limits["memory_bytes"] == native[value], value
      assert limits["disk_bytes"] == native[value], value
    end

    assert Enum.count(native, fn {_, bytes} -> bytes end) == 17
  end
end
