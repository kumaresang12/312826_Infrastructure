#!/usr/bin/env bash
# =============================================================================
# Dynatrace - Switch All Hosts Monitoring Mode
# Uses Entities API v2 to list hosts and Settings API v2 to change mode
# Required token scopes: entities.read, settings.write
# =============================================================================
set -euo pipefail

API_URL="${1:-${DYNATRACE_API_URL:-}}"
API_TOKEN="${2:-${DYNATRACE_API_TOKEN:-}}"
MODE="${3:-INFRA_ONLY}"

if [[ -z "$API_URL" || -z "$API_TOKEN" ]]; then
  echo "ERROR: Dynatrace API URL and Token are required."
  echo "Usage: $0 <api_url> <api_token> [FULL_STACK|INFRA_ONLY|DISCOVERY]"
  echo "   or set DYNATRACE_API_URL and DYNATRACE_API_TOKEN env vars."
  exit 1
fi

if [[ ! "$MODE" =~ ^(FULL_STACK|INFRA_ONLY|DISCOVERY)$ ]]; then
  echo "ERROR: Invalid mode '$MODE'. Must be FULL_STACK, INFRA_ONLY, or DISCOVERY."
  exit 1
fi

API_URL="${API_URL%/}"
AUTH_HEADER="Api-Token $API_TOKEN"

# Create temp file with restrictive permissions and ensure cleanup
TMPFILE=$(mktemp)
chmod 600 "$TMPFILE"
trap 'rm -f "$TMPFILE"' EXIT

echo "Target: $API_URL | Mode: $MODE"

# Step 1: Fetch all hosts with pagination
echo "Fetching hosts..."
HOSTS=""
NEXT_PAGE=""
SELECTOR='type("HOST")'
ENCODED_SELECTOR=$(printf '%s' "$SELECTOR" | jq -sRr @uri)

while true; do
  if [[ -n "$NEXT_PAGE" ]]; then
    URL="$API_URL/v2/entities?nextPageKey=$NEXT_PAGE"
  else
    URL="$API_URL/v2/entities?entitySelector=$ENCODED_SELECTOR&pageSize=500"
  fi

  RESPONSE=$(curl -s -H "Authorization: $AUTH_HEADER" "$URL")
  PAGE_HOSTS=$(echo "$RESPONSE" | jq -r '.entities[] | "\(.entityId)|\(.displayName)"')
  HOSTS="${HOSTS}${HOSTS:+$'\n'}${PAGE_HOSTS}"
  NEXT_PAGE=$(echo "$RESPONSE" | jq -r '.nextPageKey // empty')
  [[ -z "$NEXT_PAGE" ]] && break
done

HOST_COUNT=$(echo "$HOSTS" | grep -c '.' || true)
echo "Found $HOST_COUNT hosts"

[[ "$HOST_COUNT" -eq 0 ]] && exit 0

# Step 2: Switch each host to target monitoring mode
SUCCESS=0
FAILED=0

while IFS='|' read -r ENTITY_ID DISPLAY_NAME; do
  PAYLOAD=$(jq -n --arg scope "$ENTITY_ID" --arg mode "$MODE" \
    '[{schemaId: "builtin:host.monitoring.mode", scope: $scope, value: {monitoringMode: $mode}}]')

  HTTP_CODE=$(curl -s -o "$TMPFILE" -w "%{http_code}" \
    -X POST "$API_URL/v2/settings/objects" \
    -H "Authorization: $AUTH_HEADER" \
    -H "Content-Type: application/json" \
    -d "$PAYLOAD")

  if [[ "$HTTP_CODE" =~ ^2 ]]; then
    SUCCESS=$((SUCCESS + 1))
    echo "  [OK] $DISPLAY_NAME ($ENTITY_ID)"
  else
    FAILED=$((FAILED + 1))
    DETAIL=$(cat "$TMPFILE")
    echo "  [FAIL] $DISPLAY_NAME ($ENTITY_ID): $DETAIL"
  fi
done <<< "$HOSTS"

# Step 3: Summary
echo ""
echo "=== SUMMARY ==="
echo "Total: $HOST_COUNT | Success: $SUCCESS | Failed: $FAILED"

[[ "$FAILED" -gt 0 ]] && exit 1
exit 0
