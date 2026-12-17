# Core fix 04: hatch observation and team capacity

## Client contract

The mandatory player protocol does not expose current server speed or a game clock. The client therefore cannot safely convert the 600-game-unit hatch delay to a wall-clock deadline. This patch removes the 30-second hatch expiry and unused fixed-speed hatch constants. It does not pretend that its polling interval measures game progress.

- After a successful fork, observe connect_nbr at most once per 2000 ms, with at most one command in flight. A pause, slow speed or delayed reply never proves egg failure.
- Zero or malformed slot replies do not discard the pending egg.
- Critically low food switches to food collection without decrementing pending-egg bookkeeping. Observation resumes through the normal tick when food reaches FOOD_SAFE again.
- A positive slot count authorizes one child-launch attempt. Slot counts are team-wide, not egg identity or reservations. Successful process creation does not prove exec or login success.
- If the local fork() system call fails, keep the pending observation so a later poll can retry.
- Existing leadership/rally deadlines and fork cooldown remain wall-clock strategy budgets, not protocol command expiries. This increment does not convert the entire FSM to a game clock or fix full bounded pipelining.

spawnChildClient now returns bool and is virtual, with a virtual Behavior destructor. The standalone tests override only process creation; their production Sender, Behavior and reply handling remain real. No actual child is launched by those unit cases.

## Server contract

Hatched, unclaimed eggs authorize extra connections. Previously both connect_nbr and the login remaining-slot count subtracted those eggs, while egg claims were still rejected at the original team limit.

The corrected count is base/grown capacity minus connected players plus hatched, unclaimed eggs. Claiming an egg grows connected-player storage and permanent capacity by one before consuming the egg slot. The allocation happens before egg/client bookkeeping changes. Removing an unclaimed egg removes its availability without manufacturing a new vacancy. Claimed-player departures continue to free capacity, as before.

Server units cover full teams, spare initial vacancies, multiple eggs, storage growth, slot consumption and removal of an unclaimed egg. The actual-server test uses plain TCP plus GRAPHIC control, changes t while an egg is pending, pauses/resumes the clock and claims the egg above the initial team size.

## Run in WSL

From the repository root:

```bash
make -C server -j2 zappy test-unit OPENSSL_DIR=/usr
python3 tests/server/hatch_capacity_test.py
make -C client all test OPENSSL_DIR=/usr
make -C client test-hatch-timing test-displacement-recovery test-broadcast-steering test-reply-ownership OPENSSL_DIR=/usr
python3 client/tests/regression/delayed_reply_test.py
python3 client/tests/regression/displacement_socket_test.py
```

Expected: 67 server unit tests across 14 executables; the new actual-server hatch scenario; 137 GoogleTests (previous 125 plus 12 hatch cases); 12 standalone hatch cases; all previous regression suites. The existing broad server integration runner is also recommended: `bash tests/server/run_tests.sh`.

The hatch integration script starts and terminates only its own server on a temporary selected port, with temporary configuration/log files. It requires Linux/WSL signals and built server test certificates. It does not signal an existing game.

## Evidence and limits

The pre-fix server failed four of five newly added capacity tests. After the correction, all 67 server units and all 15 existing integration stages pass. The actual-server hatch/pause/speed-change/claim test passes. Client debug and release builds pass all 12 new hatch cases and the previous 21 recovery cases, 17 reply-ownership cases and 41,904 steering checks. All four earlier real-client TCP scenarios pass.

The 12 new cases are also registered as parameterized GoogleTests. The complete GoogleTest binary was not runnable in this sandbox because its dependencies are unavailable, so run the expected 137-test suite locally. Simulated timestamps cover waits as long as 600,000 ms without sleeping for that duration; the live server test covers actual pause and speed changes over a short interval.

No sanitizer pass, actual child-login race proof or complete live multi-team-game certification is claimed. Anonymous team slots cannot identify this client's egg. General asynchronous participant level-up handling, server displacement output punctuation, release packaging and full bounded pipelining remain separate work.
