#!/bin/sh
# Sends one invoice to the agent and prints the proposed decision.
# Needs: K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN in the environment
# (an operator token with the PROJECT_EDITOR role or higher).
set -eu

BASE="$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/accounts-payable-processing-agent/api"

curl -sS -X POST "$BASE/invoices/ingest" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "invoice_id": "inv-1001",
    "source": "invoice-inbox",
    "vendor_id": "vendor-acme",
    "vendor_name": "Acme Office Supply",
    "is_known_vendor": false,
    "purchase_order": null,
    "total_amount_major_units": 150,
    "currency": "USD",
    "line_items": [
      { "description": "Paper", "amount": 100 },
      { "description": "Toner", "amount": 50 }
    ],
    "invoice_date": "2026-05-15",
    "manager_review_threshold_major_units": 1000
  }'
