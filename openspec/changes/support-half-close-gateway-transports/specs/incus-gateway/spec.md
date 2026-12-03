# Spec Delta

## MODIFIED Requirements

### Requirement: Native raw protocol upgrades

SFTP/NBD upgrades SHALL retain native HTTP negotiation followed by raw binary duplex traffic. Prefetched client/backend bytes, backpressure and supported half-close SHALL be preserved. Invalid upgrades or unsupported HTTP versions SHALL fail before takeover. Raw traffic MUST NOT use WebSocket framing.

The raw relay SHALL read the client socket's messages through the tags its Ranch transport's `messages/0` names, so that it works on `ranch_ssl`, `ranch_tcp` and `Teals.Ranch` listeners. A client read EOF that leaves the socket writable (`:tcp_closed` with `exit_on_close: false`, or `{:teals_read_closed, socket}`) SHALL end only the client-to-backend direction: the relay SHALL shut down writing toward the backend and keep relaying backend output to the client until the backend ends. A transport message that ends the whole connection (OTP `:ssl_closed`, `:teals_closed`) SHALL end both directions. Once one direction has ended, the other SHALL end after it has moved no data for the drain bound, `min(connection timeout, idle_timeout)`, measured from the later of the first EOF and the last data; quiet before the EOF SHALL NOT shorten it, and a direction that is still moving data SHALL NOT be cut by the drain bound. `idle_timeout`, revocation and the absolute `max_lifetime` SHALL still apply.

#### Scenario: Coalesced native greeting

- **WHEN** HTTP upgrade headers and initial protocol bytes arrive in the same read
- **THEN** all initial bytes reach the correct peer exactly once and both directions remain usable after takeover

#### Scenario: Server answers after the client's close_notify

- **WHEN** the host listener runs on `Teals.Ranch`, a client sends a request over an SFTP upgrade and then sends TLS `close_notify`, and the backend reads to EOF before it writes its answer
- **THEN** the backend sees the request followed by EOF, the client receives the whole answer followed by the server's `close_notify`, and the exchange ends without an idle or lifetime interruption

#### Scenario: Active direction outlives the drain bound

- **WHEN** one direction of a raw upgrade has ended and the other keeps moving data for longer than the drain bound
- **THEN** that data reaches its peer in full and the relay ends when the remaining direction ends, or after it moves no data for the drain bound

#### Scenario: Quiet caller half-closes

- **WHEN** a caller sends nothing for longer than the drain bound, within `idle_timeout`, and then ends its writing
- **THEN** the backend sees EOF and its answer, written within the drain bound, reaches the caller before the relay ends

#### Scenario: OTP TLS close

- **WHEN** the host listener runs on `ranch_ssl` and the client sends `close_notify`
- **THEN** both directions end as before, because OTP `:ssl` ends the connection, and gateway resources are released
