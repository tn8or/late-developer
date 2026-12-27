#!/usr/bin/env bash
# Runs the Worker on this machine with an empty database, sends to it and checks what is stored. Needs wrangler and node on PATH.
set -euo pipefail
cd "$(dirname "$0")"
state=$(mktemp -d) log=$(mktemp)
port=${PORT:-8797}
pids=()
set -m   # each server gets a group of its own, so all of it can be stopped
trap 'status=$?; for pid in "${pids[@]}"; do kill -- "-$pid" 2>/dev/null || true; done; [ $status = 0 ] || cat "$log"' EXIT

wrangler d1 execute SHAPES --local --persist-to "$state" --file schema.sql >"$log" 2>&1
# The second one is after closing time, on the same database.
start() { wrangler dev --persist-to "$state" --ip 127.0.0.1 --port "$1" --inspector-port "$(($1 + 100))" --show-interactive-dev-session=false --test-scheduled "${@:2}" >>"$log" 2>&1 & pids+=($!); }
wait_for() {
  for _ in $(seq 1 60); do curl -s -o /dev/null "http://127.0.0.1:$1/" && return; sleep 0.5; done
  echo "wrangler dev did not answer on port $1"; exit 1
}
start "$port"
wait_for "$port"
start $((port + 1)) --var CLOSES:2020-01-01T00:00:00Z
wait_for $((port + 1))
node test.mjs "http://127.0.0.1:$port" "http://127.0.0.1:$((port + 1))" "$state"
