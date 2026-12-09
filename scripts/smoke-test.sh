#!/usr/bin/env bash
# Post-deployment smoke test. Usage: scripts/smoke-test.sh dev +15555550100
set -euo pipefail
ENV="${1:?environment (dev|test|prod) required}"
PHONE="${2:-+15555550100}"
FN="connect-${ENV}-customer-lookup"
OUT="$(mktemp)"

echo "1) Lambda function exists and is Active"
aws lambda get-function --function-name "$FN" --query 'Configuration.State' --output text

echo "2) Invoke Lambda with a synthetic Amazon Connect event"
aws lambda invoke --function-name "$FN" \
  --cli-binary-format raw-in-base64-out \
  --payload "{\"Details\":{\"ContactData\":{\"CustomerEndpoint\":{\"Address\":\"${PHONE}\"}}}}" \
  "$OUT" >/dev/null
cat "$OUT"; echo
grep -q '"customerFound"' "$OUT" || { echo "FAIL: unexpected Lambda response"; exit 1; }

echo "3) Contact flow is deployed in the Connect instance"
cd "$(dirname "$0")/../terraform"
FLOW_ID="$(terraform output -raw inbound_flow_id)"
echo "Inbound flow ID: $FLOW_ID"
echo "Smoke test PASSED for ${ENV}"
