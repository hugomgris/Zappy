#!/usr/bin/env bash

# Exit immediately if a command exits with a non-zero status
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

export ZAPPY_EASY_ASCENSION=1

# Cleanup function to kill the server when the script exits
cleanup() {
    echo "Cleaning up..."
    pkill -f "./zappy -p 8674" || true
}
trap cleanup EXIT

echo "=== Building Server ==="
make -C "$ROOT_DIR/server"

echo "=== Starting Server ==="
pkill -f zappy || true
sleep 1
# Run the server from its own directory so it finds its assets/certs
(cd "$ROOT_DIR/server" && ./zappy -p 8675 --wss-port 8674 -x 10 -y 10 -n team1 -c 10 > "$ROOT_DIR/logs/server_log_easy_probe_single_client.txt" 2>&1 &)
sleep 1 # Wait a moment for the server to fully start and bind the port

echo "=== Building Client ==="
make -C "$ROOT_DIR/client"

echo "=== Running Client ==="
"$ROOT_DIR/client/client" -h localhost -p 8674 -n team1 2> "$ROOT_DIR/logs/client_log_easy_probe_single_client.txt" &

echo "=== Clients launched ==="

echo "=== Running server/run.sh ==="
(cd "$ROOT_DIR/server" && ./run.sh)

wait