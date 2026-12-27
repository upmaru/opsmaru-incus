# Design

## What Incus does

Read in the module cache at v7.0.1 (the pinned reference) and v7.5.1, whose behavior is the same except where noted.

| Channel | incusd | Official client |
| --- | --- | --- |
| events | Pings at once and every 10 s with payload `keepalive`; closes when more than two pings are unanswered, 30 s after the first (`internal/server/events/connections.go`) | Always reading. From 7.5 a 30 s read deadline, extended by data and pings (`client/incus_events.go`) |
| exec, every fd | Pings at once and every 10 s; ignores missing pongs; sets TCP keepalive and a 2 minute TCP user timeout (`cmd/incusd/instance_exec.go`, `shared/tcp`) | Reads every connection, partly only to "consume pings from server" (`client/incus_instances.go`) |
| console data | Never pings | Always reading |
| console control | Never pings | **Never reads**, so it never answers a ping (`ConsoleInstance`, `cmd/incus/console_unix.go`) |
| migration | Never pings | The peer is another incusd. During a storage volume transfer neither side reads the control connection (`cmd/incusd/migrate_storage_volumes.go`); the wait "can potentially take multiple hours" |

The Go client answers pings only from inside a read call, after everything queued in front of the ping has been read.

## Decision 1: the gateway pings, it does not forward

Forwarding the pings of Incus was the alternative. It is rejected because:

- Incus never pings a console, so a console client would still see no ping.
- The relay stops reading from Incus while a batch waits for a slow client. Forwarded pings, and the answers to Incus, would then depend on the slowest client. incusd would close an event listener whose pongs come late.
- Ping and pong are hop-local in RFC 6455 and already so in this gateway. Answering Incus locally keeps working unchanged.

The cost is that a ping no longer proves that Incus is alive. The gateway keeps judging that itself: on a channel that Incus has pinged, client answers do not refresh `idle_timeout`. If Incus falls silent there, the exchange still ends after `idle_timeout`.

The interval defaults to 8 s and may not exceed 10 s, the interval of incusd. The margin keeps the gap between pings below 10 s when a timer fires late. The first ping is sent one interval after the upgrade.

## Decision 2: which clients must answer

Closing every client that does not answer would break working clients: the official console control connection never answers, and a migration control connection stops being read for as long as a transfer runs. `ping_timeout` therefore applies once either is true:

- the client has answered a ping, so it is known to read this connection; or
- Incus has pinged this channel, so the protocol requires the client to read it. All official exec and events connections do.

A channel for which neither holds is bounded by `idle_timeout`, as today. No backend ping refreshes that clock there, so a vanished client does not outlive it unless Incus keeps sending output.

The default is `max(120_000, idle_timeout)`. Two minutes is the TCP user timeout incusd gives an exec connection. The `idle_timeout` floor covers a client that answered once and then legitimately stops reading, such as a migration control connection after its handshake: it is never closed earlier than before. A host that sets `ping_timeout` below `idle_timeout` gives that up.

## Decision 3: a slow client that still reads

A pong is late by the time the client needs to read what is queued in front of the ping. With megabytes in socket buffers and a slow link this exceeds any reasonable timeout, so "no pong within T" alone is wrong. Three measures:

1. **Any bytes count.** The timer is Cowboy's receive timer, which restarts on every read from the socket, including part of a large frame. A client that is uploading is never silent.
2. **Pings travel with the output.** The gateway puts a ping between messages at least every 256 KiB of output, so a backlog contains regular points at which the client answers. A client is closed only if it reads less than 256 KiB in `ping_timeout`, about 2 KiB/s by default.

   No ping fits inside one message: Cowboy's frame encoder cannot send fragments, and its handler has no access to the socket. Behind a message of more than 256 KiB (up to `connection.max_response_bytes`, 8 MiB by default) the client instead has `ping_timeout` for each 256 KiB, so the required rate stays the same. The ping after such a message has its own payload, `keepalive-<n>`, which later pings repeat. Its answer proves that the message was read and restores the ordinary limit. The cost is that a client that vanishes behind one 8 MiB message can hold its slot for 64 minutes at the default limit, unless `max_lifetime` ends the exchange first. The operating system usually ends such a connection sooner, because the data is never acknowledged.
3. **Time in which the gateway does not listen does not count.** The timer is off while the gateway has paused reading from the caller. While one write to the client is blocked, Cowboy's timer advances at most one of its ten steps. A write that never completes is bounded by `idle_timeout`, as before.

No extra pings are added to the output while reading is paused, because the answers could not be read, and the Go client would wait up to one second for each of them when its own writes are blocked. The pings of the interval go on, as those of incusd do: a client whose upload is stalled may still need a frame within its own deadline.

Counting a completed write as a sign of life was rejected: the kernel accepts writes for a vanished client until its buffer is full, which takes hours at the rate of a quiet shell.

A client that is alive but reads nothing cannot be told apart from a vanished one at this level, and is closed.

## Decision 4: closing

Cowboy's timer closes the client with code 1000 and ends the frontend process, which closes the backend connection and releases the slot through the existing path. The exchange reports `:idle`. Cowboy checks the timer in ten steps, so the close comes up to a tenth later than `ping_timeout`.

## Not solved here

The official `incus console` never reads its control connection. Incus does not ping it and the client sends nothing on it except a window resize, so it still reaches `idle_timeout`, and incusd ends the console when it closes. This is unchanged by this change. A client that reads its control connection keeps a quiet console open.
