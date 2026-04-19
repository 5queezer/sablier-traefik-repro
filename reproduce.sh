#!/usr/bin/env bash
# Attempts to trigger sablierapp/sablier#773 — "invalid middleware" after Traefik restart.
#
# Strategy: restart the Traefik container N times in a loop, after each restart
# hit the Sablier-gated endpoint, and scan Traefik logs for the error signature.
#
# Exit 0 if repro found, 1 if bug did not manifest in N iterations.

set -euo pipefail

ITERATIONS="${ITERATIONS:-50}"
HOST_HEADER="${HOST_HEADER:-whoami.localhost}"
TRAEFIK_URL="${TRAEFIK_URL:-http://localhost:8080/}"
ERROR_PATTERN='invalid middleware .* configuration: invalid middleware type or middleware does not exist'

docker="${DOCKER:-docker}"

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }

require_stack() {
  if ! $docker ps --filter name=repro-traefik --format '{{.Names}}' | grep -q repro-traefik; then
    log "stack not running; bringing it up"
    $docker compose up -d
    sleep 8
  fi
}

wait_traefik_ready() {
  local tries=30
  while (( tries-- > 0 )); do
    if curl -sf -o /dev/null -H "Host: $HOST_HEADER" "$TRAEFIK_URL" \
       || curl -sf -o /dev/null "http://localhost:8090/api/rawdata"; then
      return 0
    fi
    sleep 0.5
  done
  return 1
}

require_stack

for i in $(seq 1 "$ITERATIONS"); do
  log "iter $i/$ITERATIONS: restarting traefik"
  $docker restart repro-traefik >/dev/null

  if ! wait_traefik_ready; then
    log "traefik did not come back in time"
  fi

  # Hit the endpoint through Sablier middleware
  curl -s -o /dev/null -H "Host: $HOST_HEADER" "$TRAEFIK_URL" || true

  # Scan logs since restart
  if $docker logs --since 30s repro-traefik 2>&1 | grep -Eq "$ERROR_PATTERN"; then
    log "REPRO: 'invalid middleware' observed after $i restart(s)"
    $docker logs --since 30s repro-traefik 2>&1 | grep -E "$ERROR_PATTERN" | head -5
    exit 0
  fi
done

log "no repro after $ITERATIONS restarts"
exit 1
