# Accounts Payable Processing Agent

Accounts Payable Processing Agent takes one invoice per request, asks a language model for a duplicate check, a general-ledger (GL) code, an approval route and anomaly flags, and queues that decision as a proposal that an admin approves in the platform approval queue before it exists as a record. It runs inside your project and calls no external system: invoices arrive in the request body, and the model call goes through the gateway's `k9o.ai.generate`.

For evaluators and integrators. Operators read the [API reference](api-reference.md).

## Contents

1. [Quick start](#1-quick-start)
2. [What it does and does not do](#2-what-it-does-and-does-not-do)
3. [Requirements](#3-requirements)
4. [Install and configure](#4-install-and-configure)
5. [Troubleshooting](#5-troubleshooting)
6. [What it stores and where it sends data](#6-what-it-stores-and-where-it-sends-data)
7. [Limits](#7-limits)
8. [Placeholders](#8-placeholders)
9. [Where to go next](#9-where-to-go-next)

## 1. Quick start

You need five things in place before you call a route.

- **The extension is installed and enabled in the project**, with the permissions in [section 3](#3-requirements), and `phi-3-mini` is available to the project.
- **An operator token** with the role the route needs: `PROJECT_EDITOR` for `POST /invoices/ingest` and `POST /payment-files/generate`; `PROJECT_VIEWER` for the reads; `PROJECT_ADMIN` for the erase.
- **An admin to approve each proposal** in the platform approval queue. Until an admin approves, the read routes do not return the decision.
- **The two collections exist.** `ap_invoices` and `ap_payment_files` exist in the project; the extension does not create them. An operator creates them in the Console (Data > Collections). The agent proposes into them and writes nothing to them directly.
- **The environment variables set:** `K9O_GATEWAY_URL`, `K9O_PROJECT_SLUG` and `K9O_OPERATOR_TOKEN` ([section 8](#8-placeholders)).

The first route to call is [`POST /invoices/ingest`](api-reference.md#post-invoicesingest). It requires `invoice_id`, `source`, `vendor_id`, `vendor_name`, `is_known_vendor`, `purchase_order` (a string, or `null`), `total_amount_major_units`, `currency`, `line_items`, `invoice_date` and `manager_review_threshold_major_units`. The call answers `queued` with a `pending_change_id`; an admin approves that change in the approval queue, and then [`GET /invoices/:invoice_id/state`](api-reference.md#get-invoicesinvoice_idstate) returns the decision.

Make the first call:

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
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
```

The [usage guide](usage-guide.md) walks through each task, and [snippets/illustrative/ingest-an-invoice.sh](snippets/illustrative/ingest-an-invoice.sh) is the complete script for this call.

## 2. What it does and does not do

**Does**

- Accepts one invoice per call (`POST /invoices/ingest`) and returns the model's proposed decision: `duplicate_check` (`unique`, `likely_duplicate` or `exact_duplicate`), `duplicate_of`, a GL code, an `approval_route` (`auto_approve`, `manager_review`, `controller_review` or `reject`), a `confidence` from 0 to 1 and `anomaly_flags` (`missing_po`, `amount_exceeds_threshold`, `new_vendor`, `off_cycle_date`, `math_mismatch`).
- Shows the model up to 20 of the vendor's most recent approved invoices dated within the install's duplicate-check window from the `ap_invoices` collection, so it can judge duplicates.
- Queues every decision as a proposal. The call answers `queued`. Nothing is written to `ap_invoices` until an admin approves the proposal in the platform approval queue.
- Reads approved decisions back (`GET /invoices/:invoice_id/state`, `GET /invoices`).
- Proposes one payment batch of approved invoices (`POST /payment-files/generate`) as a record of format, invoice ids, total and scheduled date, also approved in the platform approval queue.
- Deletes every approved decision of one vendor (`DELETE /vendors/:vendor_id/invoices`, PROJECT_ADMIN).
- Answers the platform when a subject is erased (`POST /erasure`, called by the platform, no operator role). `ap_invoices` is keyed by your `vendor_id`, which is neither an email address nor a platform user id, so the agent matches nothing to the subject, deletes nothing, and reports that it could not match the collection. The vendor's records are erased with the DELETE route above.
- Uses the model the install setting names (`phi-3-mini` unless it is set to `mistral-7b`). The request body cannot change the model.

**Does not**

- Pay anything. A payment file holds no payee, no bank details and no file bytes; no ACH, wire or check file is produced.
- Approve anything on its own. `auto_approve` is a label the model chooses. Every decision, including `auto_approve`, waits for an admin to approve it in the platform approval queue. "Approved" means an admin approved the proposal; it does not name a compliance role.
- Pull invoices from QuickBooks, Xero, NetSuite or Bill.com. It takes the invoice in the request body and does not receive webhooks from those systems.
- Read invoice documents. It does not extract fields from email, PDF, EDI or portal files; you send the fields.
- Match against purchase orders, goods receipts or a vendor master. `purchase_order` is passed to the model as text; no PO or receipt record is read.
- Check a GL code against a chart of accounts. The model names a code; the agent stores it as given.
- Apply your threshold itself. `manager_review_threshold_major_units` goes into the prompt; the model picks the route, and the agent does not recompute the route. The agent sets `math_mismatch` itself when the total and the line-item sum differ by more than the install's invoice total check allows; it sets no other flag.
- Emit audit events of its own, run on a schedule, or add a Console page. Maker-Checker proposals appear in the project's Approvals queue.
- Erase a vendor's pending proposals. Reject them in the Approvals queue.

## 3. Requirements

| Need | Detail |
|---|---|
| Extension version | `1.4.4` |
| Permissions it asks for | `documents` `propose` on `ap_invoices` and `ap_payment_files`; `documents` `read` on `ap_invoices`; `documents` `delete` on `ap_invoices`; `ai` `generate` (the platform allows only the two models the extension declares, `phi-3-mini` and `mistral-7b`) |
| Model | The model the install setting names (`phi-3-mini` by default) must be available to the project. The agent requests only that model. |
| Roles | An operator token. `PROJECT_EDITOR` to process invoices and propose payment files, `PROJECT_VIEWER` to read, `PROJECT_ADMIN` to erase. |
| Approval | Each proposal waits for an admin to approve it in the platform approval queue. Under the project's governance mode, one admin may approve alone. |
| Vault secrets | None. |
| To run the snippets | `curl`. |

## 4. Install and configure

Install the extension from the catalogue into the project and accept the permissions in [section 3](#3-requirements). It runs with the defaults below; a project admin changes a setting in the extension's settings in the Console, and a change needs a fresh step-up. The agent reads the settings again on every request and never from a request body. If they cannot be read, invoice processing and payment-file proposals answer 503 and do nothing.

| Setting | Values | Default | Effect |
|---|---|---|---|
| Payment file types allowed | any of `ach` (ACH bank transfer), `wire` (Wire transfer), `check` (Paper check) | `ach` | A payment-file request for a format that is not ticked answers 409. |
| How invoice totals are checked | `strict` (Exact match) or `percentage` (Small difference allowed) | `percentage` | `strict`: any difference between the total and the sum of the lines sets the `math_mismatch` flag. `percentage`: a difference within the percentage below is allowed. |
| Allowed difference (percent) | whole number 0 to 10 | 2 | The share of the invoice total that the check above allows. |
| Days either side checked for duplicates | whole number 1 to 365 | 30 | Only approved invoices of the vendor dated within this many days of the invoice are shown to the model. |
| Model that reads invoices | `phi-3-mini` (Phi-3 mini) or `mistral-7b` (Mistral 7B) | `phi-3-mini` | The model that reads each invoice. |
| Which ledger codes are marked for review | `borderline` (Only uncertain decisions) or `all` (Every decision) | `borderline` | Every decision is a proposal either way. `borderline` marks a decision whose model confidence is below 0.8; `all` marks every decision. The mark is the `gl_review_required` field. |
| Record each model call in the audit log | on or off | off | When on, each model call tries to emit one audit event with the outcome and the model name. An event is written only when the platform accepts it. |

Your approval threshold is not a setting. Send it with each invoice as `manager_review_threshold_major_units`.

## 5. Troubleshooting

| You see | Cause | Fix |
|---|---|---|
| 400 `K9O_VALIDATION_ERROR` | A field is missing or out of range. The message names the field, never the value. | Fix that field. `currency` is three uppercase letters; `invoice_date` is `YYYY-MM-DD`. |
| 422 `..._MODEL_OUTPUT_INVALID` | The model's answer was not valid JSON or broke a rule (an unknown value, `exact_duplicate` without `duplicate_of`, or `reject` with no flag and `unique`). | Send the invoice again. |
| 502 `..._INFERENCE_FAILED` | The model call failed. | Check that `phi-3-mini` is available to the project, then retry. |
| 502 `..._WRITE_FAILED` | The proposal was not accepted as pending. | Retry. |
| 502 `..._HISTORY_FAILED` or `..._READ_FAILED` | The `ap_invoices` read failed. | Retry; check the `documents` `read` permission. |
| 404 `..._INVOICE_NOT_FOUND` on a processed invoice | No admin has approved it yet, or it was erased. | Approve it in the Approvals queue. |
| 503 `..._SETTINGS_UNAVAILABLE` | The install's settings could not be read, so nothing was done. | Retry. If it persists, check the extension's settings in the Console. |
| 409 `..._PAYMENT_FORMAT_NOT_ENABLED` | The payment format is not ticked in the extension's settings. | Tick it, or use an enabled format. |
| 422 `..._PAYMENT_FILE_REJECTED` | An invoice has no approved decision, is `reject` or `exact_duplicate`, or the currencies differ. | Read `rejections[]` and remove those invoices. |
| 409 `..._ERASE_QUEUED` | A project approval policy queued the delete. Nothing more was deleted. | Approve the queued deletion or lift the policy, then call again. |

Every code is in the [API reference](api-reference.md#5-errors).

## 6. What it stores and where it sends data

**Collections** (names from the manifest permissions; the agent writes only by proposal)

| Collection | Document id | Fields |
|---|---|---|
| `ap_invoices` | the `invoice_id` | `invoice_id`, `vendor_id`, `invoice_date`, `invoice_total_minor` (integer minor units), `invoice_currency`, `duplicate_check`, `duplicate_of`, `gl_code`, `gl_review_required`, `approval_route`, `ap_confidence`, `ap_flags`, `ap_model`, `ap_at` |
| `ap_payment_files` | `payment_file_id` | `payment_file_id`, `format`, `invoice_ids`, `total_minor`, `currency`, `scheduled_date`, `requested_at` |

The agent does not store the vendor name, the source, the purchase order, the line items or the invoice total in major units. Those fields reach the model and are not written.

**Subject erasure.** The platform's erasure of a subject does not reach `ap_invoices`, because the collection holds your vendor id and no email address or platform user id. The agent's answer to the platform's erasure call says so (`deleted: 0`, `not_found: 1`); the receipt shows it. Erase the vendor with `DELETE /vendors/:vendor_id/invoices`.

**Retention.** The agent sets none. A record stays until you erase the vendor (`DELETE /vendors/:vendor_id/invoices`) or delete it in the project.

**What goes to the model.** Per invoice, one `k9o.ai.generate` call to the install's model through the gateway carries: invoice id, source, vendor name and id, whether the vendor is known, total, line-item count and sum, purchase order, invoice date, your threshold, the allowed difference between total and line items, and for up to 20 prior approved invoices of the vendor their id, total, currency, date and `duplicate_check`. Temperature is 0.1 and the answer is capped at 384 tokens.

**Hosts.** The agent opens no connection to any other host. There is nothing to allow-list.

## 7. Limits

| Limit | Value |
|---|---|
| `invoice_id`, `vendor_id`, `purchase_order` | 1 to 128 characters |
| `source` | 1 to 64 characters |
| `vendor_name` | 1 to 200 characters |
| Line items per invoice | 1 to 1000; `description` up to 500 characters |
| Invoices per payment file | 1 to 100, no repeats; one currency; `ach`, `wire` or `check`, limited to the formats the install enables |
| `GET /invoices` `limit` | 1 to 500, default 50; no cursor |
| Prior invoices shown to the model | up to 20 (from up to 50 read), dated within the install's duplicate-check window |
| Erase | up to 5000 records per call (pages of 100, 50 rounds); call again to continue |
| Rate limit, body cap, timeout | The agent sets none. |

## 8. Placeholders

| Placeholder | Meaning |
|---|---|
| `<gateway-url>` | The base address of your project's gateway. |
| `<project-slug>` | Your project's slug. |
| `<operator-token>` | An operator access token for the role in [Requirements](#3-requirements). Read it from the environment, never write it into a file. It is the access token from a Console sign-in or from CLI device login. A personal access token is refused. |

The snippets read these environment variables:

| Variable | Value |
|---|---|
| `K9O_GATEWAY_URL` | `<gateway-url>` |
| `K9O_PROJECT_SLUG` | `<project-slug>` |
| `K9O_OPERATOR_TOKEN` | The operator token. |

## 9. Where to go next

- [Usage guide](usage-guide.md): first record, approval, reading results, payment files, erasure.
- [API reference](api-reference.md): every route, collection, setting and error.
