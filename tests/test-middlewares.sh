#!/usr/bin/env bash
# Tests the global middlewares against the routers in tests/docker-compose.middlewares.yml.
#
# Usage: tests/test-middlewares.sh
# Environment:
#   TARGET_IP   IP address Traefik listens on (default: 127.0.0.1)
#   HTTP_PORT   port to connect to for http:// URLs (default: 80)
#   HTTPS_PORT  port to connect to for https:// URLs (default: 443)
set -euo pipefail

target="${TARGET_IP:-127.0.0.1}"
failed=0

# request <url>: prints "<status> <location> <strict-transport-security>"
request() {
  local url="$1" host port connect_port headers
  host=$(echo "${url}" | sed -E 's#^https?://([^/]+).*#\1#')
  case "${url}" in
    https://*) port=443; connect_port="${HTTPS_PORT:-443}" ;;
    *) port=80; connect_port="${HTTP_PORT:-80}" ;;
  esac
  # Traefik serves a self-signed default certificate in CI (--insecure)
  headers=$(curl --silent --show-error --insecure --output /dev/null --dump-header - \
    --connect-to "${host}:${port}:${target}:${connect_port}" "${url}")
  local status location hsts
  status=$(echo "${headers}" | awk 'NR==1 {print $2}')
  location=$(echo "${headers}" | tr -d '\r' | awk 'tolower($1)=="location:" {print $2}')
  hsts=$(echo "${headers}" | tr -d '\r' | awk 'tolower($1)=="strict-transport-security:" {$1=""; sub(/^ /, ""); print}')
  echo "${status}|${location}|${hsts}"
}

expect() {
  local name="$1" url="$2" want="$3" got
  got=$(request "${url}")
  if [ "${got}" = "${want}" ]; then
    echo "ok   ${name}"
  else
    echo "FAIL ${name}: ${url}"
    echo "     expected: ${want}"
    echo "     got:      ${got}"
    failed=1
  fi
}

# Traefik needs a moment to pick up new containers, wait until the test routers exist
for _ in $(seq 1 15); do
  case "$(request http://redirect-https.test/)" in 301\|*) break ;; esac
  sleep 1
done

# Format: <status>|<location>|<strict-transport-security>
expect "redirect-to-https" http://redirect-https.test/ "301|https://redirect-https.test/|"

expect "hsts-minimal"  https://hsts-minimal.test/  "200||max-age=31536000"
expect "hsts-standard" https://hsts-standard.test/ "200||max-age=31536000; includeSubDomains"
expect "hsts-full"     https://hsts-full.test/     "200||max-age=31536000; includeSubDomains; preload"

expect "non-www-to-www (http, non-www)" http://to-www.test/path      "301|https://www.to-www.test/path|"
expect "non-www-to-www (http, www)"     http://www.to-www.test/path  "301|https://www.to-www.test/path|"
expect "non-www-to-www (https, non-www)" https://to-www.test/path    "301|https://www.to-www.test/path|"
expect "non-www-to-www (https, www)"    https://www.to-www.test/path "200||"

expect "www-to-non-www (http, www)"     http://www.to-non-www.test/path  "301|https://to-non-www.test/path|"
expect "www-to-non-www (https, www)"    https://www.to-non-www.test/path "301|https://to-non-www.test/path|"
expect "www-to-non-www (https, non-www)" https://to-non-www.test/path    "200||"
expect "www-to-non-www (http, non-www)" http://to-non-www.test/path      "200||"

exit "${failed}"
