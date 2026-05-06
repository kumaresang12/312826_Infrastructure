# Enterprise Memory / Kafka / Milvus Pipeline Diagnostics — Runbook

## Overview

The EM/Kafka/Milvus Pipeline Diagnostics tooling provides cross-component diagnostics for the Enterprise Memory ingestion pipeline. It collects runtime evidence from Kubernetes, Kafka brokers, and Milvus to help troubleshoot common ingestion issues.

### Components

| Script | Mode | Scope | Writes Data? |
|--------|------|-------|--------------|
| `em_kafka_milvus_pipeline_diagnostics.py` | **Read-only** | Full cross-component diagnostics | No |
| `em_kafka_consumer_milvus_smoke_test.py` | **Write (opt-in)** | Partial: Kafka consumer → Milvus only | Yes (Kafka + Milvus) |
| _(Not implemented)_ | — | Full E2E: API upload → MinIO → Kafka → Milvus | — |

### Test Scope Clarification

| Test Type | What It Validates | What It Bypasses |
|-----------|-------------------|------------------|
| **A) Read-only diagnostics** | Pod health, logs, offsets, schema, BM25 | Nothing (no writes) |
| **B) API-based E2E smoke test** | Full path: API → MinIO → Kafka → consumer → Milvus | _(NOT IMPLEMENTED — requires EM API auth/contract)_ |
| **C) Kafka consumer partial smoke test** | Consumer → chunking → embeddings → Milvus insert | EM API validation, MinIO upload, ingestion DB, producer |

**Important:** The partial smoke test (C) does NOT prove the full ingestion pipeline works.
It only proves the consumer can pick up a message and write to Milvus.
Direct Kafka produce is not equivalent to a real API upload.

### Architecture

```
┌───────────────────────────────────────────────────────────────────────┐
│  Full E2E Path (NOT tested by partial smoke test):                     │
│                                                                         │
│  API Upload → MinIO → EM Producer → Kafka → EM Consumer → Milvus     │
│  ─────────    ─────    ──────────                                       │
│  (bypassed)  (bypassed) (bypassed)                                      │
└───────────────────────────────────────────────────────────────────────┘

┌───────────────────────────────────────────────────────────────────────┐
│  Partial Smoke Test (what the current script validates):               │
│                                                                         │
│  Direct Kafka Produce ──▶ EM Consumer ──▶ Chunking ──▶ Milvus Insert │
└───────────────────────────────────────────────────────────────────────┘

┌───────────────────────────────────────────────────────────────────────┐
│  Read-only Diagnostics (no writes):                                    │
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
python .github/scripts/diagnostics/em_kafka_milvus_pipeline_diagnostics.py \
    --env demo01 --region us-east-1

# With collection check and time filter
python .github/scripts/diagnostics/em_kafka_milvus_pipeline_diagnostics.py \
    --env demo01 --region us-east-1 \
    --collection _emtenant1_sop_en_embeddings \
    --since 2026-05-04T16:00:00Z

# With custom recent window (only recent restarts = CRITICAL)
python .github/scripts/diagnostics/em_kafka_milvus_pipeline_diagnostics.py \
    --env demo01 --region us-east-1 \
    --recent-window-minutes 60
```

### B) API-Based E2E Smoke Test — NOT IMPLEMENTED

A full E2E test that uses the Enterprise Memory upload API endpoint is not yet available.
When the EM API contract and authentication mechanism are documented, a separate script
should be created that:
1. Uploads a test document via the EM API
2. Waits for processing through MinIO → Kafka → consumer → Milvus
3. Verifies the vector exists in the collection

### C) Partial Smoke Test: Kafka Consumer → Milvus (WRITES DATA)

**This script writes test data. Do not run without team approval.**

```bash
# Dry-run (shows what would happen, NO writes, NO API upload, NO cleanup)
python .github/scripts/diagnostics/em_kafka_consumer_milvus_smoke_test.py \
    --env demo01 --collection _emtenant1_sop_en_embeddings

# Write test (produces directly to Kafka, verifies Milvus):
python .github/scripts/diagnostics/em_kafka_consumer_milvus_smoke_test.py \
    --env demo01 --collection _emtenant1_sop_en_embeddings \
    --allow-write-test \
    --confirm "I_UNDERSTAND_THIS_CREATES_TEST_INGESTION_DATA"

# Write test + cleanup (deletes test vector after — destructive):
python .github/scripts/diagnostics/em_kafka_consumer_milvus_smoke_test.py \
    --env demo01 --collection _emtenant1_sop_en_embeddings \
    --allow-write-test \
    --confirm "I_UNDERSTAND_THIS_CREATES_TEST_INGESTION_DATA" \
    --allow-cleanup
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

## Partial Smoke Test Details (Kafka Consumer → Milvus)

### What it does (and what it does NOT do)

| Step | Action | Bypasses |
|------|--------|----------|
| 1 | Produces 1 test message **directly to Kafka** | EM API validation, MinIO upload, ingestion DB |
| 2 | Waits for EM consumer to pick up and process | — |
| 3 | Queries Milvus to verify vector exists | — |
| 4 | (Optional) Deletes test vector | — |

### What it does NOT validate

- Enterprise Memory API endpoint availability
- API authentication/authorization
- MinIO upload path
- Ingestion database record creation
- EM producer code path (normal Kafka publish)

### Safety Gates

| Requirement | Purpose |
|-------------|---------|
| `--allow-write-test` | Flag to enable Kafka produce |
| `--confirm "I_UNDERSTAND_THIS_CREATES_TEST_INGESTION_DATA"` | String confirmation (not a boolean) |
| `--allow-cleanup` | Separate flag to enable deletion (disabled by default) |

**Cleanup is disabled by default.** Without `--allow-cleanup`:
- Test data remains in Milvus after the test
- Script reports exactly what was created and how to clean it manually
- Only records with strict prefix `PIPELINE_DIAGNOSTICS_SMOKE_TEST` are ever eligible for deletion

### When to use

- After infrastructure changes affecting Kafka consumer or Milvus
- When diagnostics show pods healthy but you want to confirm consumer → Milvus path
- After resolving consumer/Milvus incidents (with team approval)

### When NOT to use

- First-time environment setup (collection may not exist)
- During active incidents (adds messages to topic)
- Against production without explicit team agreement
- When you need to validate the FULL ingestion path (use API-based E2E instead, when available)

---

## GitHub Actions Integration

### Workflow Inputs — Read-Only Diagnostics Only (recommended default)

| Input | Value | Purpose |
|-------|-------|---------|
| `run_em_kafka_milvus_diagnostics` | `true` | Enable read-only diagnostics |
| `em_kafka_milvus_collection` | `_emtenant1_sop_en_embeddings` | Collection to check |
| `em_kafka_milvus_since` | _(empty)_ | Time filter for logs |
| `fail_on_em_kafka_milvus_diagnostics_critical` | `false` | Fail workflow on CRITICAL |

These are safe for all environments and do not write any data.

### Workflow Inputs — Partial Smoke Test (DO NOT RUN WITHOUT TEAM APPROVAL)

| Input | Value | Purpose |
|-------|-------|---------|
| `run_kafka_consumer_milvus_smoke_test` | `true` | Enable partial smoke test |
| `kafka_consumer_milvus_smoke_test_confirm` | `I_UNDERSTAND_THIS_CREATES_TEST_INGESTION_DATA` | String confirmation |
| `kafka_consumer_milvus_smoke_test_cleanup` | `false` | Enable cleanup (destructive, optional) |

**Warning:** The partial smoke test writes data to Kafka and (via consumer) to Milvus.
It bypasses the Enterprise Memory API and MinIO. The workflow summary clearly states this.

### Running via GitHub Actions

1. Go to Actions → "All AWS Check Availability Workflow"
2. Click "Run workflow"
3. Select environment
4. **For diagnostics only (safe):** Enable `run_em_kafka_milvus_diagnostics` = true
5. **For partial smoke test (team approval needed):** Enable `run_kafka_consumer_milvus_smoke_test` = true, type confirmation phrase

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
The partial smoke test only validates consumer → Milvus. If the EM API or MinIO is down,
the smoke test will still pass. Use read-only diagnostics to check the full picture, or
implement the API-based E2E test when available.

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

## Version History

| Version | Date | Changes |
|---------|------|---------|
| 2.0.0 | 2026-05 | Recent-window severity, offset-based DLQ, EM log counters, BM25 validation, schema check, partial smoke test (renamed, safety gates corrected) |
| 1.1.0 | 2026-05 | Improved container selection, lag parsing, since support, Windows compat |
| 1.0.0 | 2026-05 | Initial implementation |
