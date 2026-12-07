#!/bin/sh
# Proposes one payment batch of approved invoices. The batch is a record that an admin
# approves in the platform approval queue; it holds no bank details and moves no money.
# Needs K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN (PROJECT_EDITOR or higher).
set -eu

BASE="$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/accounts-payable-processing-agent/api"

curl -sS -X POST "$BASE/payment-files/generate" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "format": "ach",
    "invoice_ids": ["inv-1001", "inv-1002"],
    "scheduled_date": "2026-06-01"
  }'
