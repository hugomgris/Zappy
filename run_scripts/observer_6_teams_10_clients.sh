#!/usr/bin/env bash

# Exit immediately if a command exits with a non-zero status
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

export ZAPPY_EASY_ASCENSION=0
export ZAPPY_ROOT_DIR="$ROOT_DIR"

# Cleanup function to kill the server when the script exits
cleanup() {
    echo "Cleaning up..."
    pkill -f "./zappy -p 8674" || true
}
trap cleanup EXIT

echo "=== Building Server ==="
make -C "$ROOT_DIR/server"

echo "=== Starting Server ==="
pkill -f "./zappy -p" || true
sleep 1
# Run the server from its own directory so it finds its assets/certs; starts paused at -t 1 for GUI attach
(cd "$ROOT_DIR/server" && ./zappy -p 8674 -x 30 -y 30 -n team1 team2 team3 team4 team5 team6 -c 120 -t "${ZAPPY_TIME_UNIT:-100}" > "$ROOT_DIR/logs/[SERVER]---[teams=6][clients=10][fork=YES].txt" 2>&1 &)
sleep 1 # Wait a moment for the server to fully start and bind the port

echo "=== Building Clients ==="
make -C "$ROOT_DIR/client"

echo "=== Running Clients ==="
for team in team1 team2 team3 team4 team5 team6; do
    for i in {1..10}; do
        "$ROOT_DIR/client/client" -h localhost -p 8674 -n "$team" 2> "$ROOT_DIR/logs/[CLIENT-${team}-${i}]---[teams=6][clients=10][fork=YES].txt" &
        sleep 0.5
    done
done

echo "=== Clients launched ==="

wait
