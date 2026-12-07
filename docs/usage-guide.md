# Accounts Payable Processing Agent: usage guide

For integrators and operators. Each task starts from a project with the extension installed and ends in a result you can check. Placeholders: `<gateway-url>`, `<project-slug>` and `<operator-token>` (see the [README](README.md#8-placeholders)). The snippets read them from `K9O_GATEWAY_URL`, `K9O_PROJECT_SLUG` and `K9O_OPERATOR_TOKEN`.

Operators reach this extension only through the extension forwarder, signed in with a Console or CLI session. A personal access token is refused.

## Contents

1. [Concept: a decision is a proposal](#1-concept-a-decision-is-a-proposal)
   Create the collections first: [Create the collections](#create-the-collections)
2. [Send the first invoice and read the proposal](#2-send-the-first-invoice-and-read-the-proposal)
3. [Approve the proposal](#3-approve-the-proposal)
4. [Read decisions back](#4-read-decisions-back)
5. [Propose a payment file](#5-propose-a-payment-file)
6. [Erase a vendor's records](#6-erase-a-vendors-records)
7. [Change what the agent is told](#7-change-what-the-agent-is-told)

## Create the collections

**Goal.** Make every route usable on first call.

**Before you start.** You hold an operator session in the Console. The extension does not create collections; an operator creates them.

**Steps.**
1. In the Console, open Data > Collections and create `ap_invoices`. The routes read it, and every ingest proposes a decision into it.
2. Create `ap_payment_files`. [`POST /payment-files/generate`](api-reference.md#post-payment-filesgenerate) proposes its batches into it.

**Check.** Call [`GET /invoices`](api-reference.md#get-invoices). It answers 200 with an `items` list. A route whose collection is missing answers 409 `COLLECTION_MISSING` and names the collection to create.

## 1. Concept: a decision is a proposal

Every call that decides something (`POST /invoices/ingest`, `POST /payment-files/generate`) queues a proposal and answers at once. An admin approves or rejects it in the platform approval queue. Until then the read routes do not return it: they return approved records only. The call that queued the proposal is the maker; the person who approves is the checker. See [`ap_invoices`](api-reference.md#ap_invoices) for the stored fields.

## 2. Send the first invoice and read the proposal

**Goal.** Send one invoice and read the decision the model proposes.

**Before you start.**
- The extension is installed and the model its settings name (`phi-3-mini` by default) is available to the project.
- You hold a `PROJECT_EDITOR` operator token.
- You know the invoice's vendor id, total, currency, date and line items, and your manager-review threshold in major units (for example dollars).

**Steps.**
1. Call [`POST /invoices/ingest`](api-reference.md#post-invoicesingest) with the invoice in the body. All eleven fields are required: `invoice_id`, `source`, `vendor_id`, `vendor_name`, `is_known_vendor`, `purchase_order` (a string, or `null`), `total_amount_major_units`, `currency`, `line_items` (each with `description` and `amount`), `invoice_date` (`YYYY-MM-DD`) and `manager_review_threshold_major_units`.
2. Read the answer: `status`, `pending_change_id`, `duplicate_check`, `duplicate_of`, `proposed_gl_code`, `approval_route`, `confidence` and `anomaly_flags`. The values come from the model and differ between runs; the keys and types do not.

**Check.** `status` is `queued` and `pending_change_id` is an id. A request for that invoice's state still answers 404 `ACCOUNTS_PAYABLE_PROCESSING_AGENT_INVOICE_NOT_FOUND`, because nobody has approved it.

**When it goes wrong.**
- 400 `K9O_VALIDATION_ERROR`: the `error` text names the field, for example `currency must be a three-letter uppercase ISO 4217 code`. Fix that field and send again.
- 422 `ACCOUNTS_PAYABLE_PROCESSING_AGENT_MODEL_OUTPUT_INVALID`: the model's answer failed validation. Send the invoice again.
- 502 `ACCOUNTS_PAYABLE_PROCESSING_AGENT_INFERENCE_FAILED`, `..._HISTORY_FAILED` or `..._WRITE_FAILED`: the model call, the read of prior invoices or the proposal failed. Send it again.

**Next.** [Approve the proposal](#3-approve-the-proposal).

## 3. Approve the proposal

**Goal.** Make the decision a record that the read routes return.

**Before you start.** Task 2 is done. An admin does this task in the platform approval queue.

**Steps.**
1. Open the project's Approvals queue in the Console.
2. Find the pending change whose id matches `pending_change_id`. It targets the `ap_invoices` collection.
3. Read the proposed document: `duplicate_check`, `gl_code`, `approval_route`, `ap_flags`.
4. Approve it, or reject it with a reason.

**Check.** `GET /invoices/:invoice_id/state` answers 200 for the invoice (task 4).

**When it goes wrong.**
- The change is not in the queue: the call that queued it did not answer `queued`; read its error code in the [reference](api-reference.md#5-errors).
- The change is held until an admin acts on it in the queue; the project's governance mode decides who may approve.

**Next.** [Read decisions back](#4-read-decisions-back).

## 4. Read decisions back

**Goal.** Read one approved decision, then list a vendor's decisions.

**Before you start.** At least one proposal is approved. You hold a `PROJECT_VIEWER` token or higher.

**Steps.**
1. Read one with [`GET /invoices/:invoice_id/state`](api-reference.md#get-invoicesinvoice_idstate) (`snippets/illustrative/read-an-invoice-decision.sh`, shell twin `.sh`). `total_minor_units` is an integer in the currency's minor unit: 15000 is 150.00 USD.

`snippets/illustrative/read-an-invoice-decision.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Reads one approved decision. Needs K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN
# (PROJECT_VIEWER or higher). Pass the invoice id as the first argument.
set -eu

BASE="$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/accounts-payable-processing-agent/api"
INVOICE_ID="${1:-inv-1001}"

curl -sS "$BASE/invoices/$INVOICE_ID/state" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
```
2. List a vendor's decisions with [`GET /invoices`](api-reference.md#get-invoices), filtered by `vendor_id` and `approval_route`, with `limit` (`snippets/illustrative/list-invoice-decisions.sh`, twin `.sh`). The answer is `{ "items": [ ... ] }`, each item shaped like the single decision.

`snippets/illustrative/list-invoice-decisions.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Lists approved decisions for one vendor, filtered by approval route.
# Needs K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN (PROJECT_VIEWER or higher).
set -eu

BASE="$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/accounts-payable-processing-agent/api"

curl -sS "$BASE/invoices?vendor_id=vendor-acme&approval_route=auto_approve&limit=10" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
```

**Check.** `items` holds the approved decisions, newest `decided_at` first among the records returned.

**When it goes wrong.**
- 400 `K9O_VALIDATION_ERROR` with `limit must be an integer from 1 to 500` or `approval_route must be one of auto_approve, manager_review, controller_review, reject`: fix the parameter.
- Empty `items`: no approved record matches. Pending proposals are not listed.
- More than `limit` records match: the route returns `limit` of them. Narrow with `vendor_id` or `approval_route`; there is no cursor.

**Next.** [Propose a payment file](#5-propose-a-payment-file).

## 5. Propose a payment file

**Goal.** Queue one payment batch of approved invoices for an admin to approve.

**Before you start.** The invoices have approved decisions in one currency; none has `approval_route` `reject` or `duplicate_check` `exact_duplicate`. You hold a `PROJECT_EDITOR` token.

**Steps.**
1. Call [`POST /payment-files/generate`](api-reference.md#post-payment-filesgenerate) with `format` (`ach`, `wire` or `check`), `invoice_ids` and, optionally, `scheduled_date` (`snippets/illustrative/propose-a-payment-file.sh`, twin `.sh`). `payment_file_id` in the answer is derived from the format, the invoice ids and the date.

`snippets/illustrative/propose-a-payment-file.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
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
```
2. An admin approves the pending change in the platform approval queue. It targets `ap_payment_files`.

**Check.** The pending change holds the same `invoice_ids` and `total_minor`. Sending the same format, invoices and date again gives the same `payment_file_id`, and that id is the proposal's document id.

**When it goes wrong.** A 422 `ACCOUNTS_PAYABLE_PROCESSING_AGENT_PAYMENT_FILE_REJECTED` refuses the whole batch and lists each cause in `rejections`, one entry per invoice with its `invoice_id` and a `reason`. Remove the listed invoices, or get them approved, and send again. Reasons are in the [reference](api-reference.md#5-errors).

The batch moves no money. It holds no payee or bank details and no file bytes; the payment itself happens in your own payment system.

**Next.** [Erase a vendor's records](#6-erase-a-vendors-records).

## 6. Erase a vendor's records

**Goal.** Delete every approved decision of one vendor, for example to answer an erasure request.

**Before you start.** You hold a `PROJECT_ADMIN` token. Pending proposals for the vendor are not reachable from this route: reject them in the Approvals queue first.

**Steps.**
1. Call [`DELETE /vendors/:vendor_id/invoices`](api-reference.md#delete-vendorsvendor_idinvoices) with the vendor's `vendor_id` (`snippets/illustrative/erase-a-vendor.sh`, twin `.sh`). The answer carries `vendor_id` and `deleted`.

`snippets/illustrative/erase-a-vendor.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Deletes every approved invoice decision of one vendor.
# Needs K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN (PROJECT_ADMIN role).
# Pass the vendor id as the first argument.
set -eu

BASE="$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/accounts-payable-processing-agent/api"
VENDOR_ID="${1:-vendor-acme}"

curl -sS -X DELETE "$BASE/vendors/$VENDOR_ID/invoices" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
```

2. When the request comes through the platform's subject erasure, the receipt shows the agent's answer, `deleted: 0` and `not_found: 1`: the agent holds the vendor id your system assigns, not an email address or a platform user id, so the platform's erasure call (`POST /erasure`) can match nothing. Erase the vendor's records with step 1.

**Check.** `GET /invoices` with that `vendor_id` returns `{ "items": [] }`.

**When it goes wrong.**
- 409 `ACCOUNTS_PAYABLE_PROCESSING_AGENT_ERASE_QUEUED`: a project approval policy on `ap_invoices` queued a delete instead of applying it. The erasure is not complete. Approve the queued deletion or lift the policy, then run the call again; what was already deleted stays deleted.

- 502 `ACCOUNTS_PAYABLE_PROCESSING_AGENT_ERASE_FAILED`: the removal stopped part-way. Call again.

**Next.** [Change what the agent is told](#7-change-what-the-agent-is-told).

## 7. Change what the agent is told

**Goal.** Change the inputs that steer a decision.

**Before you start.** Task 2 works.

**Steps.** The agent has no setting for its prompt or for your approval threshold. A project admin sets the model, the duplicate-check window, the total check, the GL-review mark and the payment formats in the Console (see the [reference](api-reference.md#4-settings)). What you control in the request is:
1. To change when an invoice goes to a manager, change `manager_review_threshold_major_units` in the body. The value is in major units of the invoice's currency and is shown to the model with the invoice.
2. To give the model purchase-order context, send `purchase_order` as the PO number, or `null` when there is none.
3. To give the model a vendor history, approve the vendor's earlier decisions. The model sees up to 20 of the vendor's most recent approved invoices.
4. Send the invoice again. A model answer is not the same twice, and the route is not a rule.

**Check.** The new proposal's `approval_route` and `anomaly_flags` reflect the change. The agent does not enforce a threshold: the model reads it as text.

**When it goes wrong.** A body that sets `model` is accepted and the field is ignored; the agent requests the model the install setting names. If the settings cannot be read the call answers 503 and does nothing.

**Next.** [Send the first invoice](#2-send-the-first-invoice-and-read-the-proposal) again with the new inputs.
