# One concurrent module per scheduler. Most async tests also start OS processes
# (openssl, Go reference drivers) and use short deadlines, so ExUnit's default of
# twice the schedulers oversubscribes the machine and deadlines expire under load.
ExUnit.start(max_cases: System.schedulers_online())

# :opsmaru_incus has no application callback; this only starts :ssl and friends.
{:ok, _} = Application.ensure_all_started(:opsmaru_incus)

# Load the library and everything it runs on now, as a release does at boot.
# Otherwise the first test to use a module loads it, while every other process
# that needs it waits. A test that suspends that process then blocks them all,
# and the limits of the first tests also have to cover the loading.
runtime = fn runtime, app, seen ->
  if app in seen or Application.load(app) not in [:ok, {:error, {:already_loaded, app}}],
    do: seen,
    else:
      Enum.reduce(Application.spec(app, :applications), [app | seen], &runtime.(runtime, &1, &2))
end

runtime.(runtime, :opsmaru_incus, [])
|> Enum.flat_map(&Application.spec(&1, :modules))
|> Code.ensure_all_loaded!()

# Gateway fixture routing; owned by the runner so it outlives every test.
:ok = Opsmaru.TestSupport.GatewayServer.init()

# Named-before-bind listener ports, outside the kernel's ephemeral range.
:ok = Opsmaru.TestSupport.Ports.init()
