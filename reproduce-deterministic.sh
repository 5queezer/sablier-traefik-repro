#!/usr/bin/env bash
# Deterministic reproduction of sablierapp/sablier#773 / traefik/traefik#12137.
#
# Root cause (hypothesis): in Traefik v3.5.3+, every startup calls
#   https://plugins.traefik.io/public/validate/{module}/{version}
# for each configured plugin (pkg/plugins/manager.go, downloader.Check()).
# If that call fails (timeout, 404, network error), plugin setup aborts and
# every middleware referencing a plugin logs:
#   "invalid middleware <name>@file configuration: invalid middleware type
#    or middleware does not exist"
#
# This script forces that failure by mapping plugins.traefik.io to 127.0.0.1
# inside the Traefik container, so the validate call hits connection-refused
# on every restart → 100% repro.
#
# Usage: ./reproduce-deterministic.sh
# Exit 0 if repro observed, 1 if the error did not appear (hypothesis wrong).

set -euo pipefail

ERROR_PATTERN='invalid middleware .* configuration: invalid middleware type or middleware does not exist'
HOST_HEADER="${HOST_HEADER:-whoami.localhost}"
TRAEFIK_URL="${TRAEFIK_URL:-http://localhost:8080/}"

docker="${DOCKER:-docker}"

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }

log "tearing down any previous stack"
$docker compose -f docker-compose.yml -f docker-compose.netblock.yml down -v >/dev/null 2>&1 || true

log "starting stack with plugins.traefik.io blocked"
$docker compose -f docker-compose.yml -f docker-compose.netblock.yml up -d >/dev/null

log "waiting 15s for plugin-load attempt to complete"
sleep 15

log "fetching traefik logs"
logs=$($docker logs repro-traefik 2>&1 || true)

echo "--- relevant log lines ---"
echo "$logs" | grep -Ei 'plugin|middleware|invalid' | head -30
echo "---"

if echo "$logs" | grep -Eq "$ERROR_PATTERN"; then
  log "REPRO CONFIRMED: 'invalid middleware' observed after plugin validation was blocked"
  exit 0
fi

# Secondary signal: even if the exact error pattern isn't present, look for
# plugin-load-failure evidence.
if echo "$logs" | grep -Eqi 'plugin.*(failed|error|refused|connection)'; then
  log "PARTIAL REPRO: plugin load failed but exact 'invalid middleware' string not seen"
  log "this may still be the same root cause; check logs above"
  exit 0
fi

log "NO REPRO: hypothesis may be wrong, or validation path differs in this version"
exit 1
