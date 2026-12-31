defmodule Opsmaru.Incus.Operations.InstancePlan do
  @moduledoc """
  Prepare an `incus_instance_create` as an exact plan, then submit that plan.

  Incus resolves image aliases and profiles when it creates an instance, so a
  create that was approved earlier can produce something else.

  `prepare/2` resolves both with read requests and returns a plan, its digest
  and its effects. A host evaluates or shows them, stores the plan and digest
  and, once admitted, passes both to `submit/3`. The request then names the
  image by its full fingerprint, carries the config and devices that the
  profiles expanded to, and has an empty profile list, which tells Incus to
  apply no profile. The instance therefore has no profiles: later edits to a
  profile do not reach it.

  A plan is plain JSON data and survives being stored as JSON. Nothing is kept
  here. A host that must not submit a plan twice records that itself.

  Both steps take the options of `Opsmaru.Incus.Operations.Composite.run/3`.
  """
  alias Opsmaru.Incus
  alias Opsmaru.Incus.{Error, ImageSource, SimpleStreams}
  alias Opsmaru.Incus.Operations.{Composite, Descriptor, Fragments, Result, Runner}
  alias Opsmaru.Incus.Operations.InstancePlan.Effects

  @operation "incus_instance_create"
  @format "opsmaru-incus/instance-create-plan/1"
  @local "local"
  @max_plan_bytes 262_144
  @full_fingerprint "^[0-9a-f]{64}$"

  @type plan :: %{String.t() => term()}

  @doc """
  Resolve create input to a plan without changing anything.

  Takes the input of `incus_instance_create`; `wait_seconds` is not part of a
  plan. Returns `{:ok, %{"plan" => plan, "digest" => digest, "effects" => effects}}`.

  Restricted settings are reported in the effects, not refused. An image that
  does not resolve to exactly one image of the requested type is refused, and
  so is an OCI image, because Incus adds config from its content that a plan
  cannot show. An image on a remote needs the host's `image_source/2`.
  """
  @spec prepare(map(), keyword()) :: {:ok, map()} | {:error, map()}
  def prepare(input, opts) when is_list(opts) do
    host = Keyword.get(opts, :host)
    caller = Keyword.get(opts, :caller)

    with {:ok, descriptor} <- descriptor(),
         :ok <- Runner.scope(descriptor.scope, Keyword.get(opts, :scopes)),
         :ok <- valid_input(descriptor, input),
         :ok <- unique_profiles(input),
         {:ok, binding} <- Runner.binding(host, caller, @operation),
         :ok <- Runner.authorize(host, caller, @operation, input),
         {:ok, remote} <- remote(descriptor, input, host, caller),
         {:ok, client} <- Runner.client(binding),
         {:ok, client} <- Runner.project(client, input),
         {:ok, fingerprint} <- image(remote.source || client, input),
         {:ok, names} <- profile_names(client, input, fingerprint),
         {:ok, profiles} <- profiles(client, names) do
      plan = %{
        "format" => @format,
        "operation" => @operation,
        "project" => client.connection.project || "default",
        "name" => input["name"],
        "type" => type(input),
        "image" => Map.put(remote.image, "fingerprint", fingerprint),
        "profiles" => profiles,
        "config" => Map.get(input, "config", %{}),
        "devices" => Map.get(input, "devices", %{}),
        "description" => Map.get(input, "description", ""),
        "ephemeral" => Map.get(input, "ephemeral", false),
        "start" => Map.get(input, "start", false)
      }

      with :ok <- valid_plan(plan),
           :ok <- valid_input(descriptor, create_input(plan)) do
        Result.within(
          %{"plan" => plan, "digest" => digest(plan), "effects" => effects(plan)},
          @max_plan_bytes
        )
      end
    end
  end

  @doc """
  Submit exactly `plan`, once, if it has the digest that was admitted.

  `digest` is the one the host recorded when it admitted the plan. Besides the
  options of `prepare/2`, `:wait_seconds` bounds the wait as the operation's
  input does. The result is that of `incus_instance_create`: `"uncertain"`
  means that Incus may have accepted the create, which is never resent.

  The host's `authorize/3` receives the create that will be sent, and
  `allow_restricted?/3` every restricted setting in it, including those from
  profiles. Each refusal happens before the backend is contacted.
  """
  @spec submit(plan(), String.t(), keyword()) :: {:ok, map()} | {:error, map()}
  def submit(plan, digest, opts) when is_list(opts) do
    with {:ok, descriptor} <- descriptor(),
         :ok <- valid_plan(plan),
         :ok <- admitted(plan, digest) do
      input =
        case Keyword.fetch(opts, :wait_seconds) do
          {:ok, seconds} -> Map.put(create_input(plan), "wait_seconds", seconds)
          :error -> create_input(plan)
        end

      Composite.execute(same_remote(descriptor, plan["image"]), input, opts)
    end
  end

  @doc "`sha256:` and the hash of the plan as JSON with sorted keys."
  @spec digest(plan()) :: String.t()
  def digest(plan),
    do: "sha256:" <> Base.encode16(:crypto.hash(:sha256, canonical(plan)), case: :lower)

  @doc """
  What a plan would do, in the terms a policy is written in.

    * `"project"`, `"instance_type"` and `"profiles"`, the profile names;
    * `"image"`: the full `"fingerprint"` and the `"remote"`, which is
      `"local"` for the host's own image store;
    * `"networks"`: every network or parent interface a device names;
    * `"config"`: each expanded `"key"` and whether it is `"restricted"`;
    * `"devices"`: each expanded device's `"name"`, `"type"`, `"host_path"`
      (or `nil`) and whether it is `"restricted"`;
    * `"limits"`: `"cpu"`, `"memory_bytes"` and `"disk_bytes"`. `nil` means
      that no fixed amount is known: it is missing, a share of the host's
      memory, or not enforced.

  `"disk_bytes"` is the stated size of the root disk. For a virtual machine it
  includes `size.state`, and is `nil` without it. A default of Incus or of the
  storage pool is never filled in. Attached volumes, `tmpfs:` mounts and host
  paths are not counted; `"devices"` lists them.
  """
  @spec effects(plan()) :: map()
  def effects(plan) do
    {config, devices} = expand(plan)
    Effects.derive(plan, config, devices)
  end

  @doc """
  The `"limits"` of `effects/1` for an instance that exists already.

  Takes the instance as Incus answers it, for example one item of
  `GET /1.0/instances?recursion=1`, and sends no request. The amounts come from
  `"expanded_config"` and `"expanded_devices"`, so they include the profiles. All
  of them are `nil` if the answer lacks either one. `"disk_bytes"` is also `nil`
  while a changed size waits for the next start of the instance.
  """
  @spec limits(map()) :: %{String.t() => pos_integer() | nil}
  def limits(
        %{"expanded_config" => %{} = config, "expanded_devices" => %{} = devices} = instance
      ),
      do: Effects.existing_limits(instance["type"], config, devices)

  def limits(%{}), do: Effects.limits(nil, %{}, %{})

  defp descriptor do
    with :error <- Composite.fetch(@operation),
         do: Result.error("unknown_operation", "no exported operation has this name")
  end

  defp valid_input(descriptor, input),
    do: Runner.validate(descriptor.input_schema, input, descriptor.bounds["max_input_bytes"])

  defp valid_plan(plan), do: Runner.validate(plan_schema(), plan, @max_plan_bytes)

  defp admitted(plan, digest) do
    if digest(plan) === digest,
      do: :ok,
      else: Result.error("plan_mismatch", "the plan is not the one that was admitted")
  end

  # Incus refuses a repeated profile too, but only after submission.
  defp unique_profiles(input) do
    profiles = Map.get(input, "profiles", [])

    if Enum.uniq(profiles) == profiles,
      do: :ok,
      else: Result.error("invalid_input", "profiles must not repeat", %{"path" => "/profiles"})
  end

  # The plan's image without its fingerprint, and the client that resolves it
  # (nil for the host's own store).
  defp remote(descriptor, %{"image" => %{"remote" => name}} = input, host, caller) do
    with :ok <- remote_name(name),
         {:ok, %{remote: remote}} <-
           descriptor.resolve.(input, &Runner.callback(host, &1, [caller | &2])),
         :ok <- supported(remote),
         {:ok, source} <- source(host, caller, name, remote) do
      {:ok, %{image: Map.put(remote, "remote", name), source: source}}
    end
  end

  defp remote(_descriptor, _input, _host, _caller),
    do: {:ok, %{image: %{"remote" => @local}, source: nil}}

  defp remote_name(@local),
    do: Result.error("image_remote_unavailable", "local names the host's own image store")

  defp remote_name(_), do: :ok

  defp supported(%{"protocol" => "oci"}), do: unsupported_image()
  defp supported(_), do: :ok

  defp source(host, caller, name, %{"protocol" => protocol}) do
    with {:ok, {:ok, %module{} = source}} when module in [Incus, SimpleStreams] <-
           Runner.callback(host, :image_source, [caller, name]),
         ^protocol <- ImageSource.protocol(source) do
      {:ok, source}
    else
      _ ->
        Result.error(
          "image_source_unavailable",
          "the host supplied no client to resolve this image remote"
        )
    end
  end

  defp image(source, input) do
    with {:ok, wanted} <- wanted(source, input["image"], type(input)),
         {:ok, found} <- native(lookup(source, wanted)) do
      resolved(found, wanted, type(input))
    end
  end

  defp wanted(_source, %{"fingerprint" => fingerprint}, _type), do: {:ok, fingerprint}

  defp wanted(source, %{"alias" => name}, type) do
    with {:ok, found} <- native(lookup_alias(source, name, type)) do
      if full?(found["target"]), do: {:ok, found["target"]}, else: unresolved()
    end
  end

  defp lookup_alias(%SimpleStreams{} = source, name, type),
    do: SimpleStreams.alias(source, name, type)

  defp lookup_alias(source, name, _type),
    do: Incus.call(source, "GetImageAlias", %{"name" => name})

  defp lookup(%SimpleStreams{} = source, fingerprint),
    do: SimpleStreams.image(source, fingerprint)

  defp lookup(source, fingerprint),
    do: Incus.call(source, "GetImage", %{"fingerprint" => fingerprint})

  defp resolved(%{"fingerprint" => fingerprint} = image, wanted, type) do
    cond do
      not full?(fingerprint) or not String.starts_with?(fingerprint, wanted) ->
        unresolved()

      match?(%{"properties" => %{"type" => "oci"}}, image) ->
        unsupported_image()

      image["type"] != type ->
        Result.error("image_type_mismatch", "the image is not a #{type} image")

      true ->
        {:ok, fingerprint}
    end
  end

  defp resolved(_, _, _), do: unresolved()

  defp full?(value), do: is_binary(value) and value =~ ~r/\A[0-9a-f]{64}\z/

  defp unresolved,
    do: Result.error("image_unresolved", "the image did not resolve to one full fingerprint")

  defp unsupported_image,
    do: Result.error("image_unsupported", "Incus adds config from OCI images after the request")

  # Without a profile list Incus uses the one stored with the image, which can
  # be empty, and `default` only when the project does not hold the image.
  defp profile_names(_client, %{"profiles" => names}, _fingerprint), do: {:ok, names}

  defp profile_names(client, _input, fingerprint) do
    case Incus.call(client, "GetImage", %{"fingerprint" => fingerprint}) do
      {:ok, response} -> {:ok, Result.native(response)["profiles"] || ["default"]}
      {:error, %Error{kind: :native, http_status: 404}} -> {:ok, ["default"]}
      error -> native(error)
    end
  end

  defp profiles(client, names) do
    names
    |> Enum.reduce_while({:ok, []}, fn name, {:ok, profiles} ->
      case native(Incus.call(client, "GetProfile", %{"name" => name})) do
        {:ok, data} -> {:cont, {:ok, [profile(name, data) | profiles]}}
        error -> {:halt, error}
      end
    end)
    |> then(&with {:ok, profiles} <- &1, do: {:ok, Enum.reverse(profiles)})
  end

  defp profile(name, data),
    do: %{
      "name" => name,
      "config" => data["config"] || %{},
      "devices" => data["devices"] || %{}
    }

  defp native({:ok, response}), do: {:ok, Result.native(response)}
  defp native({:error, error}), do: Result.client_error(error)

  defp type(input), do: Map.get(input, "type", "container")

  # The create as operation input. `Composite` builds the native request from
  # it, so a planned and a direct create share their validation and request.
  defp create_input(plan) do
    {config, devices} = expand(plan)

    plan
    |> Map.take(~w(project name type description ephemeral start))
    |> Map.merge(%{
      "image" => image_input(plan["image"]),
      "config" => config,
      "devices" => devices,
      "profiles" => []
    })
  end

  defp image_input(%{"remote" => @local} = image), do: Map.take(image, ["fingerprint"])
  defp image_input(image), do: Map.take(image, ["fingerprint", "remote"])

  # Incus applies profiles in order and the instance's own settings last. A
  # device replaces one of the same name whole. Empty values are not stored, so
  # they override nothing.
  defp expand(plan) do
    layers = plan["profiles"] ++ [plan]

    {
      layers |> Enum.map(&stored(&1["config"])) |> Enum.reduce(%{}, &Map.merge(&2, &1)),
      layers
      |> Enum.map(&Map.new(&1["devices"], fn {name, device} -> {name, stored(device)} end))
      |> Enum.reduce(%{}, &Map.merge(&2, &1))
    }
  end

  defp stored(values), do: Map.reject(values, fn {_, value} -> value == "" end)

  # The host names the remote's server on every call. Submitting to a server
  # other than the one the plan was resolved against would not be the same plan.
  defp same_remote(%Descriptor{resolve: resolve} = descriptor, image) do
    approved = if image["remote"] != @local, do: Map.take(image, ["server", "protocol"])

    %{
      descriptor
      | resolve: fn input, callback ->
          with {:ok, resolved} <- resolve.(input, callback) do
            if Map.get(resolved, :remote) == approved,
              do: {:ok, resolved},
              else:
                Result.error(
                  "image_remote_changed",
                  "the host's image remote is not the one in the plan"
                )
          end
        end
    }
  end

  defp canonical(value), do: value |> ordered() |> Jason.encode!()

  defp ordered(%{} = map),
    do:
      map
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.map(fn {key, value} -> {key, ordered(value)} end)
      |> Jason.OrderedObject.new()

  defp ordered(list) when is_list(list), do: Enum.map(list, &ordered/1)
  defp ordered(value), do: value

  # The bounds of each setting are those of the operation's input, checked on
  # the expanded create.
  defp plan_schema do
    import Fragments, only: [object: 2, name: 1, project: 0]
    strings = %{"type" => "object", "additionalProperties" => %{"type" => "string"}}
    devices = %{"type" => "object", "additionalProperties" => strings}
    string = %{"type" => "string"}
    boolean = %{"type" => "boolean"}

    image = %{
      "remote" => name("Image remote."),
      "fingerprint" => %{"type" => "string", "pattern" => @full_fingerprint},
      "server" => string,
      "protocol" => string
    }

    profile = %{"name" => string, "config" => strings, "devices" => devices}

    fields = %{
      "format" => %{"type" => "string", "enum" => [@format]},
      "operation" => %{"type" => "string", "enum" => [@operation]},
      "project" => project(),
      "name" => string,
      "type" => string,
      "image" => object(image, ["remote", "fingerprint"]),
      "profiles" => %{"type" => "array", "items" => object(profile, Map.keys(profile))},
      "config" => strings,
      "devices" => devices,
      "description" => string,
      "ephemeral" => boolean,
      "start" => boolean
    }

    object(fields, Map.keys(fields))
  end
end
