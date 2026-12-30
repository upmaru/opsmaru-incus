defmodule Opsmaru.Incus.Operations.InstancePlanTest do
  use ExUnit.Case, async: true
  alias Opsmaru.Incus
  alias Opsmaru.Incus.Operations.{Composite, InstancePlan}
  alias Opsmaru.TestSupport.InstancePlanBackend, as: Backend
  alias Opsmaru.TestSupport.{OperationsFixture, SimpleStreamsFixture}
  import OperationsFixture, only: [native_error: 2]

  @remote %{"server" => "https://images.example", "protocol" => "simplestreams"}
  @root %{"type" => "disk", "path" => "/", "pool" => "default"}
  @host_disk %{"type" => "disk", "source" => "/etc", "path" => "/mnt"}

  setup do
    root = OperationsFixture.root()
    on_exit(fn -> File.rm_rf!(root) end)
    %{root: root}
  end

  defp prepare!(backend, input \\ Backend.input()) do
    assert {:ok, prepared} = InstancePlan.prepare(input, backend.opts)
    prepared
  end

  defp refused(backend, input, kind) do
    assert {:error, %{"kind" => ^kind} = error} = InstancePlan.prepare(input, backend.opts)
    assert Backend.writes(backend) == []
    error
  end

  defp submit(prepared, backend, opts \\ []),
    do: InstancePlan.submit(prepared["plan"], prepared["digest"], backend.opts ++ opts)

  defp with_caller(backend, changes),
    do: put_in(backend.opts[:caller], Map.merge(backend.caller, changes))

  defp sent(backend) do
    assert [post] = Backend.writes(backend)
    assert {post.method, post.target} == {"POST", "/1.0/instances?project=agents"}
    Jason.decode!(post.body)
  end

  describe "prepare/2" do
    test "resolves everything Incus would and only reads", %{root: root} do
      backend = Backend.start(root)
      prepared = prepare!(backend)

      assert prepared["plan"] == %{
               "format" => "opsmaru-incus/instance-create-plan/1",
               "operation" => "incus_instance_create",
               "project" => "agents",
               "name" => "web",
               "type" => "container",
               "image" => %{"remote" => "local", "fingerprint" => Backend.approved()},
               "profiles" => [
                 %{
                   "name" => "base",
                   "config" => %{
                     "limits.cpu" => "8",
                     "limits.memory" => "1GiB",
                     "user.layer" => "base"
                   },
                   "devices" => %{
                     "root" => Map.put(@root, "size", "2GiB"),
                     "eth0" => %{"type" => "nic", "network" => "agents0", "name" => "eth0"}
                   }
                 },
                 %{
                   "name" => "app",
                   "config" => %{"user.layer" => "app"},
                   "devices" => %{"root" => %{@root | "pool" => "fast"}}
                 }
               ],
               "config" => %{"limits.cpu" => "2"},
               "devices" => %{},
               "description" => "",
               "ephemeral" => false,
               "start" => true
             }

      assert Backend.writes(backend) == []
      requests = OperationsFixture.backend_requests(backend.fixture)
      assert length(requests) == 4
      assert Enum.all?(requests, &(OperationsFixture.query(&1) == %{"project" => "agents"}))
    end

    test "is the same plan for the same state, and says so in the digest", %{root: root} do
      backend = Backend.start(root)
      first = prepare!(backend)
      assert prepare!(backend) == first
      assert first["digest"] =~ ~r/\Asha256:[0-9a-f]{64}\z/

      # A plan read back from storage has the same digest.
      assert first["plan"] |> Jason.encode!() |> Jason.decode!() |> InstancePlan.digest() ==
               first["digest"]
    end

    # The value was computed with Python's json.dumps(sort_keys=True). The config
    # has more keys than Erlang keeps in order by itself.
    test "has a digest that others can compute" do
      config = Map.new(1..40, &{"user.k#{&1}", "#{&1}"})

      assert InstancePlan.digest(Backend.plan(%{"config" => config})) ==
               "sha256:824e065366a0d705fc7e7a3cde087456a1629fd56bc0d6e04f3c086b46ee4ceb"
    end

    test "names the project the backend uses when the input names none", %{root: root} do
      input = Map.delete(Backend.input(), "project")
      assert prepare!(Backend.start(root), input)["plan"]["project"] == "default"

      bound = Backend.start(root, connection: [project: "bound"])
      assert prepare!(bound, input)["plan"]["project"] == "bound"
    end

    test "expands a unique fingerprint prefix and refuses an ambiguous one", %{root: root} do
      backend = Backend.start(root)
      image = fn prefix -> Map.put(Backend.input(), "image", %{"fingerprint" => prefix}) end

      assert prepare!(backend, image.(Backend.other()))["plan"]["image"]["fingerprint"] ==
               Backend.other()

      assert %{"message" => "More than one image matches"} =
               refused(backend, image.("aaaa"), "native")

      Backend.change(backend, [:images], %{
        Backend.approved() => Backend.image(Backend.approved())
      })

      assert prepare!(backend, image.("aaaa"))["plan"]["image"]["fingerprint"] ==
               Backend.approved()

      assert %{"http_status" => 404} = refused(backend, image.("bbbb"), "native")
    end

    test "refuses an alias that does not exist or has no full target", %{root: root} do
      backend = Backend.start(root)
      input = Map.put(Backend.input(), "image", %{"alias" => "missing"})
      assert %{"http_status" => 404} = refused(backend, input, "native")

      Backend.change(backend, [:aliases, "web"], "aaaa")
      refused(backend, Backend.input(), "image_unresolved")
    end

    test "refuses an answer for another image", %{root: root} do
      backend = Backend.start(root)
      Backend.change(backend, [:images, Backend.approved()], Backend.image(Backend.other()))
      refused(backend, Backend.input(), "image_unresolved")

      Backend.change(backend, [:images], %{"aaaaa" => Backend.image("aaaaa")})
      prefix = Map.put(Backend.input(), "image", %{"fingerprint" => "aaaa"})
      refused(backend, prefix, "image_unresolved")
    end

    test "refuses an image of the other type and an OCI image", %{root: root} do
      backend = Backend.start(root)
      input = Map.put(Backend.input(), "type", "virtual-machine")
      refused(backend, input, "image_type_mismatch")

      oci = Backend.image(Backend.approved(), %{"properties" => %{"type" => "oci"}})
      Backend.change(backend, [:images, Backend.approved()], oci)
      refused(backend, Backend.input(), "image_unsupported")
    end

    test "omitted profiles are the image's, even none, and otherwise default", %{root: root} do
      backend = Backend.start(root)
      input = Map.delete(Backend.input(), "profiles")
      names = fn -> prepare!(backend, input)["effects"]["profiles"] end
      assert names.() == ["default"]

      for {stored, expected} <- [{["app", "base"], ["app", "base"]}, {[], []}, {nil, ["default"]}] do
        image = Backend.image(Backend.approved(), %{"profiles" => stored})
        Backend.change(backend, [:images, Backend.approved()], image)
        assert names.() == expected
      end

      assert prepare!(backend, Map.put(input, "profiles", []))["plan"]["profiles"] == []
    end

    test "refuses a missing or repeated profile", %{root: root} do
      backend = Backend.start(root)
      input = Map.put(Backend.input(), "profiles", ["base", "missing"])
      assert %{"message" => "Profile not found"} = refused(backend, input, "native")

      input = Map.put(Backend.input(), "profiles", ["base", "base"])
      assert %{"path" => "/profiles"} = refused(backend, input, "invalid_input")
    end

    test "holds the expanded create to the bounds of direct input", %{root: root} do
      backend = Backend.start(root)

      Backend.change(
        backend,
        [:profiles, "app", "config", "user.big"],
        String.duplicate("x", 16_385)
      )

      assert %{"path" => "/config/user.big"} = refused(backend, Backend.input(), "invalid_input")
    end

    test "checks scope, input and authorization before the backend", %{root: root} do
      backend = Backend.start(root)
      input = Backend.input()

      assert {:error, %{"kind" => "permission_denied"}} =
               InstancePlan.prepare(input, Keyword.put(backend.opts, :scopes, ["incus.read"]))

      assert {:error, %{"kind" => "invalid_input"}} =
               InstancePlan.prepare(Map.put(input, "target", "m1"), backend.opts)

      denied = with_caller(backend, %{authorize: fn _, _ -> {:error, :no} end})
      assert {:error, %{"kind" => "unauthorized"}} = InstancePlan.prepare(input, denied.opts)
      assert Backend.requests(backend) == []
    end
  end

  describe "image remotes" do
    test "a SimpleStreams alias becomes the full fingerprint", %{root: root} do
      server = SimpleStreamsFixture.start(root, false)
      caller = %{remotes: %{"images" => @remote}, sources: %{"images" => server.client}}
      backend = Backend.start(root, caller: caller)
      image = %{"alias" => "fixture/edge", "remote" => "images"}

      # The project does not hold this image, so Incus would use `default`.
      input = Backend.input() |> Map.delete("profiles") |> Map.put("image", image)
      prepared = prepare!(backend, input)

      assert prepared["plan"]["image"] ==
               Map.merge(@remote, %{
                 "remote" => "images",
                 "fingerprint" => SimpleStreamsFixture.fingerprint()
               })

      assert prepared["effects"]["profiles"] == ["default"]

      assert prepared["effects"]["image"] == %{
               "remote" => "images",
               "fingerprint" => SimpleStreamsFixture.fingerprint()
             }

      assert {:ok, %{"status" => "completed"}} = submit(prepared, backend)

      assert sent(backend)["source"] ==
               Map.merge(@remote, %{
                 "type" => "image",
                 "mode" => "pull",
                 "fingerprint" => SimpleStreamsFixture.fingerprint()
               })

      missing = put_in(input["image"]["alias"], "fixture/none")
      assert {:error, %{"kind" => "native"}} = InstancePlan.prepare(missing, backend.opts)
      typed = Map.put(input, "type", "virtual-machine")
      assert {:error, %{"kind" => "native"}} = InstancePlan.prepare(typed, backend.opts)
    end

    test "an Incus remote is asked, not the host's own store", %{root: root} do
      remote = Backend.start(root)
      Backend.change(remote, [:aliases, "web"], Backend.other())
      {:ok, source} = Incus.connect(remote.fixture.connection, remote.fixture.context)
      incus = %{@remote | "protocol" => "incus"}

      backend =
        Backend.start(root, caller: %{remotes: %{"peer" => incus}, sources: %{"peer" => source}})

      input = Map.put(Backend.input(), "image", %{"alias" => "web", "remote" => "peer"})
      assert prepare!(backend, input)["plan"]["image"]["fingerprint"] == Backend.other()
      assert Backend.writes(remote) == []
    end

    test "are refused without a matching client, for OCI, and when called local", %{root: root} do
      server = SimpleStreamsFixture.start(root, false)

      cases = [
        {"images", %{}, %{}, "image_remote_unavailable"},
        {"images", @remote, nil, "image_source_unavailable"},
        {"images", @remote, :not_a_client, "image_source_unavailable"},
        {"images", %{@remote | "protocol" => "incus"}, server.client, "image_source_unavailable"},
        {"images", %{@remote | "protocol" => "incus"}, %URI{}, "image_source_unavailable"},
        {"images", %{@remote | "protocol" => "oci"}, server.client, "image_unsupported"},
        {"local", @remote, server.client, "image_remote_unavailable"}
      ]

      for {name, remote, source, kind} <- cases do
        sources = if source, do: %{name => source}, else: %{}
        backend = Backend.start(root, caller: %{remotes: %{name => remote}, sources: sources})
        image = %{"fingerprint" => SimpleStreamsFixture.fingerprint(), "remote" => name}
        refused(backend, Map.put(Backend.input(), "image", image), kind)
        assert Backend.requests(backend) == []
      end
    end
  end

  describe "submit/3" do
    test "sends the plan once, whatever changed since it was prepared", %{root: root} do
      backend = Backend.start(root)
      prepared = prepare!(backend)

      Backend.change(backend, [:aliases, "web"], Backend.other())

      Backend.change(backend, [:profiles, "app"], %{
        "config" => %{"security.privileged" => "true"},
        "devices" => %{"etc" => @host_disk}
      })

      Backend.change(backend, [:profiles, "base"], %{"config" => %{}, "devices" => %{}})
      before = length(Backend.requests(backend))

      assert {:ok, %{"status" => "completed", "waited_seconds" => 3} = result} =
               submit(prepared, backend, wait_seconds: 3)

      assert result["operation_id"] == Backend.uuid()

      assert sent(backend) == %{
               "name" => "web",
               "type" => "container",
               "source" => %{"type" => "image", "fingerprint" => Backend.approved()},
               "profiles" => [],
               "config" => %{
                 "limits.cpu" => "2",
                 "limits.memory" => "1GiB",
                 "user.layer" => "app"
               },
               "devices" => %{
                 "root" => %{@root | "pool" => "fast"},
                 "eth0" => %{"type" => "nic", "network" => "agents0", "name" => "eth0"}
               },
               "description" => "",
               "ephemeral" => false,
               "start" => true
             }

      # Discovery, the create and its wait: nothing is resolved again.
      assert backend |> Backend.requests() |> Enum.drop(before) |> Enum.map(& &1.method) ==
               ["GET", "POST", "GET"]
    end

    test "an approved image that is gone fails without another image", %{root: root} do
      gone = fn _ -> native_error(404, "Image not found") end
      backend = Backend.start(root, post: gone)

      assert {:error, %{"kind" => "native", "http_status" => 404}} =
               submit(prepare!(backend), backend)

      assert sent(backend)["source"] == %{
               "type" => "image",
               "fingerprint" => Backend.approved()
             }
    end

    test "refuses every changed value before the backend", %{root: root} do
      backend = Backend.start(root)
      %{"plan" => plan, "digest" => digest} = prepare!(backend)
      before = length(Backend.requests(backend))

      changes = %{
        "project" => "other",
        "name" => "other",
        "type" => "virtual-machine",
        "image" => %{"remote" => "local", "fingerprint" => Backend.other()},
        "profiles" => Enum.reverse(plan["profiles"]),
        "config" => %{"limits.cpu" => "3"},
        "devices" => %{"root" => @root},
        "description" => "other",
        "ephemeral" => true,
        "start" => false
      }

      assert Enum.sort(Map.keys(changes) ++ ["format", "operation"]) == Enum.sort(Map.keys(plan))

      for {field, value} <- changes do
        assert {:error, %{"kind" => "plan_mismatch"}} =
                 InstancePlan.submit(%{plan | field => value}, digest, backend.opts),
               field
      end

      for wrong <- [nil, "", String.upcase(digest), InstancePlan.digest(%{plan | "name" => "x"})],
          do:
            assert(
              {:error, %{"kind" => "plan_mismatch"}} =
                InstancePlan.submit(plan, wrong, backend.opts)
            )

      assert length(Backend.requests(backend)) == before
    end

    test "refuses what is not a plan, even with its own digest", %{root: root} do
      backend = Backend.start(root)
      short = %{"remote" => "local", "fingerprint" => "aaaa"}

      for plan <- [
            Backend.plan(%{"format" => "other/1"}),
            Backend.plan(%{"operation" => "incus_instance_update"}),
            Backend.plan(%{"image" => short}),
            Backend.plan(%{"image" => Map.put(Backend.plan()["image"], "alias", "web")}),
            Backend.plan(%{"extra" => true}),
            Map.delete(Backend.plan(), "profiles")
          ],
          do: assert({:error, %{"kind" => "invalid_input"}} = Backend.submit(plan, backend.opts))

      assert {:error, %{"kind" => "invalid_input"}} = InstancePlan.submit(nil, "", backend.opts)
      assert Backend.requests(backend) == []
    end

    test "refuses restricted settings from a profile unless the host allows them", %{root: root} do
      backend = Backend.start(root, caller: %{test_pid: self()})
      Backend.change(backend, [:profiles, "app", "config", "security.privileged"], "true")
      Backend.change(backend, [:profiles, "app", "devices", "etc"], @host_disk)
      prepared = prepare!(backend)
      before = length(Backend.requests(backend))

      assert {:error, %{"kind" => "restricted_input", "items" => items}} =
               submit(prepared, backend)

      assert items == ["config:security.privileged", "device:etc"]
      assert length(Backend.requests(backend)) == before

      restricted = [config: "security.privileged", device: "etc"]
      assert_received {:host, {:allow_restricted, "incus_instance_create", ^restricted}}

      allowed = with_caller(backend, %{allow_restricted: true})
      assert {:ok, %{"status" => "completed"}} = submit(prepared, allowed)
      assert sent(backend)["devices"]["etc"] == @host_disk
    end

    test "refuses a host-path device from the input too", %{root: root} do
      backend = Backend.start(root)
      prepared = prepare!(backend, Map.put(Backend.input(), "devices", %{"etc" => @host_disk}))
      assert {:error, %{"items" => ["device:etc"]}} = submit(prepared, backend)
      assert Backend.writes(backend) == []
    end

    test "checks the scope and shows the host what will be sent", %{root: root} do
      backend = Backend.start(root)
      prepared = prepare!(backend)
      parent = self()
      before = length(Backend.requests(backend))

      assert {:error, %{"kind" => "permission_denied"}} =
               submit(prepared, put_in(backend.opts[:scopes], ["incus.read"]))

      authorize = fn operation, input ->
        send(parent, {:authorize, operation, input})
        {:error, :no}
      end

      assert {:error, %{"kind" => "unauthorized"}} =
               submit(prepared, with_caller(backend, %{authorize: authorize}))

      assert_received {:authorize, "incus_instance_create", input}
      assert %{"project" => "agents", "name" => "web", "profiles" => []} = input
      assert input["image"] == %{"fingerprint" => Backend.approved()}
      assert input["config"]["limits.memory"] == "1GiB"
      assert length(Backend.requests(backend)) == before
    end

    test "refuses when the host's remote is another server now", %{root: root} do
      server = SimpleStreamsFixture.start(root, false)
      caller = %{remotes: %{"images" => @remote}, sources: %{"images" => server.client}}
      backend = Backend.start(root, caller: caller)
      image = %{"alias" => "fixture/edge", "remote" => "images"}
      prepared = prepare!(backend, Map.put(Backend.input(), "image", image))
      before = length(Backend.requests(backend))

      for {remote, kind} <- [
            {%{@remote | "server" => "https://other.example"}, "image_remote_changed"},
            {%{@remote | "protocol" => "incus"}, "image_remote_changed"},
            {%{}, "image_remote_unavailable"}
          ] do
        changed = with_caller(backend, %{remotes: %{"images" => remote}})
        assert {:error, %{"kind" => ^kind}} = submit(prepared, changed)
      end

      # A plan that leaves out the server does not fall back to the local store.
      partial = update_in(prepared["plan"]["image"], &Map.delete(&1, "server"))["plan"]
      assert {:error, %{"kind" => "image_remote_changed"}} = Backend.submit(partial, backend.opts)
      assert length(Backend.requests(backend)) == before
    end

    test "never resends a create that may have been accepted", %{root: root} do
      backend = Backend.start(root, post: fn _ -> %{raw: ""} end)

      assert {:ok, %{"status" => "uncertain", "operation_id" => nil}} =
               submit(prepare!(backend), backend)

      sent(backend)
    end
  end

  describe "effects/1" do
    defp effects(changes), do: InstancePlan.effects(Backend.plan(changes))

    test "name everything the policy evaluates, after expansion", %{root: root} do
      backend = Backend.start(root)
      Backend.change(backend, [:profiles, "app", "config", "raw.lxc"], "x")
      Backend.change(backend, [:profiles, "app", "devices", "etc"], @host_disk)
      prepared = prepare!(backend)
      assert prepared["effects"] == InstancePlan.effects(prepared["plan"])

      assert prepared["effects"] == %{
               "project" => "agents",
               "image" => %{"remote" => "local", "fingerprint" => Backend.approved()},
               "instance_type" => "container",
               "profiles" => ["base", "app"],
               "networks" => ["agents0"],
               "config" => [
                 %{"key" => "limits.cpu", "restricted" => false},
                 %{"key" => "limits.memory", "restricted" => false},
                 %{"key" => "raw.lxc", "restricted" => true},
                 %{"key" => "user.layer", "restricted" => false}
               ],
               "devices" => [
                 %{
                   "name" => "etc",
                   "type" => "disk",
                   "host_path" => "/etc",
                   "restricted" => true
                 },
                 %{"name" => "eth0", "type" => "nic", "host_path" => nil, "restricted" => false},
                 %{"name" => "root", "type" => "disk", "host_path" => nil, "restricted" => false}
               ],
               # Profile "app" replaces the disk of "base", which had a size.
               "limits" => %{"cpu" => 2, "memory_bytes" => 1_073_741_824, "disk_bytes" => nil}
             }
    end

    test "an empty value overrides nothing, as Incus does not store it" do
      profile = %{
        "name" => "p",
        "config" => %{"limits.cpu" => "4", "user.empty" => ""},
        "devices" => %{"eth0" => %{"type" => "nic", "network" => "agents0"}}
      }

      effects =
        effects(%{
          "profiles" => [profile],
          "config" => %{"limits.cpu" => ""},
          "devices" => %{"eth0" => %{"type" => "nic", "network" => "", "parent" => "br0"}}
        })

      assert effects["limits"]["cpu"] == 4
      assert effects["config"] == [%{"key" => "limits.cpu", "restricted" => false}]
      # A device replaces the profile's whole device.
      assert effects["networks"] == ["br0"]
      assert [%{"restricted" => true}] = effects["devices"]
    end

    test "find host paths, all of them restricted" do
      cases = [
        {%{"type" => "disk", "source" => "/srv", "path" => "/srv"}, "/srv"},
        {%{"type" => "disk", "source" => "srv", "path" => "/srv"}, "srv"},
        {%{"type" => "disk", "source" => "/srv", "pool" => "default", "path" => "/srv"}, "/srv"},
        {%{"type" => "unix-char", "source" => "/dev/kvm", "path" => "/dev/x"}, "/dev/kvm"},
        {%{"type" => "unix-block", "path" => "/dev/sda"}, "/dev/sda"},
        {%{"type" => "proxy", "listen" => "unix:/run/a", "connect" => "tcp:127.0.0.1:1"},
         "/run/a"},
        {%{
           "type" => "proxy",
           "bind" => "instance",
           "listen" => "unix:/run/a",
           "connect" => "unix:/run/b"
         }, "/run/b"}
      ]

      for {device, path} <- cases do
        assert [%{"host_path" => ^path, "restricted" => true}] =
                 effects(%{"devices" => %{"d" => device}})["devices"]
      end

      for device <- [
            %{"type" => "disk", "source" => "volume", "pool" => "default", "path" => "/srv"},
            %{"type" => "disk", "source" => "tmpfs:", "path" => "/tmp"},
            %{"type" => "disk", "source" => "cephfs:fs/dir", "path" => "/srv"},
            %{"type" => "proxy", "listen" => "tcp:0.0.0.0:80", "connect" => "unix:/run/a"},
            %{"type" => "none"}
          ],
          do:
            assert([%{"host_path" => nil}] = effects(%{"devices" => %{"d" => device}})["devices"])
    end

    test "count CPUs only when the number is certain" do
      for {value, count} <- [
            {"4", 4},
            {"0-3", 4},
            {"0-3,7", 5},
            {"1,3", 2},
            {"3-3", 1},
            {"sockets=2,cores=4,threads=2", 16},
            {"cores=4", 4},
            {"0", nil},
            {"3-1", nil},
            {"1,,2", nil},
            {"cores=4,cores=1", nil},
            {"cores=0", nil},
            {"dies=2", nil},
            {"many", nil},
            {"0-9223372036854775807", nil}
          ],
          do: assert(effects(%{"config" => %{"limits.cpu" => value}})["limits"]["cpu"] == count)

      assert effects(%{})["limits"] == %{"cpu" => nil, "memory_bytes" => nil, "disk_bytes" => nil}
    end

    test "a soft memory limit is no limit" do
      memory = fn config ->
        effects(%{"config" => Map.put(config, "limits.memory", "1GiB")})["limits"]["memory_bytes"]
      end

      assert memory.(%{}) == 1_073_741_824
      assert memory.(%{"limits.memory.enforce" => "hard"}) == 1_073_741_824
      assert memory.(%{"limits.memory.enforce" => "soft"}) == nil
    end
  end

  describe "disk_bytes" do
    test "is the size of the root disk in each unit Incus reads" do
      for {size, bytes} <- [
            {"1", 1},
            {"512B", 512},
            {"512 bytes", 512},
            {"5kB", 5_000},
            {"5MB", 5_000_000},
            {"5GB", 5_000_000_000},
            {"5TB", 5_000_000_000_000},
            {"5PB", 5_000_000_000_000_000},
            {"5EB", 5_000_000_000_000_000_000},
            {"5KiB", 5_120},
            {"5MiB", 5_242_880},
            {"5GiB", 5_368_709_120},
            {"5TiB", 5_497_558_138_880},
            {"5PiB", 5_629_499_534_213_120},
            {"5EiB", 5_764_607_523_034_234_880}
          ],
          do: assert(disk(%{"root" => root(size)}) == bytes, size)
    end

    test "is not known without a size that Incus reads as an amount" do
      assert disk(%{"root" => @root}) == nil

      for size <- ["", "0", "0GiB", "8EiB", "50%", "5 GiB", "5gib", "1.5GiB", "-5GiB", "GiB"],
          do: assert(disk(%{"root" => root(size)}) == nil, inspect(size))

      # Incus does not take the size of a root disk from here.
      assert disk(%{"root" => Map.put(@root, "initial.size", "5GiB")}) == nil
    end

    test "is not known without exactly one root disk" do
      assert disk(%{}) == nil
      assert disk(%{"root" => root("5GiB"), "other" => root("5GiB")}) == nil
      assert disk(%{"root" => %{"type" => "nic", "path" => "/", "size" => "5GiB"}}) == nil
      # Neither a disk elsewhere nor one with a source is the root disk.
      assert disk(%{"data" => %{root("5GiB") | "path" => "/data"}}) == nil
      assert disk(%{"root" => Map.put(root("5GiB"), "source", "data")}) == nil
    end

    test "counts the root disk only, whatever its name and pool" do
      volume = %{"type" => "disk", "pool" => "default", "source" => "data", "path" => "/data"}

      disks = %{
        "system" => %{root("5GiB") | "pool" => "fast"},
        "existing" => volume,
        "elsewhere" => %{volume | "pool" => "slow", "path" => "/slow"},
        "memory" => %{"type" => "disk", "source" => "tmpfs:", "path" => "/tmp", "size" => "1GiB"},
        "host" => @host_disk
      }

      effects = effects(%{"devices" => disks})
      assert effects["limits"]["disk_bytes"] == 5_368_709_120
      # What is not counted can still be seen.
      assert Enum.map(effects["devices"], & &1["name"]) == Enum.sort(Map.keys(disks))

      # A volume that exists already does not stand in for a missing size.
      assert disk(%{"root" => @root, "existing" => volume}) == nil
    end

    test "comes from the last profile or the request, whichever names the disk last" do
      profile = fn devices -> %{"name" => "p", "config" => %{}, "devices" => devices} end
      small = profile.(%{"root" => root("1GiB")})
      large = profile.(%{"root" => root("2GiB")})

      from = fn profiles, devices ->
        effects(%{"profiles" => profiles, "devices" => devices})["limits"]["disk_bytes"]
      end

      assert from.([small], %{}) == 1_073_741_824
      assert from.([small, large], %{}) == 2_147_483_648
      assert from.([large, small], %{}) == 1_073_741_824
      assert from.([small], %{"root" => root("3GiB")}) == 3_221_225_472
      # A device replaces one of the same name whole, also its size.
      assert from.([small], %{"root" => @root}) == nil
      # Under another name it is a second root disk, which Incus refuses.
      assert from.([small], %{"disk" => root("3GiB")}) == nil
    end

    test "of a virtual machine needs the size of its state volume too" do
      vm = fn device ->
        effects(%{"type" => "virtual-machine", "devices" => %{"root" => device}})["limits"][
          "disk_bytes"
        ]
      end

      both = Map.put(root("5GiB"), "size.state", "1GiB")
      assert vm.(both) == 6_442_450_944
      assert vm.(root("5GiB")) == nil
      assert vm.(Map.put(@root, "size.state", "1GiB")) == nil
      assert vm.(%{both | "size.state" => "0"}) == nil
      assert vm.(%{both | "size" => "7EiB", "size.state" => "7EiB"}) == nil
      # A container has no such volume.
      assert disk(%{"root" => both}) == 5_368_709_120
    end

    test "is in the effects of a prepared create, without a change to the plan", %{root: root} do
      backend = Backend.start(root)
      input = %{Backend.input() | "profiles" => ["base"]}
      prepared = prepare!(backend, input)
      assert prepared["effects"]["limits"]["disk_bytes"] == 2_147_483_648
      refute Jason.encode!(prepared["plan"]) =~ "disk_bytes"

      larger = put_in(input["devices"], %{"root" => root("4GiB")})
      assert prepare!(backend, larger)["effects"]["limits"]["disk_bytes"] == 4_294_967_296
    end

    test "is known in a plan that sets the key for a waiting size" do
      # A create applies the size at once. The key is restricted.
      config = %{"volatile.root.apply_quota" => "true"}
      effects = effects(%{"config" => config, "devices" => %{"root" => root("5GiB")}})
      assert effects["limits"]["disk_bytes"] == 5_368_709_120
      assert [%{"restricted" => true}] = effects["config"]
    end

    # The digest of this plan as version 0.2.14 computed it.
    test "leaves the digest of a stored plan valid" do
      plan = Backend.plan(%{"devices" => %{"root" => root("5GiB")}})

      assert InstancePlan.digest(plan) ==
               "sha256:71af56c4b9668fcd014f8993a32992a2f9321e7b50fe8293922a40a70dc91bcb"
    end
  end

  describe "limits/1" do
    test "gives an instance the amounts of the plan it was made from", %{root: root} do
      backend = Backend.start(root)
      input = %{Backend.input() | "profiles" => ["base"]}
      prepared = prepare!(backend, input)
      assert {:ok, _} = submit(prepared, backend)
      sent = sent(backend)

      instance = %{
        "name" => "web",
        "type" => "container",
        "profiles" => [],
        # Incus adds keys of its own.
        "expanded_config" => Map.put(sent["config"], "volatile.uuid", "fixture"),
        "expanded_devices" => sent["devices"]
      }

      assert InstancePlan.limits(instance) == prepared["effects"]["limits"]

      assert InstancePlan.limits(instance) ==
               %{"cpu" => 2, "memory_bytes" => 1_073_741_824, "disk_bytes" => 2_147_483_648}
    end

    test "takes each instance of one listing", %{root: root} do
      instance = fn name, disk ->
        %{
          "name" => name,
          "type" => "container",
          "expanded_config" => %{"limits.cpu" => "1", "limits.memory" => "1GiB"},
          "expanded_devices" => %{"root" => disk}
        }
      end

      listing = [instance.("stated", root("5GiB")), instance.("open", @root)]
      backend = Backend.start(root, state: %{instances: listing})
      {:ok, client} = Incus.connect(backend.fixture.connection, backend.fixture.context)
      {:ok, response} = Incus.call(client, "GetInstances", %{"instance_type" => ""})

      assert Enum.map(
               response.metadata,
               &{&1.data["name"], InstancePlan.limits(&1.data)["disk_bytes"]}
             ) == [{"stated", 5_368_709_120}, {"open", nil}]

      assert Enum.any?(Backend.requests(backend), &(&1.target =~ "/1.0/instances?recursion=1"))
    end

    test "uses the expanded values, not the instance's own" do
      instance = %{
        "type" => "container",
        "config" => %{},
        "devices" => %{},
        "expanded_config" => %{"limits.cpu" => "2"},
        "expanded_devices" => %{"root" => root("5GiB")}
      }

      assert InstancePlan.limits(instance) ==
               %{"cpu" => 2, "memory_bytes" => nil, "disk_bytes" => 5_368_709_120}
    end

    test "does not know the disk while a new size waits for the next start" do
      instance = fn config ->
        InstancePlan.limits(%{
          "type" => "container",
          "expanded_config" => config,
          "expanded_devices" => %{"root" => root("5GiB")}
        })["disk_bytes"]
      end

      # Incus looks only at whether the key is there.
      for value <- ["true", "false"],
          do: assert(instance.(%{"volatile.root.apply_quota" => value}) == nil)

      assert instance.(%{"volatile.other.apply_quota" => "true"}) == 5_368_709_120
    end

    test "knows nothing from an answer that is not complete" do
      unknown = %{"cpu" => nil, "memory_bytes" => nil, "disk_bytes" => nil}
      config = %{"limits.cpu" => "2", "limits.memory" => "1GiB"}
      devices = %{"root" => root("5GiB")}

      for instance <- [
            %{},
            %{"type" => "container", "config" => config, "devices" => devices},
            %{"type" => "container", "expanded_config" => config},
            %{"type" => "container", "expanded_devices" => devices},
            %{"type" => "container", "expanded_config" => config, "expanded_devices" => nil}
          ],
          do: assert(InstancePlan.limits(instance) == unknown)

      # Without the type nobody knows whether there is a state volume.
      complete = %{"expanded_config" => config, "expanded_devices" => devices}

      assert InstancePlan.limits(complete) ==
               %{"cpu" => 2, "memory_bytes" => 1_073_741_824, "disk_bytes" => nil}
    end
  end

  defp root(size), do: Map.put(@root, "size", size)
  defp disk(devices), do: effects(%{"devices" => devices})["limits"]["disk_bytes"]

  test "a direct create still sends the alias and profile names", %{root: root} do
    backend = Backend.start(root)
    input = Backend.input()
    assert {:ok, _} = Composite.run("incus_instance_create", input, backend.opts)

    assert sent(backend) == %{
             "name" => "web",
             "type" => "container",
             "source" => %{"type" => "image", "alias" => "web"},
             "profiles" => ["base", "app"],
             "config" => %{"limits.cpu" => "2"},
             "devices" => %{},
             "start" => true
           }
  end
end
