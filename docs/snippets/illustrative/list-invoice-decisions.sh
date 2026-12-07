#!/bin/sh
# Lists approved decisions for one vendor, filtered by approval route.
# Needs K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN (PROJECT_VIEWER or higher).
set -eu

BASE="$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/accounts-payable-processing-agent/api"

curl -sS "$BASE/invoices?vendor_id=vendor-acme&approval_route=auto_approve&limit=10" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
