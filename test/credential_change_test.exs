defmodule Opsmaru.Incus.CredentialChangeTest do
  # Every test here fails when the fix it covers is taken out; see
  # openspec/changes/apply-credential-changes.
  use Opsmaru.TestSupport.GatewayCase, async: true

  alias Opsmaru.Incus
  alias Opsmaru.Incus.{ConnectionPool, Context, Error, RawChannel, Server, Transfer, WebSocket}
  alias Opsmaru.TestSupport.WebSocketFixture

  @timeout 5_000
  @ok StreamBackend.json(200, %{type: "sync", metadata: %{}})

  setup context do
    %{
      server: TLSIdentity.generate(context.root, "server", "localhost"),
      old: TLSIdentity.generate(context.root, "old", "localhost"),
      new: TLSIdentity.generate(context.root, "new", "localhost")
    }
  end

  describe "a replaced client certificate" do
    for {label, age} <- [{"newer", 0}, {"older", 3_600}] do
      test "is presented by the next request and transfer when its files are #{label}", env do
        {backend, client} = client(env)
        pooled = %{client | connection: %{client.connection | pool: pool()}}

        calls = [
          fn -> request(client, "GET") end,
          fn -> request(client, "POST") end,
          fn -> request(pooled, "GET") end,
          fn -> request(pooled, "POST") end,
          fn -> Transfer.download(client, "/1.0/file", fn _ -> :ok end) end,
          fn -> Transfer.upload(client, "/1.0/file", ["bytes"]) end
        ]

        for call <- calls, do: assert({:ok, _} = call.())
        assert presented(6) == List.duplicate(env.old.der, 6)

        rotate(client, env.new, unquote(age))
        for call <- calls, do: assert({:ok, _} = call.())
        assert presented(6) == List.duplicate(env.new.der, 6)
        assert StreamBackend.accepted(backend) == 12
      end
    end

    test "is presented by the next raw channel; an open one stays usable", env do
      {_backend, client} = client(env)
      open = fn -> RawChannel.open(client, "/1.0/instances/a/sftp", "sftp") end
      assert {:ok, first} = open.()
      assert presented(1) == [env.old.der]

      rotate(client, env.new)
      assert {:ok, second} = open.()
      assert presented(1) == [env.new.der]

      for channel <- [first, second] do
        assert :ok = RawChannel.send_data(channel, "still open")
        assert {:ok, "still open"} = RawChannel.recv(channel)
        RawChannel.close(channel)
      end
    end

    test "is presented by the next WebSocket; an open one stays usable", env do
      {_backend, client} = client(env)
      open = fn -> WebSocket.open(client, "/1.0/operations/a/websocket?secret=s") end
      assert {:ok, first} = open.()
      assert presented(1) == [env.old.der]

      rotate(client, env.new)
      assert {:ok, second} = open.()
      assert presented(1) == [env.new.der]

      # The backend answers any frame with one message.
      for channel <- [first, second] do
        assert :ok = WebSocket.send_frame(channel, {:binary, "ping"})
        assert {:ok, {:binary, "still open"}} = WebSocket.recv(channel, @timeout)
        WebSocket.close(channel)
      end
    end

    test "is presented by the gateway's next HTTP, WebSocket and raw relay", env do
      {_backend, client} = client(env)
      raw_port = raw_listener(mount(env, client.connection))

      exchanges = fn ->
        assert %{status: 200} = get(env, "/1.0/instances")

        upgrade = fn port, target, headers ->
          socket = RawHTTP.connect(port)
          :ok = RawHTTP.send!(socket, RawHTTP.head("GET", target, [auth() | headers]))
          {transport, socket} = socket
          assert {:ok, "HTTP/1.1 101" <> _} = transport.recv(socket, 0, @timeout)
          transport.close(socket)
        end

        upgrade.(env.port, "/1.0/events", [
          {"connection", "Upgrade"},
          {"upgrade", "websocket"},
          {"sec-websocket-version", "13"},
          {"sec-websocket-key", Base.encode64("0123456789abcdef")}
        ])

        upgrade.(raw_port, "/1.0/instances/a/sftp", [
          {"connection", "Upgrade"},
          {"upgrade", "sftp"}
        ])

        presented(3)
      end

      assert exchanges.() == List.duplicate(env.old.der, 3)
      rotate(client, env.new)
      assert exchanges.() == List.duplicate(env.new.der, 3)
    end

    test "is used once by a mutation that loses its response", env do
      {backend, client} = client(env)
      assert {:ok, _} = request(client, "POST")
      rotate(client, env.new)
      assert {:error, %Error{kind: :uncertain}} = request(client, "POST", "/1.0/drop")
      assert presented(2) == [env.old.der, env.new.der]
      assert StreamBackend.accepted(backend) == 2
    end

    test "takes effect with other key types, a chain and a combined file", env do
      # Issued by one CA that the backend trusts, through an intermediate.
      identities =
        for key <- [{:namedCurve, :ed25519}, {:namedCurve, :secp384r1}, {:rsa, 2048, 65_537}],
            do: issued(key)

      {_backend, client} = client(env, client_cas: Enum.map(identities, & &1.root))
      assert {:ok, _} = request(client, "POST")
      assert presented(1) == [env.old.der]

      for {identity, combined?} <- Enum.zip(identities, [false, true, false]) do
        chain = pem([{:Certificate, identity.leaf}, {:Certificate, identity.intermediate}])
        key = pem([identity.key])
        write!(client.connection.tls[:certfile], if(combined?, do: key <> chain, else: chain))
        write!(client.connection.tls[:keyfile], if(combined?, do: chain <> key, else: key))
        assert {:ok, _} = request(client, "POST")
        assert presented(1) == [identity.leaf]
      end
    end

    test "takes effect with only a fingerprint as trust", env do
      # This backend does not trust its own CA, so it sends its certificate alone.
      {_backend, client} = client(env)
      fingerprint = Base.encode16(:crypto.hash(:sha256, env.server.der), case: :lower)
      tls = client.connection.tls |> Keyword.delete(:cacertfile)
      tls = Keyword.put(tls, :fingerprint, fingerprint)
      client = %{client | connection: %{client.connection | tls: tls}}

      assert {:ok, _} = request(client, "POST")
      rotate(client, env.new)
      assert {:ok, _} = request(client, "POST")
      assert presented(2) == [env.old.der, env.new.der]
    end
  end

  describe "changed trust with a TLS 1.2 server that resumes sessions" do
    for pooled? <- [false, true] do
      test "refuses a replaced CA and another fingerprint (pool: #{pooled?})", env do
        {_backend, client} = client(env, versions: [:"tlsv1.2"])
        pool = if unquote(pooled?), do: pool()
        connection = %{client.connection | pool: pool}
        client = %{client | connection: connection}
        right = Base.encode16(:crypto.hash(:sha256, env.server.der))
        pinned = &%{client | connection: %{connection | tls: connection.tls ++ [fingerprint: &1]}}

        # OTP stores a session shortly after its handshake; ask more than once.
        for _ <- 1..3 do
          assert {:ok, _} = request(client, "POST")
          Process.sleep(50)
        end

        assert {:ok, _} = request(pinned.(right), "POST")
        assert length(presented(4)) == 4

        for method <- ["GET", "POST"] do
          assert {:error, %Error{kind: :connection}} =
                   request(pinned.(String.duplicate("a", 64)), method)
        end

        File.cp!(env.new.cafile, connection.tls[:cacertfile])

        for method <- ["GET", "POST"],
            do: assert({:error, %Error{kind: :connection}} = request(client, method))

        refute_received {:presented, _}
      end
    end
  end

  test "unusable files are refused before a connection is opened, without naming them", env do
    # A plain listener: any connection attempt stays in its backlog.
    {:ok, listener} = :gen_tcp.listen(0, [:binary, ip: {127, 0, 0, 1}, active: false])
    {:ok, port} = :inet.port(listener)
    client = connect(env, port, timeout: 300, stream_timeout: 300)
    %{certfile: certfile, keyfile: keyfile} = Map.new(client.connection.tls)

    [cert, key, other_key] =
      Enum.map([env.old.certfile, env.old.keyfile, env.new.keyfile], &File.read!/1)

    chain = cert <> File.read!(env.new.certfile)

    cases = [
      {"key of another certificate", cert, other_key},
      {"two keys", cert, key <> other_key},
      {"encrypted key", cert, encrypted(key)},
      {"missing certificate", nil, key},
      {"missing key", cert, nil},
      {"empty certificate", "", key},
      {"empty key", cert, ""},
      {"cut certificate", cut(cert, 0.6), key},
      {"cut key", cert, cut(key, 0.6)},
      {"cut chain", cut(chain, 0.8), key}
    ]

    calls = [
      {:connection, fn -> request(client, "GET") end},
      {:connection, fn -> request(client, "POST") end},
      {:connection, fn -> Transfer.upload(client, "/1.0/file", ["bytes"]) end},
      {:upgrade_failed, fn -> RawChannel.open(client, "/1.0/instances/a/sftp", "sftp") end},
      {:websocket_upgrade, fn -> WebSocket.open(client, "/1.0/events") end}
    ]

    for {label, cert, key} <- cases do
      write!(certfile, cert)
      write!(keyfile, key)

      for {kind, call} <- calls do
        assert {:error, %Error{} = error} = call.()
        assert {label, error.kind} == {label, kind}
        # Not only the redacted form: the struct must not hold any of it.
        shown = inspect(error, structs: false, limit: :infinity)
        for secret <- [env.root, "PRIVATE KEY", "CERTIFICATE"], do: refute(shown =~ secret)
      end

      assert {label, :gen_tcp.accept(listener, 0)} == {label, {:error, :timeout}}
    end

    :gen_tcp.close(listener)
  end

  # Raw upgrades need the gateway's Cowboy handler in front of the Plug.
  defp raw_listener(gateway) do
    ref = {__MODULE__, make_ref()}
    opts = %{gateway: gateway, fallback: {:cowboy_static, []}}
    dispatch = :cowboy_router.compile([{:_, [{:_, Gateway.CowboyHandler, opts}]}])
    socket = %{socket_opts: [ip: {127, 0, 0, 1}, port: 0]}
    {:ok, _} = :cowboy.start_clear(ref, socket, %{env: %{dispatch: dispatch}})
    on_exit(fn -> :cowboy.stop_listener(ref) end)
    :ranch.get_port(ref)
  end

  # The backend reports the client certificate of every connection it serves.
  defp client(env, opts \\ []) do
    {cas, opts} = Keyword.pop(opts, :client_cas, [])
    trusted = Path.join(env.root, "client-cas.pem")

    write!(
      trusted,
      File.read!(env.old.cafile) <>
        File.read!(env.new.cafile) <> pem(Enum.map(cas, &{:Certificate, &1}))
    )

    test = self()

    backend =
      start_supervised!(
        {StreamBackend,
         [
           tls: env.server,
           client_ca: trusted,
           observer: spawn_link(fn -> Process.sleep(:infinity) end),
           script: fn conn ->
             {:ok, der} = :ssl.peercert(conn.socket)
             send(test, {:presented, der})
             serve(conn, Map.new(conn.head.headers))
           end
         ] ++ opts}
      )

    {backend, connect(env, StreamBackend.port(backend))}
  end

  # The client gets its own copies, so a test never changes the server's files.
  defp connect(env, port, opts \\ []) do
    paths =
      for {key, source} <- [
            cacertfile: env.server.cafile,
            certfile: env.old.certfile,
            keyfile: env.old.keyfile
          ] do
        path = Path.join(env.root, "host-#{key}")
        File.cp!(source, path)
        {key, path}
      end

    %Incus{
      connection:
        Connection.https!("https://localhost:#{port}", [owner: :fixture, tls: paths] ++ opts),
      context: Context.new!(owner: :fixture, identity: :verified, ready?: fn -> true end),
      server: %Server{api_extensions: []}
    }
  end

  defp serve(%{head: %{target: "/1.0/drop"}}, _headers), do: :ok

  defp serve(conn, %{"upgrade" => "websocket"} = headers) do
    key = headers["sec-websocket-key"] <> "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

    StreamBackend.write(conn, [
      "HTTP/1.1 101 Switching Protocols\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n",
      "Sec-WebSocket-Accept: #{Base.encode64(:crypto.hash(:sha, key))}\r\n\r\n"
    ])

    {:ok, _frame} = :ssl.recv(conn.socket, 0, @timeout)
    StreamBackend.write(conn, WebSocketFixture.frame(2, "still open"))
    StreamBackend.await_close(conn)
  end

  defp serve(conn, %{"upgrade" => protocol}) do
    StreamBackend.write(conn, [
      "HTTP/1.1 101 Switching Protocols\r\nConnection: Upgrade\r\nUpgrade: #{protocol}\r\n\r\n"
    ])

    {:ok, bytes} = :ssl.recv(conn.socket, 0, @timeout)
    StreamBackend.write(conn, bytes)
    StreamBackend.await_close(conn)
  end

  defp serve(conn, _headers) do
    {conn, _hash, _size} = StreamBackend.read_body(conn)
    StreamBackend.write(conn, @ok)
  end

  defp request(client, method, path \\ "/1.0/probe"),
    do: Incus.raw_query(client.connection, client.context, method, path, [])

  defp pool do
    start_supervised!({ConnectionPool, []}, id: make_ref())
  end

  defp presented(count) do
    for _ <- 1..count do
      assert_receive {:presented, der}, @timeout
      der
    end
  end

  # As a host would: write the new file beside the old one and rename it.
  defp rotate(client, identity, age \\ 0) do
    for {key, source} <- [certfile: identity.certfile, keyfile: identity.keyfile] do
      path = client.connection.tls[key]
      next = path <> ".next"
      File.cp!(source, next)
      File.touch!(next, System.os_time(:second) - age)
      File.rename!(next, path)
    end
  end

  defp write!(path, nil), do: File.rm!(path)
  defp write!(path, bytes), do: File.write!(path, bytes)

  defp cut(bytes, part), do: binary_part(bytes, 0, trunc(byte_size(bytes) * part))

  defp pem(entries) do
    :public_key.pem_encode(for {type, der} <- entries, do: {type, der, :not_encrypted})
  end

  defp encrypted(key) do
    [entry] = :public_key.pem_decode(key)
    cipher = {~c"AES-128-CBC", :crypto.strong_rand_bytes(16)}
    decoded = :public_key.pem_entry_decode(entry)

    :public_key.pem_encode([
      :public_key.pem_entry_encode(:ECPrivateKey, decoded, {cipher, ~c"password"})
    ])
  end

  defp issued(key) do
    ca = [key: {:namedCurve, :secp256r1}, digest: :sha256]
    chain = %{root: ca, intermediates: [ca], peer: [key: key, digest: :sha256]}

    %{client_config: client, server_config: server} =
      :public_key.pkix_test_data(%{client_chain: chain, server_chain: chain})

    issuer? = fn ca, cert -> :public_key.pkix_is_issuer(cert, ca) end
    leaf = client[:cert]
    # Each side is given its own intermediate and the other side's root.
    intermediate = Enum.find(client[:cacerts], &issuer?.(&1, leaf))
    root = Enum.find(server[:cacerts], &issuer?.(&1, intermediate))
    %{leaf: leaf, intermediate: intermediate, root: root, key: client[:key]}
  end
end
