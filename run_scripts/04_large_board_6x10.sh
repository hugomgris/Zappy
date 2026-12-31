#!/usr/bin/env bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

export ZAPPY_EASY_ASCENSION=0
export ZAPPY_ROOT_DIR="$ROOT_DIR"

cleanup() {
    echo "Cleaning up..."
    pkill -f "./zappy -p 8674" || true
}
trap cleanup EXIT

echo "=== Building Server ==="
make -C "$ROOT_DIR/server"

echo "=== Starting Server (30x30, 6x10, Large Board) ==="
pkill -f "./zappy -p" || true
sleep 1
(cd "$ROOT_DIR/server" && ./zappy -p 8674 -x 30 -y 30 -n team1 team2 team3 team4 team5 team6 -c 120 -t "${ZAPPY_TIME_UNIT:-100}" > "$ROOT_DIR/logs/[SERVER]---[04_large_board_6x10].txt" 2>&1 &)
sleep 1

echo "=== Building Clients ==="
make -C "$ROOT_DIR/client"

echo "=== Running Clients (6 teams x 10) ==="
for team in team1 team2 team3 team4 team5 team6; do
    for i in $(seq 1 10); do
        "$ROOT_DIR/client/client" -h localhost -p 8674 -n "$team" 2> "$ROOT_DIR/logs/[CLIENT-${team}-${i}]---[04_large_board_6x10].txt" &
        sleep 0.1
    done
done

echo "=== Clients launched ==="
wait
