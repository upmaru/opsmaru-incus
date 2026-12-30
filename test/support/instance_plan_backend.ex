defmodule Opsmaru.TestSupport.InstancePlanBackend do
  @moduledoc """
  A scripted Incus whose images, aliases and profiles tests can change between
  preparation and submission. It records every request; nothing is created.
  """
  import ExUnit.Callbacks, only: [start_supervised!: 2]
  alias Opsmaru.Incus.Operations.InstancePlan
  alias Opsmaru.TestSupport.{OperationsFixture, OperationsHost}

  import OperationsFixture, only: [sync: 1, native_error: 2, accepted: 1, operation: 2]

  @uuid "01234567-89ab-cdef-0123-456789abcdef"
  @approved String.duplicate("a", 63) <> "1"
  @other String.duplicate("a", 63) <> "2"

  def uuid, do: @uuid
  @doc "The image that alias `web` points to at first."
  def approved, do: @approved
  @doc "An image with nearly the same fingerprint."
  def other, do: @other

  def input,
    do: %{
      "project" => "agents",
      "name" => "web",
      "image" => %{"alias" => "web"},
      "profiles" => ["base", "app"],
      "config" => %{"limits.cpu" => "2"},
      "devices" => %{},
      "start" => true
    }

  def image(fingerprint, extra \\ %{}),
    do:
      Map.merge(
        %{
          "fingerprint" => fingerprint,
          "type" => "container",
          "properties" => %{"os" => "Fixture"},
          "profiles" => ["default"]
        },
        extra
      )

  @doc """
  Options: `:state` merges into the backend's state, `:post` answers creates,
  `:caller` merges into the caller map and `:connection` into the connection.
  """
  def start(root, opts \\ []) do
    state = Map.merge(state(), Keyword.get(opts, :state, %{}))
    agent = start_supervised!({Agent, fn -> state end}, id: make_ref())
    post = Keyword.get(opts, :post, fn _ -> accepted(@uuid) end)

    fixture =
      OperationsFixture.start(
        root,
        :gen_tcp,
        fn request ->
          answer(request.method, segments(request), Agent.get(agent, & &1), fn ->
            post.(request)
          end)
        end,
        Keyword.take(opts, [:timeout, :connection])
      )

    caller =
      Map.merge(
        %{binding: {fixture.connection, fixture.context}},
        Keyword.get(opts, :caller, %{})
      )

    %{
      fixture: fixture,
      agent: agent,
      caller: caller,
      opts: [host: OperationsHost, caller: caller, scopes: ["incus.write"]]
    }
  end

  @doc "Change what the backend holds under `path`."
  def change(%{agent: agent}, path, value), do: Agent.update(agent, &put_in(&1, path, value))

  def requests(%{fixture: fixture}), do: OperationsFixture.requests(fixture)

  def writes(backend), do: Enum.reject(requests(backend), &(&1.method in ["GET", "HEAD"]))

  @doc "A plan as `prepare/2` returns it, for tests that need no backend."
  def plan(changes \\ %{}),
    do:
      Map.merge(
        %{
          "format" => "opsmaru-incus/instance-create-plan/1",
          "operation" => "incus_instance_create",
          "project" => "agents",
          "name" => "web",
          "type" => "container",
          "image" => %{"remote" => "local", "fingerprint" => @approved},
          "profiles" => [],
          "config" => %{},
          "devices" => %{},
          "description" => "",
          "ephemeral" => false,
          "start" => false
        },
        changes
      )

  def submit(plan, opts), do: InstancePlan.submit(plan, InstancePlan.digest(plan), opts)

  defp state,
    do: %{
      aliases: %{"web" => @approved},
      images: %{@approved => image(@approved), @other => image(@other)},
      profiles: %{
        "default" => %{
          "config" => %{"user.source" => "default"},
          "devices" => %{"root" => %{"type" => "disk", "path" => "/", "pool" => "default"}}
        },
        "base" => %{
          "config" => %{"limits.cpu" => "8", "limits.memory" => "1GiB", "user.layer" => "base"},
          "devices" => %{
            "root" => %{"type" => "disk", "path" => "/", "pool" => "default", "size" => "2GiB"},
            "eth0" => %{"type" => "nic", "network" => "agents0", "name" => "eth0"}
          }
        },
        "app" => %{
          "config" => %{"user.layer" => "app"},
          "devices" => %{"root" => %{"type" => "disk", "path" => "/", "pool" => "fast"}}
        }
      }
    }

  defp segments(request),
    do: request |> OperationsFixture.path() |> String.split("/", trim: true) |> Enum.drop(1)

  defp answer("GET", ["images", "aliases", name], state, _post) do
    case state.aliases do
      %{^name => target} -> sync(%{"name" => name, "target" => target, "type" => "container"})
      _ -> native_error(404, "Image alias not found")
    end
  end

  defp answer("GET", ["images", prefix], state, _post) do
    case Enum.filter(state.images, fn {id, _} -> String.starts_with?(id, prefix) end) do
      [{_, image}] -> sync(image)
      [] -> native_error(404, "Image not found")
      _ -> native_error(400, "More than one image matches")
    end
  end

  defp answer("GET", ["profiles", name], state, _post) do
    case state.profiles do
      %{^name => profile} -> sync(Map.put(profile, "name", name))
      _ -> native_error(404, "Profile not found")
    end
  end

  defp answer("GET", ["operations", @uuid, "wait"], _state, _post),
    do: sync(operation(@uuid, 200))

  defp answer("GET", ["instances"], state, _post),
    do: sync(Map.get(state, :instances, []))

  defp answer("POST", ["instances"], _state, post), do: post.()
  defp answer(_, _, _, _), do: :next
end
