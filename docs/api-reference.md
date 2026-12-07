# Accounts Payable Processing Agent: API reference

For operators and integrators. This reference describes version 1.4.0.

## Contents

1. [Functions](#1-functions)
2. [Routes](#2-routes)
3. [Tables](#3-tables)
4. [Settings](#4-settings)
5. [Errors](#5-errors)

Base path for every route: `<gateway-url>/@<project-slug>/extensions/accounts-payable-processing-agent/api`. Every route except `POST /erasure` takes `Authorization: Bearer <operator-token>`; every route answers JSON. A caller below the route's role is refused by the gateway before the route runs. The extension has no schedules, no webhook routes and writes no events of its own, so those headings are omitted.

## 1. Functions

### `bff`

The one sandbox function (Bun) that serves the six routes in [section 2](#2-routes). The gateway dispatches each operator request to it with a token for that request; you do not call it directly.

| | |
|---|---|
| Called by | the gateway, for an operator request to a route below, and the platform's erasure process for `POST /erasure` |
| Needs | the route's role, in the project the request names |
| Idempotent | see each route |
| Limits | none set by the extension |

## 2. Routes

### `POST /invoices/ingest`

Processes one invoice: reads the vendor's prior approved invoices, asks the install's model (`phi-3-mini` unless the settings choose `mistral-7b`) for a decision, and queues the decision as a proposal to `ap_invoices`.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR`, in the project in the URL |
| Idempotent | no key. Each call asks the model and queues a proposal whose document id is `invoice_id`. |
| Limits | 1000 line items; field lengths below |

**Input** (JSON body)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `invoice_id` | string | yes | | 1 to 128 characters. Becomes the document id. |
| `source` | string | yes | | 1 to 64 characters. A label you choose for where the invoice came from, for example `invoice-inbox`. Shown to the model; not stored. |
| `vendor_id` | string | yes | | 1 to 128 characters |
| `vendor_name` | string | yes | | 1 to 200 characters. Shown to the model; not stored. |
| `is_known_vendor` | boolean | yes | | Whether the vendor has prior invoices in the project. Shown to the model. |
| `purchase_order` | string or null | yes | | 1 to 128 characters, or `null` |
| `total_amount_major_units` | number | yes | | 0 or more, major units (dollars). Stored as integer minor units. |
| `currency` | string | yes | | Three uppercase letters (ISO 4217) |
| `line_items` | array of object | yes | | 1 to 1000 entries |
| `line_items[].description` | string | yes | | up to 500 characters |
| `line_items[].amount` | number | yes | | 0 or more, major units |
| `invoice_date` | string | yes | | `YYYY-MM-DD`, a real calendar date |
| `manager_review_threshold_major_units` | number | yes | | 0 or more. Shown to the model; not enforced by the agent. |

A `model` field in the body is ignored. The agent requests the model the install setting names.

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `invoice_id` | string | Echo of the input |
| `status` | string | Always `queued`. Nothing is in effect until an admin approves it in the platform approval queue. |
| `pending_change_id` | string | The Maker-Checker pending change id |
| `duplicate_check` | string | `unique`, `likely_duplicate` or `exact_duplicate` |
| `duplicate_of` | string or null | Prior invoice id. Set whenever `duplicate_check` is `exact_duplicate`. |
| `proposed_gl_code` | string | 1 to 100 characters, as the model wrote it, for example `6010-Office Supplies` |
| `approval_route` | string | `auto_approve`, `manager_review`, `controller_review` or `reject` |
| `confidence` | number | 0 to 1 |
| `anomaly_flags` | array of string | Any of `missing_po`, `amount_exceeds_threshold`, `new_vendor`, `off_cycle_date`, `math_mismatch`, no repeats. The agent adds `math_mismatch` when the total and the line-item sum differ by more than the install allows. |
| `gl_review_required` | boolean | `true` when the install setting marks this decision's GL code for review: every decision, or those with `confidence` below 0.8. The decision is a proposal either way. |

A duplicate is a result (`duplicate_check`), not an error.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A body field is missing or out of range; the message names the field | Fix the field |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_MODEL_OUTPUT_INVALID` | 422 | The model's answer failed validation | Send again |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_INFERENCE_FAILED` | 502 | The model call failed | Retry |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_HISTORY_FAILED` | 502 | The read of prior invoices failed | Retry |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_WRITE_FAILED` | 502 | The proposal was not accepted as pending | Retry |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install's settings could not be read; nothing was done | Retry |

**Example**: `snippets/illustrative/ingest-an-invoice.sh`, `snippets/illustrative/ingest-an-invoice.sh`

### `GET /invoices/:invoice_id/state`

Reads one approved decision.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` |
| Idempotent | yes, read only |
| Limits | `invoice_id` 1 to 128 characters |

**Input**: path parameter `invoice_id`.

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `invoice_id` | string | |
| `vendor_id` | string | |
| `invoice_date` | string | `YYYY-MM-DD` |
| `total_minor_units` | integer | In the currency's minor unit; 15000 USD is 150.00 |
| `currency` | string | |
| `duplicate_check` | string | `unique`, `likely_duplicate`, `exact_duplicate` |
| `duplicate_of` | string or null | |
| `gl_code` | string | |
| `approval_route` | string | `auto_approve`, `manager_review`, `controller_review`, `reject` |
| `confidence` | number | 0 to 1 |
| `flags` | array of string | The anomaly flags |
| `model` | string | The model named when the decision was made |
| `decided_at` | ISO 8601 timestamp | When the decision was made, not when it was approved |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `invoice_id` is empty or over 128 characters | Fix the id |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_INVOICE_NOT_FOUND` | 404 | No approved decision has this id | Check the Approvals queue; the proposal may be waiting, rejected, or erased |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_READ_FAILED` | 502 | The read failed | Retry |

**Example**: `snippets/illustrative/read-an-invoice-decision.sh`, `snippets/illustrative/read-an-invoice-decision.sh`

### `GET /invoices`

Lists approved decisions.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` |
| Idempotent | yes, read only |
| Limits | `limit` 1 to 500, default 50; no cursor |

**Input** (query string)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `vendor_id` | string | no | all vendors | 1 to 128 characters |
| `approval_route` | string | no | all routes | `auto_approve`, `manager_review`, `controller_review` or `reject` |
| `limit` | integer | no | 50 | 1 to 500 |

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `items` | array of object | Each item has the fields of `GET /invoices/:invoice_id/state`. Sorted by `decided_at`, newest first, among the records returned. When more than `limit` records match, which ones come back is not specified. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `limit` is not an integer from 1 to 500, `vendor_id` is empty or over 128 characters, or `approval_route` is not one of the four values | Fix the parameter |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_READ_FAILED` | 502 | The read failed | Retry |

**Example**: `snippets/illustrative/list-invoice-decisions.sh`, `snippets/illustrative/list-invoice-decisions.sh`

### `DELETE /vendors/:vendor_id/invoices`

Deletes every approved decision of one vendor, to answer an erasure request.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_ADMIN`, in the project in the URL |
| Idempotent | yes. A second call finds nothing and answers `deleted: 0`. |
| Limits | up to 5000 records per call (pages of 100, at most 50 rounds); `vendor_id` 1 to 128 characters |

**Input**: path parameter `vendor_id`.

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `vendor_id` | string | Echo of the input |
| `deleted` | integer | Records deleted by this call |

Pending proposals are not reachable from this route. Reject them in the Approvals queue.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `vendor_id` is empty or over 128 characters | Fix the id |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_ERASE_QUEUED` | 409 | A project approval policy queued a delete. It was not applied; the erasure is not complete. | Approve the queued deletion or lift the policy, then call again |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_ERASE_FAILED` | 502 | The removal stopped part-way, or more than 5000 records matched | Call again to continue |

**Example**: `snippets/illustrative/erase-a-vendor.sh`, `snippets/illustrative/erase-a-vendor.sh`

### `POST /erasure`

The platform's subject-erasure call. The manifest declares it as the extension's `erasure_hook` with `auth: "erasure"` and no role: an operator token cannot reach it, and only the platform's erasure process calls it.

| | |
|---|---|
| Called by | the platform, when a subject is erased |
| Needs | nothing from you; it takes no operator role |
| Idempotent | yes. The answer does not depend on the delivery. |
| Limits | `deliveryId`, `erasureId` and `subjectId` 1 to 128 characters; the answer is far under the platform's 4 KiB cap |

**Input**: a JSON body. The platform sends its opaque ids and a count per collection it matched itself, never an email address.

| Field | Type | Required | Notes |
|---|---|---|---|
| `deliveryId` | string | yes | Stable across the platform's retries |
| `erasureId` | string | yes | The erasure request |
| `subjectId` | string | yes | The platform's opaque subject id |
| `matches` | array of object | no | `kind`, `name`, `count` per collection the platform matches itself; the agent does not read it |

**What it does.** `ap_invoices` is keyed by `vendor_id`, the id your system gives a vendor. The agent stores no email address and no platform user id, so it can match nothing in `ap_invoices` to the subject. The call deletes nothing and says so.

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `status` | string | `done` |
| `outcome.deleted` | integer | Records erased for the subject: `0` |
| `outcome.not_found` | integer | Collections the agent could not match to the subject: `1` |
| `outcome.ap_invoices` | integer | Records deleted from `ap_invoices`: `0` |

The erasure receipt carries these counts, so a zero reads as "could not be matched", not as "covered". To erase a vendor's records, call [`DELETE /vendors/:vendor_id/invoices`](#delete-vendorsvendor_idinvoices) with that vendor's id.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | The body is not an object, or `deliveryId`, `erasureId` or `subjectId` is missing or longer than 128 characters | The platform counts it as a failed attempt and retries |

### `POST /payment-files/generate`

Proposes one payment batch of approved invoices to `ap_payment_files`. The batch holds no payee or bank details and no file bytes; nothing moves money.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR`, in the project in the URL |
| Idempotent | The same `format`, `invoice_ids` and `scheduled_date` give the same `payment_file_id`, which is the proposal's document id. |
| Limits | 1 to 100 invoice ids |

**Input** (JSON body)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `format` | string | yes | | `ach`, `wire` or `check`; a format the install has not enabled answers 409 (only `ach` is enabled until the settings change). Recorded on the proposal. |
| `invoice_ids` | array of string | yes | | 1 to 100 entries, each 1 to 128 characters, no repeats |
| `scheduled_date` | string | no | `null` | `YYYY-MM-DD` |

Each invoice must have an approved decision, a route other than `reject`, a `duplicate_check` other than `exact_duplicate`, and one currency shared by the whole file. The batch is all or nothing.

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `payment_file_id` | string | `pf_` and 32 hex characters |
| `status` | string | Always `pending_maker_checker` |
| `pending_change_id` | string | The Maker-Checker pending change id |
| `format` | string | `ach`, `wire` or `check` |
| `invoice_ids` | array of string | Sorted |
| `total_minor_units` | integer | Sum of the invoice totals in the currency's minor unit |
| `currency` | string | |
| `scheduled_date` | string or null | |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `format`, `invoice_ids` or `scheduled_date` is invalid or `invoice_ids` repeats an id | Fix the body |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_PAYMENT_FORMAT_NOT_ENABLED` | 409 | The format is not enabled in the install's settings | Enable it, or use an enabled format |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install's settings could not be read | Retry |
| `COLLECTION_MISSING` | 409 | A collection the route uses does not exist in the project. The answer adds `collection` with its name: `ap_invoices` or `ap_payment_files`. | After an operator creates the collection |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_PAYMENT_FILE_REJECTED` | 422 | The batch was not proposed; `rejections[]` says why | Remove the listed invoices |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_READ_FAILED` | 502 | An invoice read failed | Retry |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_WRITE_FAILED` | 502 | The proposal was not accepted as pending | Retry |

**Example**: `snippets/illustrative/propose-a-payment-file.sh`, `snippets/illustrative/propose-a-payment-file.sh`

## 3. Tables

The agent declares no table schema. It proposes documents to two collections, and reads and deletes in `ap_invoices`.

### `ap_invoices`

One document per approved invoice decision. Document id: `invoice_id`.

| Column | Type | Nullable | Meaning |
|---|---|---|---|
| `invoice_id` | string | no | The invoice id |
| `vendor_id` | string | no | The vendor id |
| `invoice_date` | string | no | `YYYY-MM-DD` |
| `invoice_total_minor` | integer | no | Invoice total in the currency's minor unit |
| `invoice_currency` | string | no | ISO 4217 code |
| `duplicate_check` | string | no | `unique`, `likely_duplicate`, `exact_duplicate` |
| `duplicate_of` | string | yes | Prior invoice id |
| `gl_code` | string | no | The model's GL code |
| `gl_review_required` | boolean | no | Whether the install setting marks this decision's GL code for review |
| `approval_route` | string | no | `auto_approve`, `manager_review`, `controller_review`, `reject` |
| `ap_confidence` | number | no | 0 to 1 |
| `ap_flags` | array of string | no | Anomaly flags, possibly empty |
| `ap_model` | string | no | The model the install setting named: `phi-3-mini` or `mistral-7b` |
| `ap_at` | ISO 8601 timestamp | no | When the decision was made |

Written by: proposal only, approved by an admin in the platform approval queue. Read by: the three read and payment routes, which filter on `invoice_id`, `vendor_id` and `approval_route`. Deleted by: `DELETE /vendors/:vendor_id/invoices`. Retention: none set. The agent defines no index. A read of one vendor returns up to 50 documents, and the model sees the 20 most recent.

### `ap_payment_files`

One document per proposed payment batch. Document id: `payment_file_id`. The agent only proposes to it; no route reads or deletes it.

| Column | Type | Nullable | Meaning |
|---|---|---|---|
| `payment_file_id` | string | no | `pf_` and 32 hex characters |
| `format` | string | no | `ach`, `wire` or `check` |
| `invoice_ids` | array of string | no | Sorted invoice ids |
| `total_minor` | integer | no | Sum in the currency's minor unit |
| `currency` | string | no | ISO 4217 code |
| `scheduled_date` | string | yes | `YYYY-MM-DD` |
| `requested_at` | ISO 8601 timestamp | no | When the batch was proposed |

## 4. Settings

The extension declares seven install settings. A project admin sets them in the Console; each change needs a fresh step-up. The agent reads them on every request to `POST /invoices/ingest` and `POST /payment-files/generate`, never from a request body. A value that is set but outside its type or bounds counts as unreadable.

| Key | Type | Default | Bounds | Used by |
|---|---|---|---|---|
| `enabled_payment_formats` | list of `ach`, `wire`, `check` | `["ach"]` | up to 3 entries | `POST /payment-files/generate` refuses a format not listed (409) |
| `tolerance_rule_mode` | `strict` or `percentage` | `percentage` | | `POST /invoices/ingest` sets `math_mismatch` when the total and the line-item sum differ by more than the mode allows |
| `default_tolerance_percentage` | integer | `2` | 0 to 10 | the allowed difference under `percentage`, as a whole percent of the total |
| `dedup_window_days` | integer | `30` | 1 to 365 | only approved invoices of the vendor dated within this many days of the invoice are shown to the model |
| `default_inference_model` | `phi-3-mini` or `mistral-7b` | `phi-3-mini` | | the model each ingest call requests |
| `mc_gl_coding_threshold` | `borderline` or `all` | `borderline` | | which decisions carry `gl_review_required: true`: `all`, or those with model confidence below 0.8 |
| `audit_inference_execution_enabled` | boolean | `false` | | each model call tries to emit one audit event (outcome and model name); the an event is written only when the platform accepts it |

If the settings cannot be read, both routes answer 503 `ACCOUNTS_PAYABLE_PROCESSING_AGENT_SETTINGS_UNAVAILABLE` and do nothing. There are no feature flags.

## 5. Errors

Every route answers a failure as `{ "ok": false, "error": "<text>", "code": "<code>" }`. Branch on `code`. A payment-file 422 adds `rejections`; a 409 `COLLECTION_MISSING` adds `collection`.

A failure also carries `message` (the same text as `error`) and `context` (the other fields of the failure).

| Code | Status | Reasons | Retry can succeed |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | The `error` text names the field that failed, never its value | After you fix the input |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_INVOICE_NOT_FOUND` | 404 | No approved decision has the id. The proposal may be waiting, rejected or erased. | After approval |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_MODEL_OUTPUT_INVALID` | 422 | The model's answer is not JSON, not an object, or breaks a rule: `duplicate_check`, `approval_route` or a flag outside the allowed values; `glCodeSuggestion` empty; `confidence` outside 0 to 1; `flags` not an array; `duplicate_of` neither a string nor null; `duplicate_of` null with `exact_duplicate`; `approval_route` `reject` with `unique` and no flags. The response does not say which. | Yes, the model answers differently |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_INFERENCE_FAILED` | 502 | The model call failed | Yes |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_HISTORY_FAILED` | 502 | The read of the vendor's prior invoices failed | Yes |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_READ_FAILED` | 502 | A read of `ap_invoices` failed | Yes |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_WRITE_FAILED` | 502 | A proposal was not accepted as pending, or no proposal was made | Yes |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_ERASE_FAILED` | 502 | The removal stopped part-way, or more than 5000 records matched | Yes, and it continues |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_ERASE_QUEUED` | 409 | A project approval policy queued a delete; the erasure is not complete | After the queued deletion is approved or the policy is lifted |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_PAYMENT_FILE_REJECTED` | 422 | See the reasons below | After you change the invoices |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install's settings could not be read, or one is outside its bounds; nothing was done | Yes, once the settings can be read |
| `ACCOUNTS_PAYABLE_PROCESSING_AGENT_PAYMENT_FORMAT_NOT_ENABLED` | 409 | The format is not enabled in the install's settings | After the format is enabled |

**`rejections[].reason`** on `ACCOUNTS_PAYABLE_PROCESSING_AGENT_PAYMENT_FILE_REJECTED`. Each entry is `{ "invoice_id": <string or null>, "reason": <reason> }`.

| Reason | `invoice_id` | Meaning |
|---|---|---|
| `not_approved` | the invoice | No approved decision has this id (it may be waiting for its checker) |
| `approval_route_reject` | the invoice | The approved decision's route is `reject` |
| `exact_duplicate` | the invoice | The approved decision's `duplicate_check` is `exact_duplicate` |
| `currency_mismatch` | `null` | The invoices do not share one currency |
| `total_not_representable` | the invoice, or `null` for the sum | An invoice total is not a payable integer, or the sum is too large |
