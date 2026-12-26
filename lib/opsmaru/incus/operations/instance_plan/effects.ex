defmodule Opsmaru.Incus.Operations.InstancePlan.Effects do
  @moduledoc false
  # What an expanded instance create touches, for a host's policy. Anything this
  # cannot read as a fixed amount is reported as unbounded.
  alias Opsmaru.Incus.Operations.Composite.Instances

  # Disk sources that Incus provides itself (internal/server/device/disk.go).
  @internal_sources ["tmpfs:", "tmpfs-overlay:", "cloud-init:config", "agent:config"]

  # shared/units/units.go, ParseByteSizeString.
  @units %{
    "" => 1,
    "B" => 1,
    " bytes" => 1,
    "kB" => 1000,
    "MB" => 1000 ** 2,
    "GB" => 1000 ** 3,
    "TB" => 1000 ** 4,
    "PB" => 1000 ** 5,
    "EB" => 1000 ** 6,
    "KiB" => 1024,
    "MiB" => 1024 ** 2,
    "GiB" => 1024 ** 3,
    "TiB" => 1024 ** 4,
    "PiB" => 1024 ** 5,
    "EiB" => 1024 ** 6
  }
  @max_int64 9_223_372_036_854_775_807

  def derive(plan, config, devices) do
    restricted = Instances.restricted(%{"config" => config, "devices" => devices})

    %{
      "project" => plan["project"],
      "image" => Map.take(plan["image"], ["remote", "fingerprint"]),
      "instance_type" => plan["type"],
      "profiles" => Enum.map(plan["profiles"], & &1["name"]),
      "networks" => networks(devices),
      "config" =>
        for {key, _} <- Enum.sort(config) do
          %{"key" => key, "restricted" => {:config, key} in restricted}
        end,
      "devices" =>
        for {name, device} <- Enum.sort(devices) do
          %{
            "name" => name,
            "type" => Map.get(device, "type", ""),
            "host_path" => host_path(device),
            "restricted" => {:device, name} in restricted
          }
        end,
      "limits" => %{"cpu" => cpu(config["limits.cpu"]), "memory_bytes" => memory(config)}
    }
  end

  # A nic can also join a managed network by naming its bridge as `parent`.
  defp networks(devices) do
    for({_, device} <- devices, key <- ["network", "parent"], name = device[key], do: name)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp host_path(%{"type" => "disk", "source" => source} = device) do
    cond do
      source in @internal_sources or String.starts_with?(source, ["ceph:", "cephfs:"]) -> nil
      Map.has_key?(device, "pool") and not String.starts_with?(source, "/") -> nil
      true -> source
    end
  end

  defp host_path(%{"type" => "unix-" <> _} = device), do: device["source"] || device["path"]

  # A proxy listens on the host unless `bind` names the instance, and then
  # connects on the host instead.
  defp host_path(%{"type" => "proxy"} = device) do
    side = if Map.get(device, "bind", "host") == "host", do: "listen", else: "connect"

    case device[side] do
      "unix:" <> path -> path
      _ -> nil
    end
  end

  defp host_path(_), do: nil

  defp cpu(nil), do: nil

  defp cpu(value) do
    cond do
      value =~ ~r/\A[0-9]+\z/ -> positive(String.to_integer(value))
      String.contains?(value, "=") -> topology(value)
      true -> cpu_set(value)
    end
  end

  # Incus refuses a set that lists a CPU twice, so the sizes add up.
  defp cpu_set(value) do
    sizes =
      for part <- String.split(value, ",") do
        case Regex.run(~r/\A([0-9]+)(?:-([0-9]+))?\z/, part, capture: :all_but_first) do
          [_] -> 1
          [low, high] -> String.to_integer(high) - String.to_integer(low) + 1
          nil -> 0
        end
      end

    if Enum.all?(sizes, &(&1 > 0)), do: positive(Enum.sum(sizes))
  end

  defp topology(value) do
    counts =
      for part <- String.split(value, ",") do
        case Regex.run(~r/\A\s*(sockets|cores|threads)\s*=\s*([0-9]+)\s*\z/, part) do
          [_, name, count] -> {name, String.to_integer(count)}
          nil -> {:invalid, 0}
        end
      end

    if Enum.uniq_by(counts, &elem(&1, 0)) == counts,
      do: positive(Enum.product_by(counts, &elem(&1, 1)))
  end

  # A soft limit can be exceeded while the host has memory to spare.
  defp memory(%{"limits.memory.enforce" => "soft"}), do: nil

  defp memory(%{"limits.memory" => value}) do
    with [_, amount, unit] <- Regex.run(~r/\A([0-9]+)(.*)\z/s, value),
         %{^unit => factor} <- @units do
      positive(String.to_integer(amount) * factor)
    else
      _ -> nil
    end
  end

  defp memory(_), do: nil

  # Incus holds amounts as 64-bit integers.
  defp positive(amount), do: if(amount in 1..@max_int64, do: amount)
end
