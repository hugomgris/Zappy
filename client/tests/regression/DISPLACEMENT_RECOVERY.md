# Core fix 03: displacement and rally recovery

Apply after core fixes 01 and 02. This increment changes only client sources, tests and its Makefile.

## Recovery contract

- Agent routes a valid displacement event to Behavior. Both `deplacement K` (subject spelling) and `deplacement: K` (legacy server spelling) are accepted. K must be one of 1, 3, 5, 7. The server's output spelling is unchanged by this patch and remains a separate compliance item.
- K denotes the direction the push came FROM. The client moves its relative, dead-reckoned position one tile the opposite way, wraps at map edges and does not rotate the victim. It does not gain authoritative absolute spawn coordinates.
- A displacement clears old navigation, cached vision, placement/readiness assumptions and rally leadership/arrival/confirmation state. Recovery selects food or stone collection as appropriate. A displaced leader does not broadcast DONE immediately, avoiding additional commands while old replies are outstanding; peers recover through subsequent rally traffic or existing timeouts.
- Spatial callbacks are detached without calling obsolete failure handlers. Their pending FIFO entries remain until the server replies. A successful late move/turn still updates dead reckoning; old vision/inventory responses cannot mark the old tile fresh. No new tick-driven work is sent until the existing ledger drains.
- Independent fork and connect_nbr callbacks are preserved, along with Forking/WaitingForHatch state and bookkeeping. This patch does not alter hatch timing assumptions.
- Incoming HERE counts only when its server-provided direction is 0, with the existing team and level checks retained.
- Outgoing HERE is deferred until old replies drain. If a previously sent forward command executes after a same-tile RALLY, that arrival is invalidated and a fresh bearing is required. A turn alone does not invalidate same-tile arrival.
- Anonymous HERE messages cannot identify unique senders. A leader additionally requires enough physical players in refreshed vision before beginning its incantation grace. This is a sanity gate, not sender deduplication or team/level authentication. The server still validates actual incantation requirements.

## Tests

From client/ inside Linux/WSL:

```bash
make all test OPENSSL_DIR=/usr
make test-displacement-recovery OPENSSL_DIR=/usr
make test-broadcast-steering OPENSSL_DIR=/usr
make test-reply-ownership OPENSSL_DIR=/usr
python3 tests/regression/delayed_reply_test.py
python3 tests/regression/displacement_socket_test.py
```

There are 21 new production-linked recovery cases, also registered as 21 parameterized GoogleTests. The existing total of 104 should therefore become 125, assuming no other test changes. The standalone target does not need GoogleTest. Its shared case header exercises the real Sender, Behavior and parser through public APIs with an in-memory transport.

Cases cover both wire spellings, malformed input, all four facings and all four source sides at center/edge/corner positions (144 combinations), absent dimensions, pending moves/vision/inventory/pickups, discarded navigation, repeated pushes, incantation completion after abandonment, preserved fork/connect_nbr, HERE locality and identity checks, displaced leaders, deferred arrival confirmation, and both rejection and acceptance at the physical-player gate.

The two new real-TCP scenarios launch the actual client executable against a deterministic peer. They verify Agent routing, mandatory and legacy wire forms, outstanding vision/turn replies, refresh ordering and HERE waiting for a fresh arrival after an outstanding forward move. These do not launch a full production game server.

The fix-01 test 'rally cancellation preserves executed turn' is updated to expect HERE to be deferred, while still asserting that the late turn updates orientation and drains its original ledger slot.

## Not addressed

Full bounded pipelining, general level-up notification handling, hatch/time assumptions, unique peer identities, complete stale-bearing navigation under arbitrary movement, server displacement output punctuation and release packaging remain outside this increment. A live multi-team game and sanitizers are still separate validation tasks.
