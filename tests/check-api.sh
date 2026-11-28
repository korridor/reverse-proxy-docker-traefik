#!/usr/bin/env bash
# Fails if the Traefik API reports configuration errors or warnings,
# or if one of the expected HTTP routers is missing or not enabled.
#
# Usage: tests/check-api.sh <dashboard-url> [extra curl arguments...]
# Environment:
#   EXPECTED_ROUTERS  space-separated router names, e.g. "traefik@file test@docker"
set -euo pipefail

url="$1"
shift

api() {
  curl --fail --silent --show-error "$@" "${url}${path}"
}

path=/api/overview
overview=$(api "$@")
echo "Overview:"
echo "${overview}" | jq '{http, tcp, udp}'

problems=$(echo "${overview}" | jq '[.http, .tcp, .udp | objects | .[] | objects | (.errors // 0) + (.warnings // 0)] | add // 0')

path=/api/http/routers
routers=$(api "$@")
echo "HTTP routers:"
echo "${routers}" | jq -r '.[] | "  \(.status)\t\(.name)\t\(.rule)"'

failed=0
if [ "${problems}" != "0" ]; then
  echo "Traefik reports ${problems} configuration error(s) or warning(s):"
  for kind in routers services middlewares; do
    path="/api/http/${kind}"
    api "$@" | jq -r '.[] | select(.status != "enabled" or (.error // [] | length) > 0) | "  \(.name): \(.error // [] | join("; "))"'
  done
  failed=1
fi

for router in ${EXPECTED_ROUTERS:-}; do
  status=$(echo "${routers}" | jq -r --arg name "${router}" '.[] | select(.name == $name) | .status')
  if [ "${status}" != "enabled" ]; then
    echo "Expected router ${router} to be enabled, got: ${status:-missing}"
    failed=1
  fi
done

exit "${failed}"
