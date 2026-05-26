# Enterprise Memory / Kafka / Milvus Pipeline Diagnostics — Runbook

## Overview

The EM/Kafka/Milvus Pipeline Diagnostics tooling provides cross-component diagnostics for the Enterprise Memory ingestion pipeline. It collects runtime evidence from Kubernetes, Kafka brokers, and Milvus to help troubleshoot common ingestion issues.

### Components

| Script / Outputs | Mode | Status | Writes Data? |
|------------------|------|--------|--------------|
| `enterprise_memory_kafka_milvus_validation.py` → writes diagnostics under `reports/em_kafka_milvus_validation/<env>/<timestamp>/` | **Read-only + optional controlled write flow** | ✅ Ready, safe by default | No (default) / Yes (when write flow enabled) |
| `simulated_kafka_milvus_smoke_test.py` → writes smoke-test outputs under its simulated output directory | **Write (simulated / partial)** | ⚠️ NOT valid for full E2E — direct Kafka simulation only | Yes (Kafka + Milvus) |
| _(No API-based E2E script implemented yet)_ | **API-based E2E** | 🔲 Design below, requires developer input | Yes (API + MinIO + Kafka + Milvus) |

### Test Scope Clarification

| Test Type | What It Validates | Status |
|-----------|-------------------|--------|
| **A) Read-only diagnostics** | Pod health, logs, offsets, schema, BM25 | ✅ Ready |
| **B) API-based E2E smoke test** | Full path: API → MinIO → Kafka → consumer → Milvus | 🔲 Not implemented |
| **C) Direct Kafka partial smoke test** | _(Intended)_ Consumer → Milvus | ❌ Invalid — see below |

### Why the Direct Kafka Smoke Test Is Invalid

Investigation of the Enterprise Memory application code (2026-05-07) revealed:

1. **Consumer downloads from MinIO**: The first thing the consumer does after reading a Kafka event is download the file using `minio_path`. A fabricated message has no real MinIO object → **fails immediately**.

2. **Consumer validates LiteLLM credentials**: `if not all([litellm_proxy_url, litellm_team_id, litellm_team_key])` → raises ValueError.

3. **Tenant config must exist in DB**: `get_tenant_config(tenant_id, classification_context)` → if not found, processing fails.

4. **Side effects of failure**: The fake message creates DLQ entries, retry attempts, and error logs that pollute monitoring.

**Result**: A direct Kafka produce will NEVER reach Milvus. It fails at step 1 (MinIO download).

### Architecture

```
┌───────────────────────────────────────────────────────────────────────┐
│  Full E2E Path (what the CORRECT smoke test should use):               │
│                                                                         │
│  POST /v1/ingestions → MinIO upload → Kafka produce → Consumer → Milvus │
│  ────────────────────────────────────────────────────────────────────── │
│  (handled by EM API internally — all steps required)                    │
└───────────────────────────────────────────────────────────────────────┘

┌───────────────────────────────────────────────────────────────────────┐
│  Direct Kafka Produce (INVALID — will fail):                           │
│                                                                         │
│  Fake Kafka message ──▶ Consumer tries MinIO download ──▶ FAILS ❌     │
│  (no real file)          (minio_path points to nothing)                 │
└───────────────────────────────────────────────────────────────────────┘

┌───────────────────────────────────────────────────────────────────────┐
│  Read-only Diagnostics (no writes, always safe):                       │
│                                                                         │
│  Enterprise Memory ◄── diagnostics ──▶ Kafka ◄── diagnostics ──▶ Milvus  │
│  (pod status, logs)                    (offsets, lag)            (schema) │
└───────────────────────────────────────────────────────────────────────┘
```

---

## Prerequisites

- `kubectl` configured with correct context for the target cluster
- Python 3.10+
- `pymilvus==2.6.12` (for collection schema validation)
- Port-forward to Milvus if running locally: `kubectl port-forward svc/milvus 19530:19530 -n milvus`

---

## Recommended Execution Order

1. **First**: Run read-only diagnostics (always safe)
2. **Then**: If API auth/contract is available, use API-based E2E smoke test (NOT YET IMPLEMENTED)
3. **Only with team approval**: Run partial Kafka consumer smoke test (writes test data)

---

## Quick Start

### A) Read-Only Diagnostics (safe for any environment)

```bash
# Basic run for demo01
python .github/scripts/enterprise_memory/enterprise_memory_kafka_milvus_validation.py \
    --env demo01 --region us-east-1

# With collection check and time filter
python .github/scripts/enterprise_memory/enterprise_memory_kafka_milvus_validation.py \
    --env demo01 --region us-east-1 \
    --collection _emtenant1_sop_en_embeddings \
    --since 2026-05-04T16:00:00Z

# With custom recent window (only recent restarts = CRITICAL)
python .github/scripts/enterprise_memory/enterprise_memory_kafka_milvus_validation.py \
    --env demo01 --region us-east-1 \
    --recent-window-minutes 60
```

### B) API-Based E2E Smoke Test — NOT YET IMPLEMENTED

A full E2E test that uses the Enterprise Memory upload API endpoint is not yet available.
See the **Future API-Based E2E Smoke Test Design** section below for the complete specification.

**Why this is the correct approach:** The EM API handles MinIO upload, tenant config lookup,
Kafka event production, and ingestion DB record creation internally. The consumer then processes
a valid event with a real MinIO path.

### C) Direct Kafka Partial Smoke Test — INVALID / EXPERIMENTAL ONLY

> **⚠️ DO NOT USE FOR DEMO01 OR PRODUCTION VALIDATION.**
>
> This test WILL FAIL because the consumer's first step is to download from MinIO using
> `minio_path` from the Kafka event. A fabricated message has no real MinIO object.
>
> This script has been **REMOVED from the GitHub Actions workflow**.
> It remains as a local experimental file only.

```bash
# Use the simulated script for controlled partial infrastructure smoke tests only:
# .github/scripts/enterprise_memory/simulated_kafka_milvus_smoke_test.py
# It should NOT be used as a full end-to-end environment validation.
```

---

## Diagnostics Script Details (Read-Only)

### What it checks

| Section | Checks Performed |
|---------|-----------------|
| Enterprise Memory | Pod status, container logs, success/failure counters, BM25 warnings, max_poll_interval, rebalance events |
| Kafka | Topic existence, partition metadata, replication factor, ISR, offset-based DLQ depth, consumer group lag, DLQ sample |
| Milvus | Pod status, restart severity (recent vs historical), etcd connectivity, flush state, collection schema, BM25 function, indexes, entity count |

### CLI Arguments

| Argument | Default | Description |
|----------|---------|-------------|
| `--env` | `demo01` | Environment name |
| `--region` | `us-east-1` | AWS region |
| `--em-namespace` | `enterprise-memory` | EM Kubernetes namespace |
| `--kafka-namespace` | `kafka` | Kafka Kubernetes namespace |
| `--milvus-namespace` | `milvus` | Milvus Kubernetes namespace |
| `--kafka-topic` | `document.ingestion.events` | Kafka ingestion topic |
| `--kafka-dlq-topic` | `document.ingestion.dlq` | Kafka DLQ topic |
| `--kafka-consumer-group` | `enterprise-memory-ingestion-group` | Consumer group to check |
| `--collection` | _(none)_ | Milvus collection to inspect |
| `--since` | _(none)_ | RFC3339 timestamp for log filtering |
| `--tail` | `300` | Number of log lines to tail |
| `--recent-window-minutes` | `180` | Minutes to consider a restart "recent" |

### Exit Codes

| Code | Meaning |
|------|---------|
| 0 | OK — No issues detected |
| 1 | WARNING — Minor or historical issues |
| 2 | CRITICAL — Active problems requiring attention |

### Severity Logic

#### Milvus Restart Severity (v2.0.0 improvement)

Previous versions reported ALL historical restarts as CRITICAL. v2.0.0 uses a time-based window:

| Condition | Severity |
|-----------|----------|
| Pod currently in CrashLoopBackOff/Error/OOMKilled | CRITICAL |
| Last restart within `--recent-window-minutes` | CRITICAL |
| Historical restarts only (pods currently Running) | WARNING |
| No restarts | OK |

This fixes false positives where pods restarted days ago but are now healthy.

#### Kafka DLQ Depth (v2.0.0 improvement)

Previous versions used `kafka-console-consumer --timeout-ms` which was unreliable. v2.0.0 uses **offset-based depth**:

```
DLQ depth = latest_offset - earliest_offset (per partition, summed)
```

This uses `kafka-get-offsets.sh --time -1` (latest) and `--time -2` (earliest), with fallback to `GetOffsetShell`.

### Output Structure

```
reports/em_kafka_milvus_pipeline/<env>/<timestamp>/
├── summary.md          # Human-readable report
├── summary.json        # Machine-readable report
└── raw/
    ├── kubectl_context.txt
    ├── enterprise_memory_pods.txt
    ├── enterprise_memory_images.txt
    ├── enterprise_memory_logs.txt
    ├── enterprise_memory_error_patterns.txt
    ├── enterprise_memory_error_search.txt
    ├── kafka_topics.txt
    ├── kafka_consumer_group.txt
    ├── kafka_dlq_sample.txt
    ├── kafka_offsets.txt
    ├── milvus_pods.txt
    ├── milvus_images.txt
    ├── milvus_top.txt
    ├── milvus_pvcs.txt
    ├── milvus_events.txt
    ├── milvus_logs_current.txt
    ├── milvus_logs_previous.txt
    └── milvus_error_search.txt
```

---

## Partial Smoke Test Details — DEPRECATED / INVALID

> **This section is retained for reference only. The direct Kafka smoke test does not work as intended.**

### Why It Fails

The EM consumer (`kafka_consumer_service.py`) processes events in this order:
1. **Download file from MinIO** (`minio_path` from event) → ❌ FAILS HERE (no real file)
2. Parse and chunk the document
3. Generate embeddings via LiteLLM proxy
4. Store in Milvus

A fabricated Kafka message cannot pass step 1.

### What It Was Intended To Do

| Step | Action | Reality |
|------|--------|---------|
| 1 | Produce 1 test message directly to Kafka | Message is consumed but fails |
| 2 | Wait for EM consumer to process | Consumer fails at MinIO download |
| 3 | Query Milvus for test vector | Vector never arrives |
| 4 | (Optional) Cleanup | Nothing to clean up |

### Script Location (experimental only)

```
.github/scripts/enterprise_memory/simulated_kafka_milvus_smoke_test.py
```

Not in CI/CD. Not recommended for use.

---

## GitHub Actions Integration

### Workflow Inputs — Read-Only Diagnostics (safe for all environments)

| Input | Value | Purpose |
|-------|-------|---------|
| `run_em_kafka_milvus_diagnostics` | `true` | Enable read-only diagnostics |
| `em_kafka_milvus_collection` | `_emtenant1_sop_en_embeddings` | Collection to check |
| `em_kafka_milvus_since` | _(empty)_ | Time filter for logs |
| `fail_on_em_kafka_milvus_diagnostics_critical` | `false` | Fail workflow on CRITICAL |

These are safe for all environments and do not write any data.

### Smoke Test — REMOVED FROM WORKFLOW

The direct Kafka partial smoke test has been **removed from the GitHub Actions workflow** (2026-05-07).

**Reason**: Investigation confirmed the EM consumer requires a real MinIO file (downloaded from `minio_path`).
A fabricated Kafka message fails at the download step and never reaches Milvus.

The proper smoke test should use the Enterprise Memory API (`POST /v1/ingestions`).
See the **Future API-Based E2E Smoke Test Design** section below.

### Running via GitHub Actions

1. Go to Actions → **"Enterprise Memory / Kafka / Milvus Validation"**
2. Click "Run workflow"
3. Select environment and validation mode (`em-read-only-validation` or `simulated-kafka-milvus-smoke-test`)
4. Configure optional parameters (namespaces, topics, log tail lines)
5. Optionally set `em_kafka_milvus_collection` for schema/BM25 validation

### Artifacts

Diagnostics reports are uploaded as workflow artifacts:
- Name: `em-kafka-milvus-diagnostics-<env>-<run_number>`
- Retention: 30 days

---

## Troubleshooting

### Common Issues

#### "pymilvus not installed"
```bash
pip install pymilvus==2.6.12
```
The workflow already installs this. For local runs, install manually.

#### "Cannot connect to Milvus"
```bash
kubectl port-forward svc/milvus 19530:19530 -n milvus &
export MILVUS_ENDPOINT=http://127.0.0.1:19530
```

#### "No Kafka broker pod found"
Check the namespace and that Kafka pods are running:
```bash
kubectl get pods -n kafka
```

#### Historical restarts showing as WARNING (not CRITICAL)
This is intentional (v2.0.0). Use `--recent-window-minutes 9999` if you want all restarts to be CRITICAL.

#### DLQ depth shows 0 but diagnostics previously showed messages
The offset-based check (v2.0.0) is more reliable. If `earliest == latest`, the topic is truly empty. Previous versions used console-consumer with timeout which could report false positives.

#### Smoke test shows PASSED but full pipeline is broken
The partial smoke test has been deprecated — it cannot pass because the consumer requires
a real MinIO file. If you see this text in old documentation, ignore it.
Use read-only diagnostics to check the full picture, and implement the API-based E2E test
when ready.

### Interpreting Results

| Overall Status | Action |
|---------------|--------|
| OK | Pipeline healthy, no action needed |
| WARNING | Review findings, likely minor/historical issues |
| CRITICAL | Active problem — investigate immediately |

### Key Metrics to Watch

| Metric | Healthy | Concerning |
|--------|---------|-----------|
| `kafka_lag_total` | 0 | > 100 |
| `kafka_dlq_depth` | 0 | > 0 |
| `em_max_poll_interval_exceeded` | 0 | > 0 |
| `milvus_recent_restart_count` | 0 | > 0 |
| `em_ingestion_completed` | > 0 | 0 (no recent success) |

---

## Future API-Based E2E Smoke Test Design

> **Status**: Not implemented. Requires developer input on items marked ❓ below.

### Concept

A proper E2E smoke test must use the Enterprise Memory API (`POST /v1/ingestions`) which
internally handles MinIO upload, tenant config lookup, and Kafka event production.
The consumer then processes a **valid** event with a **real** MinIO path.

### Flow

```
┌─────────────────────────────────────────────────────────────────────────┐
│  1. Obtain Keycloak token (backend client credentials grant)             │
│  2. POST /v1/ingestions with test file                                   │
│     - Headers: tenant-id, classification-context, language, Bearer token │
│     - Body: multipart/form-data (files field)                            │
│  3. API returns ingestion_id (status=PENDING)                            │
│  4. Poll GET /v1/ingestions/{ingestion_id} for status change             │
│  5. Query Milvus collection for vectors with matching ingestion_id       │
│  6. (Optional) Cleanup test vectors from Milvus                          │
└─────────────────────────────────────────────────────────────────────────┘
```

### Required Configuration

| Parameter | Source | Status |
|-----------|--------|--------|
| API base URL | SSM: `/<env>/riai/enterprise_memory/external_url` | ✅ Known: `https://demo01.riai-le.accenture.com/riai/enterprise-memory` |
| Keycloak URL | SSM: `/<env>/riai/enterprise_memory/keycloak/url` | ✅ Available |
| Keycloak realm | SSM: `/<env>/riai/enterprise_memory/keycloak/realm` | ✅ Available |
| Backend client ID | SSM: `/<env>/riai/enterprise_memory/keycloak/backend_client_id` | ✅ Known: `enterprise-memory-backend-core` |
| Backend client secret | SSM: `/<env>/riai/enterprise_memory/keycloak/backend_client_secret` | ❓ Available in SSM, need workflow access |
| tenant-id | Must exist in `em_tenant_configs` DB table with `is_active=True` | ❓ Need confirmation of valid values for demo01 |
| classification-context | Must match DB row (case-sensitive!) | ❓ Need confirmation of valid values |
| language | e.g. `EN` | ❓ Need confirmation of valid values |
| LiteLLM team key | Stored in tenant_config DB row | ❓ Pre-configured per tenant |
| Milvus collection name | `_{tenant_id_no_hyphens}_{classification_context}_{language}_embeddings` | Derived from above |

### API Contract (from EM application code)

```
POST /v1/ingestions
Authorization: Bearer <keycloak_token>
Content-Type: multipart/form-data

Headers (required):
  tenant-id: <string>
  classification-context: <string>
  language: <string>

Headers (optional):
  trace-id: <string>

Body:
  files: <binary file(s)>  (field name MUST be "files")
  ingestion_id: <optional string>  (auto-generated if omitted)
  source_id: <optional string>

Response (202):
  {
    "status": "PENDING",
    "ingestion_id": "<uuid>",
    "documents": [...],
    "batch_id": "<uuid>"
  }
```

### Token Acquisition (Keycloak client_credentials grant)

```
POST <keycloak_url>/realms/<realm>/protocol/openid-connect/token
Content-Type: application/x-www-form-urlencoded

grant_type=client_credentials
client_id=enterprise-memory-backend-core
client_secret=<from SSM>

(Token audience: integration-hub-backend-core)
```

### Collection Naming Logic (from EM source code)

```python
def resolve_collection_name(tenant_id, classification_context, language):
    return f"_{tenant_id.replace('-', '')}_{classification_context}_{language}_embeddings"

# Example:
# tenant_id="em-tenant1", classification_context="SOP", language="EN"
# → "_emtenant1_SOP_EN_embeddings"
#
# NOTE: Case is PRESERVED (not lowercased) — headers determine final case
```

### Observability Hooks (before/after)

| Check | Before Test | After Test | Purpose |
|-------|-------------|------------|---------|
| Kafka consumer lag | Record baseline | Compare | Confirm message was consumed |
| DLQ depth | Record baseline | Compare | Confirm no DLQ entries added |
| EM consumer logs | — | Search by ingestion_id | Confirm processing events |
| Milvus entity count | Record baseline | Compare | Confirm vector(s) inserted |

### Safety Design

| Gate | Description |
|------|-------------|
| Dry-run default | Shows API call that would be made, no actual POST |
| Explicit write flag | `--allow-write-test` + confirmation phrase |
| Test file is minimal | Small .txt (e.g. "Diagnostic smoke test. Safe to delete.") |
| Unique ingestion prefix | `PIPELINE_DIAGNOSTICS_E2E_TEST_<uuid>` |
| Cleanup disabled by default | `--allow-cleanup` flag required separately |
| Manual cleanup instructions | Prints Milvus filter query for manual deletion |
| Status polling timeout | Max 120s before declaring failure |
| No deletion without prefix check | Refuse to delete anything not matching test prefix |

### Cleanup Considerations

- **No public DELETE API exists** in Enterprise Memory
- Cleanup options:
  - Direct Milvus `client.delete(filter='ingestion_id == "..."')` via pymilvus
  - Background PurgeService (not controllable via API)
  - Manual DB record removal from `em_ingestion_documents`
  - MinIO object deletion (test file remains in bucket)

### Open Questions for Developers

| # | Question | Impact |
|---|----------|--------|
| 1 | What tenant_id + classification_context values exist in demo01 `em_tenant_configs`? | Cannot call API without valid config |
| 2 | Is `classification_context` case-sensitive in headers? (DB lookup uses `==` exact match) | Wrong case = tenant not found |
| 3 | Can the GitHub Actions runner access the Keycloak backend_client_secret from SSM? | Needed for token acquisition |
| 4 | Is there a dedicated test/sandbox tenant for safe testing? | Avoid polluting real data |
| 5 | What Kafka topic name does the consumer subscribe to? (Strimzi CRD managed) | Needed for lag monitoring |
| 6 | Are there existing collections with the BM25 mapping warning? | May block inserts on existing collections |

### Implementation Priority

1. **P0**: Get answers to open questions from EM developers
2. **P1**: Implement Keycloak token acquisition
3. **P1**: Implement `POST /v1/ingestions` with test file
4. **P2**: Add status polling (`GET /v1/ingestions/{id}`)
5. **P2**: Add Milvus vector verification
6. **P3**: Add before/after observability (lag, DLQ, logs)
7. **P3**: Add optional cleanup

---

## Version History

| Version | Date | Changes |
|---------|------|---------|
| 2.1.0 | 2026-05-07 | Removed partial smoke test from workflow (invalid — consumer requires real MinIO file). Added API-based E2E design. Updated runbook with investigation findings. |
| 2.0.0 | 2026-05 | Recent-window severity, offset-based DLQ, EM log counters, BM25 validation, schema check, partial smoke test (renamed, safety gates corrected) |
| 1.1.0 | 2026-05 | Improved container selection, lag parsing, since support, Windows compat |
| 1.0.0 | 2026-05 | Initial implementation |
