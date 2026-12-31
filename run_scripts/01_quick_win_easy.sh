#!/usr/bin/env bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

export ZAPPY_EASY_ASCENSION=1
export ZAPPY_ROOT_DIR="$ROOT_DIR"

cleanup() {
    echo "Cleaning up..."
    pkill -f "./zappy -p 8674" || true
}
trap cleanup EXIT

echo "=== Building Server ==="
make -C "$ROOT_DIR/server"

echo "=== Starting Server (10x10, 1x1, Easy Ascension) ==="
pkill -f "./zappy -p" || true
sleep 1
(cd "$ROOT_DIR/server" && ./zappy -p 8674 -x 10 -y 10 -n team1 -c 1 -t "${ZAPPY_TIME_UNIT:-100}" > "$ROOT_DIR/logs/[SERVER]---[01_quick_win_easy].txt" 2>&1 &)
sleep 1

echo "=== Building Clients ==="
make -C "$ROOT_DIR/client"

echo "=== Running Clients (1 teams x 1) ==="
for team in team1; do
    for i in $(seq 1 1); do
        "$ROOT_DIR/client/client" -h localhost -p 8674 -n "$team" 2> "$ROOT_DIR/logs/[CLIENT-${team}-${i}]---[01_quick_win_easy].txt" &
        sleep 0.2
    done
done

echo "=== Clients launched ==="
wait
