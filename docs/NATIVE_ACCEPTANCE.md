# Native acceptance and overlapping incantations

## Scope

Fixes 01 through 07 are the baseline. This increment changes the plain AI client's reply ledger, not server gameplay, the wire protocol, AI strategy, the paused-start policy, or GUI rendering.

The final combined run exposed a real overlap: another ritual can raise a player while that player's own incantation still owes a later anonymous `ko`. Previously Agent treated any level-up as the terminal success of its pending incantation. That freed the slot early, so the later `ko` consumed the following command's reply slot. A subsequent typed response then correctly triggered fail-closed FIFO protection.

## Resolution

A level-up during our isolated incantation marks a provisional completion. Sender retains its slot and submits exactly one `inventaire` immediately behind it, within the existing ten-command limit.

- Own ritual succeeded: the next typed inventory reply proves there is no additional incantation terminal reply. Resolve the incantation once, then consume the witness.
- Another ritual raised us and ours later fails: consume that anonymous `ko` against the incantation, then consume the typed inventory witness normally.
- Incantation progress remains nonterminal. Other participant notifications do not reserve reply slots.
- No wall-clock timeout is introduced. Pausing while the witness is pending is safe.
- Cancellation and displacement retain the already-sent witness and incantation ownership. Reset clears provisional state only when the connection closes.
- The incantation dependency barrier must be isolated. Unexpected extra queued commands fail closed rather than guessing ownership or sending command eleven.

The probe is a standard read-only command. It does not mutate the world or introduce a protocol extension. The original general rule against typed replies skipping arbitrary FIFO entries remains intact. The sole implicit completion is the exact reserved inventory successor after a recorded level-up.

## Running

Linux or WSL, Python 3 standard library, `/proc`, and built native executables are required. No Godot or downloaded dependencies are needed for the acceptance harness itself.

```bash
make native OPENSSL_DIR=/usr
python3 tests/acceptance/test_harness.py
make test-native-acceptance OPENSSL_DIR=/usr
```

A fresh timestamped directory under `logs/` contains configuration, binary hashes, seed, parent and child logs, GRAPHIC observer records, and `summary.json`. An existing output directory is never overwritten.

```bash
python3 tests/acceptance/native_acceptance.py \
  --output "$HOME/zappy-acceptance-$(date +%Y%m%d-%H%M%S)"
```

Optional selectors: `--scenario multi`, `--scenario reproduction`, or `--scenario victory`. `--server`, `--client`, and `--seed` permit explicit executable and seed selection. Duration parameters are bounded; silence never means success. A typical full run lasts approximately a minute, with higher explicit limits for reproduction and victory failures.

## What the scenarios prove

### Multi: standard game rules, four teams, ten real AI clients each

Uses stock resource values, normal ascension, a 10x10 map and initial t=100. Forking is disabled in this scenario to keep the initial population fixed. The existing server interprets `-c` as total initial capacity divided among teams, so this fixture passes `-c 40`, not `-c 10`. This increment deliberately does not change that existing CLI behavior.

Requires all forty logins, progress by every team, observed level advancement, survival through the controlled pause, a four-second pause at t=1, a speed change that does not unpause the game, and resumed play at several speeds. Natural deaths in the remaining bounded run are recorded, not mistaken for a process crash. At least half the initial actors must remain alive at the end. Every premature connection/FIFO failure is an error, even if the client returns zero.

The server is then stopped normally. Clients must exit without harness termination signals.

### Reproduction: actual parent, fork/exec, native child login

One real AI starts with a full one-player team under normal ascension rules. Only the resource distribution is a diagnostic rich fixture. No AI policy is replaced or scripted.

The AI must reach its real reproduction decision, lay an egg, survive a controlled pause and speed change before hatching, and launch a child that actually logs in and claims the egg. GRAPHIC records must show egg creation, hatch and claim in order. A live child must exist in the parent's owned process group, not merely a successful parent `fork()` return. Duplicate claims are rejected. Server shutdown must let both parent and child exit naturally.

### Victory: diagnostic end-to-end lifecycle

One real AI uses rich food/linemate and `ZAPPY_EASY_ASCENSION=1`. The AI itself must issue its commands, reach observed level 8, produce the winning team notification, and exit along with the server. Easy mode deliberately bypasses normal participant/resource/delay requirements.

**This is not proof of a normal six-player level-8 AI strategy victory.** Nor is the short multi-team scenario a long-duration endurance test.

## Process ownership and cleanup

Every launched server and root AI gets a private process group. Forked AI children inherit their parent's group. The harness signals only those owned groups. It never invokes `pkill`, `killall`, a Git reset, or a user-directory cleanup.

Successful scenarios first verify natural exits. Cleanup is a failure fallback, not a substitute for passing shutdown assertions. Linux zombie entries are not counted as live processes. The harness uses private runtime directories and an executable symlink for the AI's existing child-launch path, so child logs do not spill into the checkout's normal logs.

## Regression checks

```bash
make check-core OPENSSL_DIR=/usr
make check-build
python3 tests/acceptance/test_harness.py
```

`check-core` includes the new three-scenario actual-client TCP test. Those deterministic peer tests separately cover own success, overlapping `ko`, and a delayed witness beyond the former three-second cutoff. They are not presented as real-server acceptance.

The dependency-free reply suite now has 25 cases. Existing prepared GoogleTest dependencies are still needed by `check-core`; this increment never downloads them automatically.

## Remaining boundary

A green local run supports freezing native core work after review and merge, subject to the stated scope. It is not blanket school-subject certification, optional WSS certification, sanitizer evidence, or a Godot export result. The first GUI gate remains an actual Linux export and launch on the intended graphics backend, followed by the shader lab work.
