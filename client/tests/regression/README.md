# Reply ownership: first core-fix increment

This increment targets the December source snapshot. It does not complete the remaining core backlog.

## Contract

- An already-sent command owns one terminal response, even after its behaviour callback is abandoned.
- `cancelAll()` and explicit `checkTimeouts()` notify callbacks once, but retain an empty callback entry until the server's terminal response arrives.
- Typed responses must match the FIFO head; they cannot search ahead. Incantation progress is intermediate, and participant progress notifications do not consume a command reply.
- The live Agent no longer expires gameplay commands after three wall-clock seconds. A paused game and a slow valid command are not transport failures. Silence alone can therefore wait indefinitely; explicit disconnect or I/O/protocol failure stops the agent.
- Abandoned successful turns/moves still update dead reckoning and wrap coordinates. Other stale observations are invalidated, and normal behaviour waits for pending replies to drain before issuing more work.
- A send/ordering failure is terminal for this agent. A full ten-command window fails closed before sending an eleventh command. This is a safety guard, not the future N-wide scheduling implementation.
- Ledger reset is only safe after closing its TCP connection. Automatic reconnect with the previous avatar's state was removed: a replacement connection is a new player, so recovery needs a fresh Agent/process rather than reusing stale level, inventory and behaviour.

## Tests without downloads

From the repository root:

```bash
make -C client all test-reply-ownership OPENSSL_DIR=/usr
python3 client/tests/regression/delayed_reply_test.py
```

Use the appropriate preinstalled OpenSSL directory on your machine. These targets do not invoke the GoogleTest bootstrap. The Python scenarios bind only localhost with an automatically allocated port and start only this client executable. They clean up the child process.

The C++ tests exercise real Sender and Behavior implementations, including cancellation callback re-entry, repeated/typed replies, null callbacks, intermediate notifications, ten-command guard, write failure, reset, abandoned navigation and a rally cancelling a turn. Python drives the actual client executable through delayed replies beyond the old timeout, an asynchronous participant notification, death and disconnect.

## Evidence and limits

Debug build and 17 dependency-free regression cases passed. Two real-socket scenarios passed. See the bundled evidence logs for release results.

A sanitizer build was attempted, but its executable could not start because the sandbox lacks the required libasan.so.6 runtime. This is NOT a sanitizer pass. Full GoogleTest/GoogleMock suites could not be run because those dependencies are unavailable locally; no dependency was downloaded. They still need to be run on the development machine.

No GUI or server source is changed. Broadcast steering, displacement recovery, HERE locality, adaptive hatch timing, actual N-wide scheduling and submission packaging remain separate work. Treat this as ready for local application and regression validation, not as a declaration that the whole client is finished.
