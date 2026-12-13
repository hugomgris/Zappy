#!/usr/bin/env bash
# Server integration tests. Run from anywhere: `make -C server test` (or `bash tests/server/run_tests.sh`).
# Uses the server binary at server/zappy on its own port, so it never touches a game you have running.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
SERVER_DIR="$REPO_ROOT/server"
SERVER_BIN="$SERVER_DIR/zappy"
PORT="${ZAPPY_TEST_PORT:-18674}"
PLAIN_PORT="${ZAPPY_PLAIN_PORT:-18675}"
TMP_DIR="$(mktemp -d)"
SRV_PID=""
SRV_LOG=""
RUN_NO=0

cleanup() {
    if [ -n "$SRV_PID" ] && kill -0 "$SRV_PID" 2>/dev/null; then
        kill "$SRV_PID" 2>/dev/null || true
        wait "$SRV_PID" 2>/dev/null || true
    fi
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT

# A sanitizer build (`make sanitize`) reports memory errors and undefined behaviour on the
# server's stderr. Nothing else reads that log, so we look for the reports ourselves: without
# this check the ASan/UBSan CI job could never fail on a finding.
SAN_PATTERN='runtime error:|ERROR: AddressSanitizer|ERROR: LeakSanitizer|SUMMARY: (Address|Undefined|Leak)Sanitizer'

check_sanitizers() {   # $1 = log file, $2 = label
    if grep -aEq "$SAN_PATTERN" "$1"; then
        echo "FAIL: sanitizer report in the server log ($2):"
        grep -aE -B2 -A14 "$SAN_PATTERN" "$1" | head -80
        exit 1
    fi
}

assert_alive() {       # the server must still be running when a test ends
    if ! kill -0 "$SRV_PID" 2>/dev/null; then
        echo "FAIL: the server died during the test (last log lines):"
        tail -n 30 "$SRV_LOG"
        exit 1
    fi
}

# The server runs here with the shipped `config`, so it must be able to open its log file.
# (Regression guard: a bug once left the logger with a NULL path: "log_init: fopen: Bad address".
# Without a log file the startup lines do not even reach the terminal, so check for it explicitly.)
check_log_opened() {   # $1 = file with the server output
    if grep -aq "log_init: fopen" "$1"; then
        echo "FAIL: the server could not open its log file:"
        grep -a "log_init: fopen" "$1"
        exit 1
    fi
}

wait_port() {
    for _ in $(seq 1 50); do
        if python3 -c "import socket; s=socket.create_connection(('127.0.0.1', $PORT), 0.2); s.close()" 2>/dev/null; then
            return 0
        fi
        sleep 0.2
    done
    echo "FAIL: timed out waiting for the server on port $PORT"
    [ -n "$SRV_LOG" ] && tail -n 30 "$SRV_LOG"
    return 1
}

start_server() {
    RUN_NO=$((RUN_NO + 1))
    SRV_LOG="$TMP_DIR/server_$RUN_NO.log"
    (cd "$SERVER_DIR" && exec "$SERVER_BIN" -p "$PLAIN_PORT" --wss-port "$PORT" -x 10 -y 10 -n team1 team2 -c 20 -t 100 "$@" > "$SRV_LOG" 2>&1) &
    SRV_PID=$!
    wait_port
    kill -USR1 "$SRV_PID"      # the server starts paused: SIGUSR1 starts the game clock
    sleep 0.5
    check_log_opened "$SRV_LOG"
}

stop_server() {
    if [ -n "$SRV_PID" ] && kill -0 "$SRV_PID" 2>/dev/null; then
        kill "$SRV_PID" 2>/dev/null || true
        wait "$SRV_PID" 2>/dev/null || true
    fi
    SRV_PID=""
    check_sanitizers "$SRV_LOG" "run $RUN_NO"     # the process is gone: its final report (leaks) is in the log
}

# Start the server for 2 seconds with optional extra environment (e.g. `env ZAPPY_SEED=42`).
# Output goes to $SEED_LOG. Called directly (not inside $(...)) so a sanitizer finding really stops the script.
SEED_LOG=""
run_seed() {
    SEED_LOG="$TMP_DIR/seed_$RANDOM.log"
    set +e
    (cd "$SERVER_DIR" && "$@" timeout 2 "$SERVER_BIN" -p "$PLAIN_PORT" --wss-port "$PORT" -x 10 -y 10 -n team1 team2 -c 6 -t 100 > "$SEED_LOG" 2>&1)
    set -e
    check_log_opened "$SEED_LOG"
    check_sanitizers "$SEED_LOG" "seed run"
}

echo "=== 1. Missing config file (must not crash) ==="
mkdir -p "$TMP_DIR/noconf"
cp -r "$SERVER_DIR/certs" "$TMP_DIR/noconf/"
set +e
(cd "$TMP_DIR/noconf" && timeout 3 "$SERVER_BIN" -p "$PLAIN_PORT" --wss-port "$PORT" -x 10 -y 10 -n team1 team2 -c 6 -t 100 > "$TMP_DIR/noconf.log" 2>&1)
RC=$?
set -e
if [ "$RC" -ne 124 ]; then      # 124 = still running when `timeout` stopped it
    echo "FAIL: server exited early with code $RC"
    cat "$TMP_DIR/noconf.log"
    exit 1
fi
check_sanitizers "$TMP_DIR/noconf.log" "no-config run"
echo "PASS (server stayed alive without config)"

echo "=== 2. RNG seed randomness & ZAPPY_SEED determinism ==="
run_seed;           S1=$(grep -ao "RNG seed=[0-9]*" "$SEED_LOG" | head -1 || true)
run_seed;           S2=$(grep -ao "RNG seed=[0-9]*" "$SEED_LOG" | head -1 || true)
[ -n "$S1" ] && [ "$S1" != "$S2" ] || { echo "FAIL: identical or empty RNG seeds ($S1 vs $S2)"; exit 1; }
run_seed env ZAPPY_SEED=42; D1=$(grep -ao "RNG seed=42 (ZAPPY_SEED)" "$SEED_LOG" | head -1 || true)
run_seed env ZAPPY_SEED=42; D2=$(grep -ao "RNG seed=42 (ZAPPY_SEED)" "$SEED_LOG" | head -1 || true)
[ -n "$D1" ] && [ "$D1" = "$D2" ] || { echo "FAIL: ZAPPY_SEED=42 not deterministic"; exit 1; }
echo "PASS ($S1 vs $S2; deterministic $D1)"

echo "=== 3. Observer regression (obs_test.py) ==="
start_server
ZAPPY_TEST_PORT="$PORT" python3 "$SCRIPT_DIR/obs_test.py"
assert_alive
stop_server
echo "PASS"

echo "=== 4. Expulse regression (expulse_test.py) ==="
start_server
ZAPPY_TEST_PORT="$PORT" python3 "$SCRIPT_DIR/expulse_test.py"
assert_alive
stop_server
echo "PASS"

echo "=== 5. Player ids end to end (ids_test.py) ==="
start_server
ZAPPY_TEST_PORT="$PORT" python3 "$SCRIPT_DIR/ids_test.py"
assert_alive
stop_server
echo "PASS"

echo "=== 6. Stalled handshakes must not freeze the server (stall_test.py) ==="
start_server
ZAPPY_TEST_PORT="$PORT" python3 "$SCRIPT_DIR/stall_test.py"
assert_alive
stop_server
echo "PASS"

echo "=== 7. Idle server: no active wait, no early commands (idle_test.py) ==="
start_server
ZAPPY_SERVER_PID="$SRV_PID" ZAPPY_TEST_PORT="$PORT" python3 "$SCRIPT_DIR/idle_test.py"
assert_alive
stop_server
echo "PASS"

echo "=== 8. Command burst chaining (burst_test.py) ==="
start_server
ZAPPY_TEST_PORT="$PORT" python3 "$SCRIPT_DIR/burst_test.py" 100 5
assert_alive
stop_server
echo "PASS"

echo "=== 9. S5b CLI > config & no stdout tile spam (s5b_test.py) ==="
ZAPPY_TEST_PORT="$PORT" python3 "$SCRIPT_DIR/s5b_test.py"
echo "PASS"

echo "=== 10. S5e Plain-text listener & BIENVENUE handshake (plain_handshake_test.py) ==="
start_server
ZAPPY_PLAIN_PORT="$PLAIN_PORT" python3 "$SCRIPT_DIR/plain_handshake_test.py"
assert_alive
stop_server
echo "PASS"

echo "=== 11. S5f Plain-text AI commands (plain_commands_test.py) ==="
start_server
ZAPPY_PLAIN_PORT="$PLAIN_PORT" python3 "$SCRIPT_DIR/plain_commands_test.py"
assert_alive
stop_server
echo "PASS"

echo "=== 12. S7a RFC 4242 GRAPHIC handshake, dump, queries & ppo (gfx_handshake_ppo_test.py) ==="
start_server
ZAPPY_TEST_PORT="$PORT" ZAPPY_PLAIN_PORT="$PLAIN_PORT" python3 "$SCRIPT_DIR/gfx_handshake_ppo_test.py"
assert_alive
stop_server
echo "PASS"

echo "=== 13. S7b RFC 4242 server-to-gfx lifecycle events (gfx_events_test.py) ==="
start_server
ZAPPY_PLAIN_PORT="$PLAIN_PORT" python3 "$SCRIPT_DIR/gfx_events_test.py"
assert_alive
stop_server
echo "PASS"

echo "=== 14. S9 Configurable WSS auth key (--server-key) (wss_auth_key_test.py) ==="
start_server --server-key S9_CUSTOM_KEY
ZAPPY_WSS_PORT="$PORT" ZAPPY_SERVER_KEY="S9_CUSTOM_KEY" python3 "$SCRIPT_DIR/wss_auth_key_test.py"
assert_alive
stop_server
echo "PASS"

echo "=== 15. Clean victory exit & dual-channel end notifications (win_exit_test.py) ==="
ZAPPY_EASY_ASCENSION=1 start_server
ZAPPY_SERVER_PID="$SRV_PID" ZAPPY_PLAIN_PORT="$PLAIN_PORT" ZAPPY_WSS_PORT="$PORT" python3 "$SCRIPT_DIR/win_exit_test.py"
wait "$SRV_PID" 2>/dev/null || true
SRV_PID=""
echo "PASS"

echo "=== ALL SERVER INTEGRATION TESTS PASSED ==="
