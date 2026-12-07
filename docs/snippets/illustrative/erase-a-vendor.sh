#!/bin/sh
# Deletes every approved invoice decision of one vendor.
# Needs K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN (PROJECT_ADMIN role).
# Pass the vendor id as the first argument.
set -eu

BASE="$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/accounts-payable-processing-agent/api"
VENDOR_ID="${1:-vendor-acme}"

curl -sS -X DELETE "$BASE/vendors/$VENDOR_ID/invoices" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
