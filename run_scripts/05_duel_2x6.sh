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

echo "=== Starting Server (16x16, 2x6, Head-to-Head Duel) ==="
pkill -f "./zappy -p" || true
sleep 1
(cd "$ROOT_DIR/server" && ./zappy -p 8674 -x 16 -y 16 -n team1 team2 -c 12 -t "${ZAPPY_TIME_UNIT:-100}" > "$ROOT_DIR/logs/[SERVER]---[05_duel_2x6].txt" 2>&1 &)
sleep 1

echo "=== Building Clients ==="
make -C "$ROOT_DIR/client"

echo "=== Running Clients (2 teams x 6) ==="
for team in team1 team2; do
    for i in $(seq 1 6); do
        "$ROOT_DIR/client/client" -h localhost -p 8674 -n "$team" 2> "$ROOT_DIR/logs/[CLIENT-${team}-${i}]---[05_duel_2x6].txt" &
        sleep 0.2
    done
done

echo "=== Clients launched ==="
wait
