# Core fix 06: mandatory wire spelling and shipped incantation timing

Incremental on core fixes 01 through 05. Production changes are limited to the plain server serializer and three shipped config files. No client or GUI changes.

## Confirmed defects and fixes

- The subject specifies `deplacement <K>\n`. The plain serializer emitted a colon: `deplacement: <K>\n`. It now emits the exact space-delimited form. Bearing calculations, actual movement and WSS JSON remain unchanged. The client still accepts both spellings for compatibility.
- The parser's default was already 300 game units, but server/config, server/config_base and server/config_production overrode it to 120. All three now use 300, matching the subject's 300/t duration. server/config_explained was already correct. Explicit custom delays remain supported for deliberately nonstandard test configurations.

This does not alter incantation scheduling, resource consumption, participant handling, time scaling, the controlled SIGUSR1 startup policy, or the 10-command pipeline. Running processes do not reload configuration; restart after applying.

## Tests

Eight new server unit cases bring the suite from 67 to 75 tests across the existing 14 executables:

- Three shipped-profile delay checks, plus one explicit custom override check.
- Exact plain displacement bytes for all four cardinal bearings, unchanged WSS JSON, unchanged plain incantation progress/final framing.
- Scheduler boundary check: incantation remains incomplete at units 120 and 299, completes at 300, and the following queued forward executes at 307, not before.

Before production changes, all three shipped-profile checks failed (120 rather than 300), and the exact plain displacement check failed on the extra colon. The new scheduler-boundary and compatibility cases already passed, which is why that implementation was not rewritten.

Run from repository root after building the server:

```bash
make -C server all test-unit test OPENSSL_DIR=/usr
python3 tests/server/core_protocol_test.py
python3 tests/server/hatch_capacity_test.py
```

core_protocol_test.py starts its own server on a random port with temporary config/logs and a deterministic 10x10 map. It deliberately does not override DELAY_INCANTATION. Players are moved together onto an existing linemate tile. All four victim orientations are exercised, with exact plain displacement messages asserted. Victims return, then a real incantation takes approximately three seconds at t=100 and releases queued movement afterwards. Initiator and participants retain progress/level-up framing. Extra starting life and deterministic resources are fixture settings only. Wall-clock bounds are deliberately broad (2.5 to 6.5 seconds); exact scheduling boundaries are covered separately by the virtual-time unit test.

The own-server script is a separate, explicit check, not silently added to the existing integration runner. Its three PASS lines complement the runner's existing fifteen stages and the earlier hatch live test.

## Limits

This is a bounded compliance correction, not complete submission certification. Root build/binary packaging, dependency/offline handling, remaining release policy, full multi-team endurance, sanitizer execution and school Linux Godot validation remain separate. No new full GoogleTest result or GUI result is claimed.
