defmodule Opsmaru.Incus.Gateway do
  @moduledoc """
  Immutable configuration for the optional native Incus gateway.

  A host mounts `Opsmaru.Incus.Gateway.Plug` in its own router/endpoint and
  passes a gateway built here. Construction is passive: it validates values and
  performs no I/O, starts no process and opens no backend. Loading or
  configuring `:opsmaru_incus` never starts a listener, whatever PHX_SERVER or
  PORT say.

  Fields:

    * `:connection` - the fixed host-selected `Opsmaru.Incus.Connection`. Request
      fields can never replace it.
    * `:host` - a module implementing `Opsmaru.Incus.Gateway.Host`. It verifies
      callers, readiness and authority. Without it nothing is relayed.
    * `:host_config` - opaque host term passed to every callback; redacted.
    * `:admission` - the name or pid of a host-started
      `Opsmaru.Incus.Gateway.Admission`. A missing or stopped admission denies.
    * `:recheck_interval` - maximum active expiry/revocation latency in ms,
      including callback and interruption budgets (default/maximum 5000).
      Hosts may tighten it to 4..5000 ms.
    * `:max_identity_bytes` - bounded discovery/trust/server-identity bodies
      (default 1 MiB, maximum 4 MiB).
    * `:callback_timeout` - per host callback budget in ms (default 1000).
    * `:idle_timeout` - longest silence from the backend or caller in ms
      (default: the connection's `stream_timeout`).
    * `:ping_interval` - how often the gateway pings a WebSocket caller in ms
      (default 8000, maximum 10000).
    * `:ping_timeout` - how long a WebSocket caller may stay silent in ms once
      it has answered a ping or Incus has pinged the channel (default: the
      larger of 120000 and `:idle_timeout`; at least twice `:ping_interval`).
      One message larger than 256 KiB gives it this time for each 256 KiB.
      A value below `:idle_timeout` can close a live caller that does not read
      a quiet channel for that long, such as an Incus server during a copy.
    * `:max_lifetime` - absolute budget for one relayed exchange in ms
      (default 1 hour).
    * `:max_request_bytes` / `:max_response_bytes` - body budgets (default:
      the connection's `max_stream_bytes`).
    * `:max_chunk_bytes` - largest body chunk read at once (default: the
      connection's `max_chunk_bytes`).
    * `:max_header_bytes` - request header budget (default 64 KiB).
    * `:identity_scope` - which addresses the host identity may advertise:
      `:public` (default) allows only public IPs and dotted DNS names;
      `:local` also allows loopback and private-network IPs, `localhost`,
      `*.localhost` and single-label names, for a gateway that listens on
      loopback or a private network. See `Opsmaru.Incus.Gateway.Identity`.

  The HTTP Plug and its relay compile only when Plug is available; client-only
  consumers need neither Plug nor Cowboy.
  """

  alias Opsmaru.Incus.Connection

  @enforce_keys [:connection, :host, :admission]
  defstruct [
    :connection,
    :host,
    :host_config,
    :admission,
    :idle_timeout,
    :ping_timeout,
    :max_request_bytes,
    :max_response_bytes,
    :max_chunk_bytes,
    ping_interval: 8_000,
    recheck_interval: 5_000,
    max_identity_bytes: 1_048_576,
    callback_timeout: 1_000,
    max_lifetime: 3_600_000,
    max_header_bytes: 65_536,
    identity_scope: :public
  ]

  @type t :: %__MODULE__{}

  @keys [
    :connection,
    :host,
    :host_config,
    :admission,
    :recheck_interval,
    :max_identity_bytes,
    :callback_timeout,
    :idle_timeout,
    :ping_interval,
    :ping_timeout,
    :max_lifetime,
    :max_request_bytes,
    :max_response_bytes,
    :max_chunk_bytes,
    :max_header_bytes,
    :identity_scope
  ]

  @doc "Validate an immutable gateway configuration without any I/O."
  def new!(opts) do
    unless Keyword.keyword?(opts) and Keyword.keys(opts) -- @keys == [] and
             length(opts) == length(Enum.uniq(Keyword.keys(opts))),
           do: raise(ArgumentError, "invalid gateway options")

    connection = connection!(Keyword.get(opts, :connection))
    host!(Keyword.get(opts, :host))
    admission!(Keyword.get(opts, :admission))

    gateway =
      struct!(
        __MODULE__,
        Keyword.merge(
          [
            idle_timeout: connection.stream_timeout,
            max_request_bytes: connection.max_stream_bytes,
            max_response_bytes: connection.max_stream_bytes,
            max_chunk_bytes: connection.max_chunk_bytes
          ],
          opts
        )
      )

    bounded!(gateway.recheck_interval, 4..5_000, "recheck_interval")
    bounded!(gateway.max_identity_bytes, 1..4_194_304, "max_identity_bytes")
    bounded!(gateway.callback_timeout, 1..30_000, "callback_timeout")
    bounded!(gateway.idle_timeout, 1..3_600_000, "idle_timeout")
    bounded!(gateway.ping_interval, 10..10_000, "ping_interval")

    # Two minutes is the TCP user timeout incusd sets on an exec connection.
    gateway = %{
      gateway
      | ping_timeout: gateway.ping_timeout || max(120_000, gateway.idle_timeout)
    }

    bounded!(gateway.ping_timeout, (2 * gateway.ping_interval)..3_600_000, "ping_timeout")
    bounded!(gateway.max_lifetime, 1..86_400_000, "max_lifetime")
    bounded!(gateway.max_request_bytes, 0..1_099_511_627_776, "max_request_bytes")
    bounded!(gateway.max_response_bytes, 0..1_099_511_627_776, "max_response_bytes")
    bounded!(gateway.max_chunk_bytes, 1..1_048_576, "max_chunk_bytes")
    bounded!(gateway.max_header_bytes, 1_024..1_048_576, "max_header_bytes")

    unless gateway.identity_scope in [:public, :local],
      do: raise(ArgumentError, "invalid gateway identity_scope")

    gateway
  end

  defp connection!(%Connection{} = connection), do: connection

  defp connection!(_),
    do: raise(ArgumentError, "gateway requires a host-selected Opsmaru.Incus.Connection")

  defp host!(host) do
    unless is_atom(host) and not is_nil(host) and Code.ensure_loaded?(host) and
             function_exported?(host, :ready?, 1) and function_exported?(host, :authorize, 2),
           do: raise(ArgumentError, "gateway host must implement Opsmaru.Incus.Gateway.Host")
  end

  defp admission!(admission) do
    unless (is_atom(admission) and not is_nil(admission)) or is_pid(admission),
      do: raise(ArgumentError, "gateway requires a host-started admission name or pid")
  end

  defp bounded!(value, range, name) do
    unless is_integer(value) and value in range,
      do: raise(ArgumentError, "gateway #{name} must be an integer in #{inspect(range)}")
  end
end

defimpl Inspect, for: Opsmaru.Incus.Gateway do
  def inspect(gateway, _),
    do: "#Opsmaru.Incus.Gateway<#{inspect(gateway.host)} backend and host state redacted>"
end
