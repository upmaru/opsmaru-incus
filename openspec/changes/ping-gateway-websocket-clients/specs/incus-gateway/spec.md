# Spec Delta

## ADDED Requirements

### Requirement: WebSocket caller keepalive

The gateway SHALL answer backend pings itself and SHALL send its own pings to the caller at a fixed interval of at most 10 seconds for as long as the exchange is open, except while a write to the caller is blocked. Once a caller has answered a ping, or the backend has pinged the channel, a caller from which no byte arrives for `ping_timeout` SHALL be closed, and the frontend, the backend connection and the admission slot SHALL be released. A caller that has never answered on a channel the backend does not ping SHALL be bounded by `idle_timeout` only. By default `ping_timeout` MUST NOT be shorter than `idle_timeout`.

A caller that keeps reading MUST NOT be closed for late answers: time during which the gateway has paused reading from the caller SHALL NOT count, and output SHALL carry additional pings between messages at a bounded byte distance. Behind a single message larger than that distance, the caller SHALL have `ping_timeout` for each such distance in the message, until it answers a ping sent after the message. Message boundaries SHALL NOT change. On a channel the backend does not ping, an answer from the caller SHALL count as activity for `idle_timeout`. On a channel the backend has pinged it SHALL NOT, so that a silent backend is still noticed.

#### Scenario: Quiet event stream

- **WHEN** an event stream carries no event and the caller requires a ping or data within a deadline longer than the ping interval
- **THEN** the caller receives gateway pings in time and the stream stays open

#### Scenario: Caller vanishes while Incus keeps pinging

- **WHEN** a caller stops answering without closing its connection and the backend keeps pinging
- **THEN** the exchange ends after `ping_timeout`, the backend connection closes and the admission slot is released

#### Scenario: Slow caller

- **WHEN** a caller reads a large output so slowly that the output takes several times `ping_timeout`
- **THEN** the caller receives the whole output and the exchange stays open

#### Scenario: Slow caller and one large message

- **WHEN** a caller takes longer than `ping_timeout` to read a single message that is larger than the ping distance, at a rate that would keep it connected during smaller messages
- **THEN** the exchange stays open, and the ordinary `ping_timeout` applies again once the caller has answered a ping sent after the message

#### Scenario: Quiet console

- **WHEN** neither side of a channel that the backend does not ping sends data and the caller answers pings
- **THEN** the channel stays open beyond `idle_timeout`

#### Scenario: Caller that never reads

- **WHEN** a caller never answers a ping on a channel the backend does not ping, such as the control channel of the official console client
- **THEN** `ping_timeout` does not apply and the channel ends no earlier than `idle_timeout`

#### Scenario: Backend falls silent

- **WHEN** a backend that has pinged a channel stops sending and the caller keeps answering pings
- **THEN** the exchange ends after `idle_timeout`
