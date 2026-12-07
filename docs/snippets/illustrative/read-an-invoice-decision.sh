#!/bin/sh
# Reads one approved decision. Needs K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN
# (PROJECT_VIEWER or higher). Pass the invoice id as the first argument.
set -eu

BASE="$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/accounts-payable-processing-agent/api"
INVOICE_ID="${1:-inv-1001}"

curl -sS "$BASE/invoices/$INVOICE_ID/state" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
