# Broadcast steering regression: core fix 02

## Scope and contract

Patch applies after core fix 01. The production change is confined to Navigator::planApproachDirection. Server, protocol, rally state machine and displacement recovery are unchanged.

The bearing K is already relative to the listener. It is not an absolute compass direction and must not be rotated again using currentFacing:

| K | Emitter side | Plan |
|---|---|---|
| 0 | Same tile | Stay |
| 1 | Front | Forward |
| 2 | Front-left | Forward |
| 3 | Left | Left, forward |
| 4 | Back-left | Left, forward |
| 5 | Back | Right, right, forward |
| 6 | Back-right | Right, forward |
| 7 | Right | Right, forward |
| 8 | Front-right | Forward |
| outside 0..8 | Invalid | Stay |

This retains the existing forward-first choice for sectors 2 and 8. It is one approach step from a fresh bearing, not a complete path planner. It does not solve stale bearings after intervening moves/turns, moving emitters or rally/displacement state transitions.

## Run in Linux/WSL

From the client directory:

```bash
make all test OPENSSL_DIR=/usr
make test-broadcast-steering OPENSSL_DIR=/usr
make test-reply-ownership OPENSSL_DIR=/usr
python3 tests/regression/delayed_reply_test.py
```

The existing GoogleTest suite gains two tests, so the previous total of 102 should become 104 if that suite has not otherwise changed. The paired standalone target does not require GoogleTest or network downloads. It does require the sibling server source folder, a C compiler and GNU-compatible section garbage collection, as provided by the Linux/WSL toolchain. It compiles the actual server game.c into a test-only object and links only the reachable direction calculation; it does not start the server or change its sources.

## Coverage and evidence

- 36 exact client plans: sectors 0..8 for each of four orientations.
- 16 invalid-sector checks.
- 32 independent subject-convention checks against the actual server direction function.
- 41,820 server/client pair checks: every listener position, emitter position and orientation on 1x1, 1x7, 6x1, 7x9 and 8x10 boards. For non-coincident tiles, the one-step plan must reduce toroidal Manhattan distance by exactly one. Same-tile emission must produce no movement.
- Total: 41,904 checks. Includes seams, corners, odd/even dimensions, equal-distance half-map ties and degenerate axes.

The old client fails this new harness (19,168 failed checks). The fixed code passes all 41,904 in debug and release. The 17 fix-01 regressions also pass in both profiles, and the two real-socket fix-01 scenarios pass with the rebuilt client.

The full GoogleTest suite was not rerun in the sandbox because its dependencies are unavailable there. Run it locally in WSL. No sanitizer or complete live-rally-game pass is claimed by this increment.
