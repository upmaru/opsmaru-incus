# Tasks

## 1. Gateway keepalive

- [x] 1.1 Add the validated gateway options `ping_interval` (10..10000 ms, default 8000) and `ping_timeout` (default the larger of 120000 ms and `idle_timeout`, at least twice the interval).
- [x] 1.2 Ping the caller from the Cowboy frontend at the interval, also while input is paused, and between messages at least every 256 KiB of output, except while input is paused.
- [x] 1.3 Close a caller from which no byte arrives for `ping_timeout` once it has answered or the backend has pinged; suspend the timer while input is paused.
- [x] 1.4 Count caller answers as `idle_timeout` activity only on channels the backend has not pinged.
- [x] 1.5 Give the caller `ping_timeout` per 256 KiB of a larger message until it answers the ping behind it.

## 2. Verification (fixtures only)

- [x] 2.1 A backend that pings and a client that requires pings: the stream outlives the client's deadline, and the backend still gets its own pongs.
- [x] 2.2 A client that stops answering is closed after `ping_timeout` while the backend keeps pinging; backend connection and slot are released and telemetry reports `:idle`.
- [x] 2.3 A client that is slow but alive receives a large output that takes several times `ping_timeout`; the test fails without the pings in the output.
- [x] 2.4 A caller whose input is paused for longer than `ping_timeout` is not closed.
- [x] 2.5 A quiet console whose client answers outlives `idle_timeout`; one whose client never answers ends at `idle_timeout`, not at a shorter `ping_timeout`.
- [x] 2.6 A backend that stops pinging still ends the exchange at `idle_timeout`.
- [x] 2.7 The pinned Go exec, console and events drivers pass unchanged with a short ping interval.
- [x] 2.8 A slow client that needs several times `ping_timeout` for one message of 1 MiB is not closed, and the ordinary limit returns afterwards; the test fails without the longer allowance.

## 3. Documentation and checks

- [x] 3.1 Document the options, limits and known cases in `docs/gateway.md` and the moduledocs, add the changelog entry, and run `mise run check`.
