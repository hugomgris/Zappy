# Core fix 05: bounded pipelining

Incremental on fixes 01 through 04. Client only. No server, GUI, shader or protocol syntax changes.

## Submission and ownership

Production behaviour uses atomic Sender::submit(line, callback), not separate send/expect operations. A pump reserves a FIFO reply slot before calling transport. Bytes accepted into the transport queue count as sent even when not completely written to TCP. They cannot safely be withdrawn.

Bounds:
- 10 outstanding terminal replies.
- 64 accepted, unsent Sender entries. A full local queue returns WouldBlock without accepting the command or failing the connection.
- Navigation stages at most 32 unsent entries, retaining the remaining existing navigation plan locally and refilling it on ticks.
- Behaviour retains up to 16 deferred control submissions when the local Sender queue is full, retrying them on ticks. Exceeding this separate control budget fails closed as a control-flow fault. Ordinary ten-slot saturation is not an error.

The legacy raw send/expect API remains for compatibility and login/test code. Its full-window write is now retryable, not fatal. Gameplay behaviour no longer relies on that split API.

## Dependencies and cancellation

Only known navigation primitives are batched. Player position and orientation change on successful replies, not submission. Vision/inventory decisions, pickup, placement, fork and incantation retain their existing result-dependent FSM boundaries. This is not a speculative AI strategy rewrite.

Terminal callbacks execute before the freed slot is refilled, so a KO can invalidate the unsent tail first. Cancellation and displacement discard obsolete unsent work, but sent commands retain FIFO ownership. Successful sent movements are reconciled even when their original callbacks have been abandoned. No queue-flush protocol extension is introduced and no already-transmitted command is portrayed as retractable.

Incantation progress keeps its slot; participant notifications remain asynchronous. Typed mismatches and I/O failures fail closed. Only a closed connection may reset and discard both queues.

## Validation

`make test-pipeline OPENSSL_DIR=/usr` runs 20 production-linked cases covering drain/refill, local bounds and retry, atomic registration before transport, cancellation/reentry, progress, mismatch, write failure, closed reset, real behaviour movement batching, confirmed state, vision barriers, KO/push/rally invalidation, preserved fork/connect_nbr callbacks, invalid lines, ordering, deferred barrier retry and long-plan refill. The long-plan case intentionally exceeds ordinary perception range to test staging independently of map visibility. All 20 cases are also registered in GoogleTest.

The existing unit sender double retains a callback queue, so first-command decision assertions still refer to the first command rather than the last command in a batch.

`python3 tests/regression/pipeline_socket_test.py` runs the actual client against a deterministic TCP peer. Real incantation callbacks reach level 7, with easy ascension enabled solely for deterministic setup. A valid 64-tile view creates a sixteen-command plan. Ten commands arrive before any movement acknowledgement; the eleventh waits, refill is one-for-one, and vision waits for the entire batch. Separate scenarios test KO, displacement and disconnect.

Prior recovery fixtures were intentionally adapted for batching: all five already-sent movements drain after a push, and the older socket displacement scenario accounts for both a turn and a forward already being sent. These tests still assert recovery, position and ownership, rather than assuming commands can be unsent.

Debug and release builds, all standalone regressions and all eight actual-client TCP scenarios are validated in this delivery. Full GoogleTest execution needs the user's WSL dependencies. No ASan/UBSan, real-server multi-team endurance, GUI or release-readiness certification is claimed. Server source is unchanged.
