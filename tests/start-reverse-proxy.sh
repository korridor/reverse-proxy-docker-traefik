#!/usr/bin/env bash
# Starts the reverse proxy and waits until it is healthy.
# On CI runners port 80 or 443 is occasionally still in use for a moment. Only that error is retried,
# every other error fails immediately.
#
# Usage: tests/start-reverse-proxy.sh <compose file>
set -euo pipefail

compose_file="$1"
max_attempts=5
log_file=$(mktemp)
trap 'rm -f "${log_file}"' EXIT

for attempt in $(seq 1 "${max_attempts}"); do
  if docker compose -f "${compose_file}" up -d --wait 2>&1 | tee "${log_file}"; then
    exit 0
  fi
  if ! grep -q "address already in use" "${log_file}"; then
    echo "Reverse proxy did not start"
    exit 1
  fi
  echo "Port conflict on attempt ${attempt} of ${max_attempts}, sockets using port 80 or 443:"
  sudo ss -tanp '( sport = :80 or sport = :443 )' || true
  docker compose -f "${compose_file}" down
  sleep 3
done

echo "Port 80 or 443 is still in use after ${max_attempts} attempts"
exit 1
