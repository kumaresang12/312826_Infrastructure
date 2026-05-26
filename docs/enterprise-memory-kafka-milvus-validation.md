# Enterprise Memory / Kafka / Milvus Validation — Documentation

## Purpose

Comprehensive validation tooling for the Enterprise Memory → Kafka → Milvus ingestion pipeline.
Provides environment-agnostic, read-only diagnostics plus optional controlled write/E2E testing.

## Scope

| Component | Checks |
|-----------|--------|
| **Kubernetes / EKS** | Context, namespaces, pods, restarts, deployments, services, endpoints, ingress, PVCs, PV→EBS mapping, warning events, resource usage, selected logs |
| **Enterprise Memory** | Pod status, config key presence (no values), consumer logs, error patterns |
| **Kafka** | Broker connectivity, topics, consumer groups, consumer lag, DLQ presence/depth |
| **Milvus Runtime** | Server version, collections, schemas, indexes, load state, entity counts, metrics endpoint (flush/segment/compaction) |
| **Milvus Pulsar** | Topic listing, DML topics, per-topic stats (backlog, subscriptions), Windows-safe filename sanitization |
| **AWS S3** | Bucket discovery, versioning, encryption, public access, lifecycle, replication, Object Lock, logging, tags, CloudWatch metrics |
| **AWS EBS** | PVC→PV→EBS mapping, volume type/size/encryption/state, self-owned snapshots |
| **AWS Backup** | Vaults, plans, protected resources, recovery points |
| **K8s Backup** | VolumeSnapshot CRDs/objects/classes, Velero namespace/resources/schedules |

## Environments Supported

The validation is **environment-agnostic**. Pass `--env` and `--region` for any environment:

| Environment | Type | Notes |
|-------------|------|-------|
| devops18 | sandbox | Primary sandbox target, safe for write testing |
| devops01-17 | devops | Various devops environments |
| prod01 | production | Read-only validation only |
| Any | configurable | All parameters are CLI arguments |

## Scripts & Workflow

### Standalone Workflow

| File | Description |
|------|-------------|
| `.github/workflows/enterprise_memory_kafka_milvus_validation.yml` | Dedicated GitHub Actions workflow (workflow_dispatch) |

The standalone workflow handles AWS OIDC auth, EKS access, IP whitelisting, validation execution, step summary, artifact upload, and cleanup — all independent of `all_aws_check_availability.yml`.

### Scripts

| Script | Mode | Location |
|--------|------|----------|
| `enterprise_memory_kafka_milvus_validation.py` | **Read-only + optional write** | `.github/scripts/enterprise_memory/` |
| `simulated_kafka_milvus_smoke_test.py` | **Simulated infra smoke test** | `.github/scripts/enterprise_memory/` |
| `validation_helpers.py` | **Shared helpers** | `.github/scripts/utilities/` |

> **Single entry point**: `.github/scripts/enterprise_memory/enterprise_memory_kafka_milvus_validation.py`.
> Consolidates read-only (sections A–I) and write/E2E flow.
> Legacy duplicates under `.github/scripts/diagnostics/` have been removed (see below).

### Shared Helper Module

| Module | Location | Purpose |
|--------|----------|---------|
| `validation_helpers.py` | `.github/scripts/utilities/` | Stateless kubectl / AWS CLI wrappers, Kafka broker discovery, topic listing, consumer lag parsing, Milvus in-pod pymilvus inspection, log search, filename sanitisation |

This module is decoupled from `SanityBase` so it can be used by both the cross-component validation and future tooling without requiring the SanityBase reporting model.

---

## Reuse of Existing Validation Tooling

### Which existing scripts are reused

| Existing Script / Module | What Is Reused |
|--------------------------|----------------|
| `utilities/utility.py` | `mask_sensitive_data()` — all config/secret output is masked; no raw secrets, tokens, passwords, API keys or credentials are printed |
| `utilities/k8s_command_helpers.py` | Design patterns for kubectl wrappers (not imported directly — the validation uses lighter stateless wrappers in `validation_helpers.py`) |
| `utilities/k8s_prerequisite_checks.py` | Conceptual reuse of namespace / service / endpoint / deployment / pod health check patterns; not imported directly because `KubernetesPrerequisiteChecks` is tightly coupled to `SanityBase` reporting |
| `kafka/kafka_smoke_test.py` | Kafka broker pod discovery heuristic, kafka-topics.sh / kafka-consumer-groups.sh CLI patterns extracted into `validation_helpers.py` (read-only parts only — no create/produce/consume) |
| `milvus/milvus_sanity.py` | Milvus collection + schema + index + load state inspection patterns; adapted to in-pod pymilvus execution for in-cluster access without mandatory local port-forward |
| `enterprise_memory/enterprise_memory_k8s_prerequisites.py` | Kubernetes prerequisite check patterns (namespace, service, deployment) |
| `enterprise_memory/enterprise_memory_sanity.py` | EM health check patterns |

### What remains new in the EM / Kafka / Milvus validation

The following checks are **unique** to this cross-component validation and do not exist in any existing per-component sanity script:

- Cross-component EM → Kafka → Milvus pipeline correlation
- Kafka consumer lag analysis specific to EM ingestion consumer group
- DLQ topic presence / count / backlog
- Milvus metrics filtering (flush, segment, sealed, growing, compaction, index, load, memory, querynode, datanode, mixcoord)
- Milvus internal Pulsar topic listing / stats
- Windows-safe Pulsar topic filename sanitisation
- S3 bucket discovery from Milvus ConfigMap
- S3 versioning / lifecycle / replication / encryption / public access / Object Lock / logging / tags
- S3 CloudWatch BucketSizeBytes and NumberOfObjects
- PV → EBS volume mapping
- EBS volume details and self-owned snapshot checks
- AWS Backup vault / plan / protected resource / recovery point checks
- Kubernetes VolumeSnapshot CRD and Velero checks
- Dedicated `summary.md`, `summary.json`, and artifact output model
- Combined status model: OK / WARNING / CRITICAL / NOT_CHECKED / NOT_APPLICABLE
- Controlled write / E2E flow with safety gates

### Why this is a dedicated cross-component validation

This is **not** a duplicate of the existing per-component sanity checks:

- Existing scripts (`milvus_sanity.py`, `kafka_smoke_test.py`, `enterprise_memory_sanity.py`) validate **individual components in isolation** with their own SanityBase reporting model.
- This validation checks the **entire EM → Kafka → Milvus pipeline** as a correlated system: broker → topic → consumer → Milvus insert → collection/index state → Pulsar transport → S3 storage → EBS persistence → backup.
- The SanityBase-tied checks cannot be directly reused in a cross-component pipeline without introducing fragile coupling between unrelated reporting models.

### Why `all_aws_check_availability.yml` is not extended

- `all_aws_check_availability.yml` already runs per-component sanity checks (Milvus, Kafka, EM separately).
- Adding cross-component pipeline validation to that workflow would increase its complexity, run time, and blast radius.
- A dedicated workflow keeps the pipeline validation independent and can be run on-demand without affecting the availability monitoring cadence.

### Why write flow is disabled by default

- Default behaviour is **strictly read-only** — no mutations to any resource.
- Write flow requires explicit `--run-write-flow` flag, confirmation phrase (`I_UNDERSTAND_THIS_CREATES_TEST_DATA`), environment allowlist, and test tenant/context/language parameters.
- Direct Kafka produce bypasses the EM API → MinIO upload path; the EM consumer's first step is to download from MinIO, so fabricated messages may fail at download. This is documented as a known limitation.
- Preferred write flow should be API-based (`POST /v1/ingestions`) when proper Keycloak auth and test data are available.

### Removed duplicate scripts

The following legacy/duplicate scripts have been removed from the repository:

| Removed Script | Reason |
|----------------|--------|
| `.github/scripts/diagnostics/em_kafka_milvus_pipeline_diagnostics.py` | Superseded by `.github/scripts/enterprise_memory/enterprise_memory_kafka_milvus_validation.py` (the supported standalone validation script) |
| `.github/scripts/diagnostics/em_kafka_consumer_milvus_smoke_test.py` | Deprecated write test, superseded by the controlled write flow |

Use `.github/scripts/enterprise_memory/enterprise_memory_kafka_milvus_validation.py` for current runbook and workflow references.

---

## Read-Only Validation Flow

### What It Checks

#### A. Kubernetes / EKS
- kubectl context and cluster connectivity
- Namespace existence: enterprise-memory, milvus, kafka
- Pod status, restarts, unhealthy states (CrashLoopBackOff, OOMKilled, etc.)
- Deployments ready/desired
- Services and endpoints
- Ingress resources
- PVCs (bound status)
- PV → EBS volume ID mapping
- Warning events
- Resource usage (if metrics-server available)
- Selected recent logs from EM, Kafka, Milvus components

#### B. Enterprise Memory Config
- ConfigMap/Secret names (no values printed)
- Presence of config key references: MILVUS_URL, KAFKA_BROKERS, INGESTION_TOPIC, DLQ_TOPIC, etc.
- Does NOT print any secret values, tokens, passwords, or API keys

#### C. Kafka / Ingestion Layer
- Kafka broker pod discovery
- Topic existence (ingestion + DLQ)
- Topic description (partitions, replication)
- Consumer group listing
- Consumer group lag per partition
- DLQ depth
- EM consumer pod status and error logs

#### D. Milvus Runtime
- Server version
- Collection listing
- Collection schemas (fields, dimensions)
- Index definitions per index_name
- Load state / loading progress
- Entity counts
- BM25 function mapping presence
- Metrics endpoint (flush, segment, compaction, growing, sealed counts)

#### E. Milvus Internal Pulsar
- pulsar-admin path detection
- Topic listing (public/default)
- DML topic identification
- Per-topic stats with Windows-safe sanitized filenames
- Backlog summary

#### F. AWS S3
- Bucket discovery from Milvus ConfigMap (not hardcoded)
- Versioning, encryption, public access, lifecycle, replication, Object Lock, logging, tags
- CloudWatch BucketSizeBytes and NumberOfObjects

#### G. AWS EBS / Snapshots
- PVC → PV → EBS volume mapping
- Volume type, size, encryption, KMS key, AZ, state
- Self-owned snapshots per volume

#### H. AWS Backup
- Backup vaults, plans, protected resources, recovery points
- Whether Milvus S3 bucket and EBS volumes are visible as protected

#### I. Kubernetes Backup
- VolumeSnapshot CRDs, objects, classes
- Velero namespace, resources, schedules/backups

### How to Run via GitHub Actions (Recommended)

1. Go to **Actions** → **Enterprise Memory / Kafka / Milvus Validation**
2. Click **Run workflow**
3. Select environment (default: `devops18`), adjust options as needed
4. Review: Step Summary (embedded report), Artifacts (full output files)

The workflow automatically handles AWS OIDC authentication, EKS access, IP whitelisting, and cleanup.

### How to Run Locally (devops18 / sandbox)

```bash
# Ensure kubectl context is set to devops18 cluster
aws eks update-kubeconfig --name devops18-riai-eks --region us-east-1

# Run read-only validation (standalone script)
python .github/scripts/enterprise_memory/enterprise_memory_kafka_milvus_validation.py \
    --env devops18 \
    --region us-east-1 \
    --cluster-name devops18-riai-eks
```

### How to Run Locally (Any Environment)

```bash
# Set context
aws eks update-kubeconfig --name <cluster-name> --region <region>

# Run
python .github/scripts/enterprise_memory/enterprise_memory_kafka_milvus_validation.py \
    --env <env-name> \
    --region <region> \
    --cluster-name <cluster-name> \
    --enterprise-memory-namespace enterprise-memory \
    --milvus-namespace milvus \
    --kafka-namespace kafka \
    --kafka-topic document.ingestion.events \
    --kafka-dlq-topic document.ingestion.dlq \
    --kafka-consumer-group enterprise-memory-ingestion-group
```

### Skip Options

```bash
# Skip AWS checks (if no AWS CLI access)
python ... --skip-aws

# Skip Pulsar checks
python ... --skip-pulsar
```

---

## Controlled Write / E2E Validation Flow

### Safety Gates

| Gate | Description |
|------|-------------|
| **Disabled by default** | Dry-run only without `--run-write-flow` |
| **Confirmation required** | Must pass `--confirm "I_UNDERSTAND_THIS_CREATES_TEST_DATA"` |
| **Environment allowlist** | `--env` must be in `--allowed-write-envs` (default: devops18,sandbox) |
| **Test config required** | Must provide `--test-tenant`, `--test-context`, `--test-language` |
| **Unique marker** | Uses `codex_em_milvus_e2e_<timestamp>_<uuid>` prefix |
| **Max 1 document** | Hard cap of 1 test document per run |
| **No deletion** | Does not delete anything; documents leftover test data |

### What the Write Flow Does

1. Get baseline Milvus entity count for target collection
2. Discover Kafka broker pod
3. Produce 1 test message to Kafka ingestion topic
4. Poll for results:
   - EM consumer logs (search for test_id)
   - Kafka consumer lag
   - Milvus entity count change
   - Milvus query by ingestion_id
5. Report results

### Known Limitation

The direct Kafka produce bypasses the EM API → MinIO upload path.
The EM consumer's first step is to download the file from MinIO using `minio_path`.
**A fabricated message without a real MinIO object will fail at the download step.**

Preferred approach: Use the Enterprise Memory API (`POST /v1/ingestions`) when available.
See the API-based E2E design in `docs/runbooks/enterprise-memory-kafka-milvus-diagnostics.md`.

### Write Flow and GitHub Actions UI

Write/E2E tuning inputs are not exposed in the simplified default workflow UI.
Use local CLI execution for controlled write-flow testing in allowed non-production environments.

### How to Run Write Flow Locally (Dry-Run)

```bash
python .github/scripts/enterprise_memory/enterprise_memory_kafka_milvus_validation.py \
    --env devops18 \
    --region us-east-1 \
    --test-tenant test_tenant1 \
    --test-context sop \
    --test-language en
```

(Without `--run-write-flow`, only read-only checks execute.)

### How to Run Write Flow Locally (Actual)

```bash
python .github/scripts/enterprise_memory/enterprise_memory_kafka_milvus_validation.py \
    --env devops18 \
    --region us-east-1 \
    --test-tenant test_tenant1 \
    --test-context sop \
    --test-language en \
    --run-write-flow \
    --confirm "I_UNDERSTAND_THIS_CREATES_TEST_DATA"
```

---

## Required Permissions

| Tool | Permissions Needed |
|------|--------------------|
| kubectl | Read access to pods, services, endpoints, deployments, configmaps, secrets (names only), PVCs, PVs, events, logs, CRDs |
| kubectl exec | Exec into pods (for pymilvus/pulsar-admin/kafka-topics checks) |
| AWS CLI | s3api:Get*, cloudwatch:GetMetricStatistics, ec2:DescribeVolumes, ec2:DescribeSnapshots, backup:List* |
| Python | 3.10+ (for subprocess, json, argparse) |

---

## Output Artifacts

```
reports/em_kafka_milvus_validation/<env>/<timestamp>/
├── summary.md                          # Human-readable report
├── summary.json                        # Machine-readable report
├── raw_outputs.txt                     # Aggregated raw outputs
├── k8s_pods.txt                        # Pod status per namespace
├── k8s_services.txt                    # Services per namespace
├── k8s_endpoints.txt                   # Endpoints per namespace
├── k8s_pvc.txt                         # PVCs per namespace
├── k8s_events.txt                      # Warning events
├── k8s_cluster_info.txt                # Cluster info
├── k8s_deployments_<ns>.txt            # Deployments per namespace
├── k8s_top_<ns>.txt                    # Resource usage per namespace
├── pv_ebs_mapping.txt                  # PV → EBS volume mapping
├── em_configmaps.txt                   # EM ConfigMap names
├── em_secrets_names.txt                # EM Secret names (no values)
├── em_config_keys_found.txt            # Config key presence check
├── kafka_topics.txt                    # Kafka topic list
├── kafka_topic_describe.txt            # Kafka topic details
├── kafka_consumer_groups.txt           # Consumer group list
├── kafka_lag.txt                       # Consumer group lag
├── milvus_collections.json             # Collection details (schema, indexes, counts)
├── milvus_indexes.txt                  # Index summary
├── milvus_metrics_<pod>.txt            # Filtered Milvus metrics
├── pulsar_topics.txt                   # Pulsar topic list
├── pulsar_topic_stats/                 # Per-topic stats (sanitized filenames)
│   └── *.json
├── s3_bucket_checks/                   # S3 bucket configuration
│   ├── versioning.json
│   ├── encryption.json
│   ├── public_access_block.json
│   ├── lifecycle.json
│   ├── replication.json
│   ├── object_lock.json
│   ├── logging.json
│   ├── tags.json
│   ├── policy_status.json
│   ├── cloudwatch_BucketSizeBytes.json
│   └── cloudwatch_NumberOfObjects.json
├── ebs_volume_checks/                  # EBS volume details + snapshots
│   ├── vol-*.json
│   └── vol-*_snapshots.json
├── aws_backup_checks/                  # AWS Backup configuration
│   ├── backup_vaults.json
│   ├── backup_plans.json
│   ├── protected_resources.json
│   └── recovery_points_*.json
├── backup_snapshot_findings.md         # K8s backup mechanism findings
└── logs/                               # Selected pod logs
    └── logs_<ns>_<pod>.txt
```

---

## Status Interpretation

| Status | Meaning | Example |
|--------|---------|---------|
| **OK** | Check passed, no issues | Pods running, PVCs Bound, indexes built, lag=0 |
| **WARNING** | Non-critical issue, needs attention | No backup found, no replication, empty collections, historical restarts |
| **CRITICAL** | Active problem requiring immediate action | Pods crashing, services unavailable, high lag, PVCs not Bound |
| **NOT_CHECKED** | Check could not be performed | pymilvus unavailable, AWS permissions missing |
| **NOT_APPLICABLE** | Check not relevant for this environment | No Pulsar in Milvus config |

### Status Rules

**CRITICAL**:
- Cannot connect to cluster
- Enterprise Memory pods unavailable
- Milvus service/collections unavailable
- Kafka consumer not running
- Critical PVC not Bound
- Consumer lag > 100

**WARNING**:
- No backup mechanism found (VolumeSnapshot, Velero, AWS Backup)
- No S3 replication
- No Object Lock
- No EBS snapshots
- AWS Backup does not protect Milvus resources
- High Kafka/Pulsar backlog
- Heavy Flush activity
- Empty loaded project collections
- Index pending rows > 0
- Growing segment pressure
- High pod restarts (> 5)

**OK**:
- Pods running
- Services/endpoints present
- PVCs Bound
- Indexes fully built
- Collections loaded
- No backlog
- S3 encryption/versioning enabled

---

## What Was Confirmed in demo01 Investigation

| Finding | Status |
|---------|--------|
| Milvus pods, services, endpoints, PVCs healthy | ✅ Confirmed |
| Milvus runtime version 2.6.11 | ✅ Confirmed |
| 12 collections found, all loaded | ✅ Confirmed |
| Dense index: HNSW, metric IP, dim 1024 | ✅ Confirmed |
| Sparse index: SPARSE_INVERTED_INDEX, metric BM25 | ✅ Confirmed |
| Index build complete: indexed_rows = total_rows | ✅ Confirmed |
| Largest collection ~29,673 entities | ✅ Confirmed |
| S3 bucket versioning enabled | ✅ Confirmed |
| S3 encryption enabled | ✅ Confirmed |
| Public access blocked | ✅ Confirmed |
| S3 ~81.4 GB, ~163k objects | ✅ Confirmed |
| EBS gp3 volumes for etcd/Pulsar | ✅ Confirmed |

## What Still Needs Confirmation

| Item | Status |
|------|--------|
| devops18 Milvus deployment health | 🔲 Needs validation run |
| devops18 Enterprise Memory + Kafka integration | 🔲 Needs validation run |
| API-based E2E write test (POST /v1/ingestions) | 🔲 Not implemented (requires Keycloak auth) |
| Restore runbook for Milvus | 🔲 Does not exist |
| Cross-account backup strategy | 🔲 Needs SRE/DevOps confirmation |

## Known Gaps

1. **No complete backup/restore strategy found in repo** — No Milvus Backup tool config, no etcd snapshot CronJob, no Pulsar backup job, no restore runbook
2. **No visible AWS Backup protection for Milvus S3/EBS** — Demo01 showed EFS-only protected resources
3. **No Kubernetes VolumeSnapshot/Velero** — CRDs not installed in demo01
4. **Real restore test still required** — Must be done in sandbox/devops environment
5. **Manual flush optimization** — Thousands of flush calls observed in demo01; requires performance testing
6. **Cross-account/external backup** — Must be confirmed with SRE/DevOps
7. **API-based E2E test** — Requires Keycloak backend client credentials, tenant config in DB, MinIO access

---

## Simulated Kafka + Milvus Smoke Test Without Enterprise Memory

### Why This Mode Exists

In environments where Enterprise Memory is **not deployed** (e.g., devops18 before EM onboarding), the standard EM/Kafka/Milvus validation correctly returns CRITICAL because it cannot find the `enterprise-memory` namespace, pods, services, or config.

However, it is still valuable to verify that the **Kafka and Milvus infrastructure** is operational and ready to receive an EM deployment. The simulated smoke test validates exactly this — infrastructure readiness — without requiring Enterprise Memory.

### What It Validates

| Check | Description |
|-------|-------------|
| **Cluster connectivity** | kubectl context and cluster-info |
| **Kafka broker discovery** | Finds broker pod in `kafka` namespace |
| **Kafka topic create** | Creates a temporary topic with short retention |
| **Kafka produce** | Produces 1 deterministic JSON message |
| **Kafka consume** | Consumes and verifies the message |
| **Milvus connection** | Connects via port-forward using pymilvus |
| **Milvus collection create** | Creates a temporary collection (dim=1024 by default, extended schema) |
| **Milvus vector insert** | Inserts N deterministic vectors (default 10, configurable up to 1000) |
| **Flush / load / wait** | Explicit flush, index create, load, entity visibility wait |
| **Query-by-id check** | Verifies inserted record via primary key and metadata filter |
| **Vector search quality** | Searches 3 representative vectors, checks self-recall in top-K |
| **Combined flow** | Kafka consumed message used as Milvus record payload |
| **Cleanup** | Deletes temp topic + drops temp collection |

### What It Does NOT Validate

- Real Enterprise Memory API (`POST /v1/ingestions`)
- Real EM ingestion contract, tenant routing, Keycloak auth
- Real EM Kafka topics (`document.ingestion.events`, `document.ingestion.dlq`)
- Real EM consumer group (`enterprise-memory-ingestion-group`)
- Real embedding generation
- Real EM write to Milvus collections
- MinIO upload/download path
- Application-level retrieval/memory flow

### How to Run from the Existing Workflow

1. Go to **Actions** → **Enterprise Memory / Kafka / Milvus Validation**
2. Click **Run workflow**
3. Set `validation_mode` = **simulated-kafka-milvus-smoke-test**
4. Set `environment` = target environment (e.g., `devops18`)
5. Choose `test_size` (`small`, `medium`, `large`, or `stress`)
6. Optional: enable `enable_noisy_search` and/or `enable_grouped_search`
7. For `stress`, you must set `allow_stress=true`
8. Leave other inputs at defaults
6. The workflow will:
   - Validate the environment exists
   - Authenticate to AWS and EKS
   - Install pymilvus
   - Run `simulated_kafka_milvus_smoke_test.py` with `--run-simulated-flow` and confirmation
   - Upload artifacts and generate step summary

> When `validation_mode` = `em-read-only-validation` (default), the workflow runs the standard EM/Kafka/Milvus validation exactly as before.

### Workflow UI inputs (simulated mode)

The workflow keeps normal `workflow_dispatch` inputs intentionally simple:

- `environment`
- `validation_mode`
- `test_size`
- `enable_noisy_search`
- `enable_grouped_search`
- `allow_stress`
- `fail_on_critical`

Low-level tuning values (`vector_dim`, `vector_count`, `query_count`, `search_top_k`, `noise_level`, `group_count`, `group_names`, `group_spread`) are **not** exposed in the default workflow UI.
Use advanced local CLI execution when you need explicit overrides.

### How to Run Locally

```bash
# Set kubectl context
aws eks update-kubeconfig --name devops18-riai-eks --region us-east-1

# Install pymilvus
pip install pymilvus

# Run simulated smoke test
python .github/scripts/enterprise_memory/simulated_kafka_milvus_smoke_test.py \
    --env devops18 \
    --region us-east-1 \
    --run-simulated-flow \
    --confirm "I_UNDERSTAND_THIS_CREATES_TEST_DATA"
```

### Required Confirmation String

The script requires an explicit confirmation phrase to prevent accidental execution:

```
--confirm "I_UNDERSTAND_THIS_CREATES_TEST_DATA"
```

Without `--run-simulated-flow` and `--confirm`, the script prints a dry-run message and exits with code 2.

### Temporary Resources Created

| Resource | Name Pattern | Cleanup |
|----------|-------------|---------|
| Kafka topic | `em-simulated-smoke-test-<YYYYMMDDHHMMSS>` | Deleted in `finally` block. Even if cleanup fails, topic expires after 10 minutes (retention.ms=600000). |
| Milvus collection | `em_simulated_smoke_test_<YYYYMMDDHHMMSS>` | Dropped in `finally` block. |

### Extended Simulated Vector Search Check

Since v2.0.0, the simulated smoke test supports multi-vector insert and search quality checks.
Since v2.1.0 it adds proper presets with `query_count`, a `stress` tier, aggregate metrics, and
separate artifact files for search quality and performance.

**What changed (v2.1.0):**

- Presets now include `query_count` and a new `stress` tier (10,000 vectors).
- `--query-count` CLI parameter lets you override the preset default (0 = use preset) for advanced local runs.
- `--allow-stress` safety gate is required to run `stress` mode.
- Query selection uses evenly-spaced indices instead of first/middle/last.
- Aggregate metrics: `top1_match_rate`, `topK_hit_rate`, `average_expected_rank`,
  `min/avg/p50/p95/p99/max_search_latency_ms`.
- Performance metrics: `insert_vectors_per_second`, `estimated_search_qps`, all in ms.
- Two new artifact files: `milvus_search_quality_results.json`, `milvus_performance_metrics.json`.
- Updated Step Summary with rates and percentile latencies.

**Advanced CLI parameters (local/advanced usage):**

| Parameter | Default | Description |
|-----------|---------|-------------|
| `--vector-dim` | 1024 | Vector dimension |
| `--vector-count` | 10 | Number of vectors to insert |
| `--search-top-k` | 5 | Top-K for search queries |
| `--query-count` | 0 | Number of search queries (0 = use preset default) |
| `--vector-mode` | deterministic | `deterministic` (LCG-based, reproducible) or `random` |
| `--test-size` | (none) | Preset: `small`, `medium`, `large`, `stress` |
| `--keep-on-failure` | false | Keep temp resources on failure for debugging |
| `--allow-stress` | false | Required to use `stress` preset |

These advanced flags are for local/CLI tuning. In GitHub Actions, the default UI path is selecting `test_size`.

### Simulated Vector Search Test Sizes

| Preset | vector_dim | vector_count | query_count | search_top_k |
|--------|------------|-------------|-------------|-------------|
| small | 1024 | 10 | 3 | 5 |
| medium | 1024 | 100 | 10 | 10 |
| large | 1024 | 1000 | 20 | 10 |
| stress | 1024 | 10,000 | 50 | 10 |

> **Stress mode** creates 10,000 simulated vectors and requires `--allow-stress`.
> It should only be used for targeted capacity testing in non-production environments.

### Workflow UI vs resolved preset values in reports

Reports (`summary.md`, `summary.json`, CSV, XLSX) include a section named **Resolved preset configuration**.
This section shows `test_size` and the resolved values for `vector_dim`, `vector_count`, `query_count`, and `search_top_k`.

Important interpretation:

- `vector_count` in the report is the value resolved from `test_size`.
- It is **not** a separate workflow UI selection in the default path.

**Example: small (default)**

```bash
python .github/scripts/enterprise_memory/simulated_kafka_milvus_smoke_test.py \
    --env devops18 --region us-east-1 \
    --test-size small \
    --run-simulated-flow \
    --confirm "I_UNDERSTAND_THIS_CREATES_TEST_DATA"
```

**Example: medium (100 vectors, 10 queries)**

```bash
python .github/scripts/enterprise_memory/simulated_kafka_milvus_smoke_test.py \
    --env devops18 --region us-east-1 \
    --test-size medium \
    --run-simulated-flow \
    --confirm "I_UNDERSTAND_THIS_CREATES_TEST_DATA"
```

**Example: large (1,000 vectors, 20 queries)**

```bash
python .github/scripts/enterprise_memory/simulated_kafka_milvus_smoke_test.py \
    --env devops18 --region us-east-1 \
    --test-size large \
    --run-simulated-flow \
    --confirm "I_UNDERSTAND_THIS_CREATES_TEST_DATA"
```

**Example: stress (10,000 vectors, 50 queries)**

```bash
python .github/scripts/enterprise_memory/simulated_kafka_milvus_smoke_test.py \
    --env devops18 --region us-east-1 \
    --test-size stress --allow-stress \
    --run-simulated-flow \
    --confirm "I_UNDERSTAND_THIS_CREATES_TEST_DATA"
```

### How We Measure Simulated Search Quality

The search quality check runs `query_count` evenly-spaced queries against the inserted vectors.
Each query searches for its own vector (self-recall) and reports:

- **top1_match** — is the nearest neighbor the exact vector we queried with?
- **topK_hit** — is the queried vector found anywhere in the top-K results?
- **expected_rank** — 0-based rank of the queried vector in the result set (-1 = not found)
- **search_latency_ms** — wall-clock time for that single search call

Aggregated across all queries:

| Metric | Description |
|--------|-------------|
| `top1_match_rate` | Fraction of queries where top-1 result is the exact query vector |
| `topK_hit_rate` | Fraction of queries where the query vector appears in top-K |
| `average_expected_rank` | Mean rank of the query vector across all queries (0 = perfect) |
| `min/avg/p50/p95/p99/max_search_latency_ms` | Latency distribution of search queries |
| `insert_vectors_per_second` | Throughput during the insert phase |
| `estimated_search_qps` | Queries per second during the search phase |

**Classification:**

| Result | Condition |
|--------|----------|
| **PASS** | `topK_hit_rate == 100%` and `zero_result_queries == 0` and `top1_match_rate >= 90%` |
| **WARNING** | `topK_hit_rate == 100%` but `top1_match_rate < 90%` |
| **FAIL** | `topK_hit_rate < 100%` or any zero-result queries |

**Correct wording:**

- This validates simulated Kafka and Milvus infrastructure readiness.
- This makes the Milvus search smoke test closer to real vector dimensions.
- Real Enterprise Memory E2E validation still requires the approved EM ingestion path.

### Safety Limitations

| Safeguard | Detail |
|-----------|--------|
| Explicit opt-in | `--run-simulated-flow` required |
| Confirmation | `--confirm "I_UNDERSTAND_THIS_CREATES_TEST_DATA"` required |
| Environment allowlist | Only sandbox/devops environments by default |
| Naming | Unique timestamp-based names, clearly identifiable as test |
| No existing resources touched | Only creates/deletes its own temp resources |
| No K8s mutations | No apply/delete/patch/scale/restart |
| No secrets | No secret values printed |
| Cleanup | `try/finally` block ensures cleanup even on failure |
| Short retention | Kafka topic retention = 10 minutes as backstop |

### How to explain the simulated Kafka + Milvus smoke test

Use this simple explanation:

1. The script creates a **temporary Kafka topic**.
2. It produces one deterministic test message.
3. It consumes the same message back and verifies the `test_id`.
4. It starts port-forward to the existing Milvus service.
5. It creates a **temporary Milvus collection**.
6. It inserts one deterministic dummy vector.
7. It searches the vector back and checks that at least one result exists.
8. It cleans up by deleting the temporary topic and dropping the temporary collection.

### What PASS means (simulated mode)

PASS means the **infrastructure path** works in the target environment:

- Kafka broker reachable and CLI operations work
- Kafka temporary topic create/produce/consume works
- Milvus service reachable
- Milvus temporary collection create/insert/search works
- Cleanup of temporary resources succeeded

### What PASS does NOT mean

PASS in simulated mode does **not** validate real Enterprise Memory ingestion:

- Not real EM API ingestion
- Not real EM payload/contract validation
- Not real EM Kafka topics/consumer groups/lag/DLQ behavior
- Not real embedding generation and EM write path
- Not MinIO upload/download path
- Not application retrieval/memory flow

### Why earlier failures were likely smoke-test logic issues

Earlier failures (Kafka readback miss, Milvus search=0) happened during technical verification steps and were fixed by making the smoke test more robust:

- Added retries and readiness checks
- Added topic/readback and offset diagnostics for Kafka
- Added flush/load/entity visibility/query-by-id checks for Milvus

These should be treated as **simulated test readiness/readback issues** unless the same behavior is reproduced after all robustness checks and diagnostics.

### How this differs from real Enterprise Memory E2E validation

Simulated mode checks platform connectivity/readiness only.

Real E2E validation requires Enterprise Memory components and approved ingestion path:

- EM namespace/workloads/services/config
- Real EM ingestion topic + consumer group
- EM processing path (including embedding generation)
- EM write into real target Milvus collections

### Mentor summary

We verified infrastructure readiness in devops18. The simulated smoke test creates a temporary Kafka topic, produces and consumes a test message, then creates a temporary Milvus collection, inserts one dummy vector and searches it back. This now passes. The earlier failures were in the smoke-test verification logic, not confirmed Milvus or Enterprise Memory failures. However, this is still only an infrastructure smoke test and does not validate the real Enterprise Memory ingestion flow.

### Troubleshooting: previous failures

#### Kafka consume failed (test_id not found)

Possible causes in simulated mode:

- Topic/leader not fully ready right after creation
- Message produced but consumer readback timing was too early
- Consumer command parameters were too strict/short for environment timing

What was improved in the smoke test:

- Topic readiness checks (partition + leader assignment)
- Offset checks after produce
- Consumer retries with delay and raw stdout/stderr diagnostics
- More explicit readback verification details in failure output

Interpretation guidance:

Classify this as a simulated readback/readiness issue unless it still fails after retries + diagnostics.

#### Milvus search returned 0 results

Possible causes in simulated mode:

- Insert visibility delay after write
- Collection not fully loaded at search time
- Search settings not aligned with collection/index metadata

What was improved in the smoke test:

- Explicit insert primary key validation
- Explicit flush + load before search
- Wait/retry for entity visibility (`num_entities`/row count)
- Query-by-id check before vector search
- Better diagnostics (PK, entity counts, load state, search params, result counts)

Interpretation guidance:

- If query-by-id passes but vector search is empty: likely search/index/load tuning issue
- If query-by-id also fails: likely insert visibility/flush/load readiness issue

### Next steps

1. Run full **read-only** Enterprise Memory / Kafka / Milvus validation in devops18.
2. Check real EM footprint:
    - namespaces, workloads, config references
    - real EM topics, consumer groups, lag, DLQ
3. Check real Milvus runtime state:
    - collections, schemas, indexes, load state
    - metrics indicators (flush/segment/growing/sealed/compaction)
4. Plan controlled real E2E validation via EM API or approved ingestion path.
5. Keep write/E2E mode disabled by default and sandbox-only when enabled.

### Exit Codes

| Code | Meaning |
|------|---------|
| 0 | PASS — all checks passed, cleanup succeeded |
| 1 | WARNING — checks passed but cleanup had issues |
| 2 | FAIL — one or more checks failed |

### Script Location

| File | Path |
|------|------|
| Smoke test script | `.github/scripts/enterprise_memory/simulated_kafka_milvus_smoke_test.py` |
| Excel/CSV generator | `.github/scripts/enterprise_memory/excel_report_generator.py` |
| Workflow | `.github/workflows/enterprise_memory_kafka_milvus_validation.yml` (shared) |
| Shared helpers | `.github/scripts/utilities/validation_helpers.py` |

---

## Result Artifacts and Excel Comparison

### Artifact output directory

All artifacts are written to:

```
reports/em_kafka_milvus_validation/<env>/<timestamp>/simulated-kafka-milvus/
```

### Artifact inventory

| File | Format | Description |
|------|--------|-------------|
| `summary.md` | Markdown | Full human-readable report |
| `summary.json` | JSON | Machine-readable report (all metrics, steps, config) |
| `step_summary_snippet.md` | Markdown | Compact table for GitHub Step Summary |
| `milvus_search_quality_results.json` | JSON | Per-query exact search results |
| `milvus_noisy_search_results.json` | JSON | Per-query noisy search results |
| `milvus_grouped_search_results.json` | JSON | Per-query grouped search results |
| `milvus_performance_metrics.json` | JSON | Performance + aggregate metrics |
| `run_summary.csv` | CSV | Key-value run summary |
| `performance.csv` | CSV | Performance timings |
| `exact_search.csv` | CSV | Exact search quality metrics |
| `noisy_search.csv` | CSV | Noisy search quality metrics (if enabled) |
| `grouped_search.csv` | CSV | Grouped search quality metrics (if enabled) |
| `per_query_results.csv` | CSV | Per-query search results |
| `steps.csv` | CSV | All step results |
| `smoke_test_report.xlsx` | Excel | Multi-sheet workbook combining all sections |

### Excel workbook sheets

| Sheet | Content |
|-------|---------|
| **Run Summary** | Key-value configuration and overall results |
| **Performance** | Operation timings, insert throughput, search QPS |
| **Exact Search Quality** | Aggregate exact self-search metrics |
| **Noisy Search Quality** | Aggregate noisy-vector search metrics (if enabled) |
| **Grouped Search Quality** | Aggregate grouped consistency metrics (if enabled) |
| **Per-Query Results** | Individual query-level search results |
| **Steps** | All test step outcomes |
| **Comparison** | Side-by-side current vs. previous run (if found) |

### Historical comparison

When a previous `summary.json` exists in the same environment's report tree, the
Excel generator automatically creates a **Comparison** sheet showing:

- Current vs. previous values for all key metrics
- Delta (numeric difference)
- Trend indicator (**BETTER** / **WORSE** / **=**)
- Colour coding: green for improvements, red for regressions

The comparison scans for prior runs in `reports/em_kafka_milvus_validation/<env>/`.

### Excel formatting

- Frozen header rows with bold white-on-blue headers
- Auto-filter on every data sheet
- Auto column width (capped at 55 characters)
- Status cells coloured: green (PASS), yellow (WARNING), red (FAIL)
- Latency distribution bar chart on the Performance sheet

### Standalone Excel generation

The Excel/CSV generator can also be run independently:

```bash
python .github/scripts/enterprise_memory/excel_report_generator.py \
    --summary-json reports/.../summary.json \
    --per-query-json reports/.../milvus_search_quality_results.json \
    --output-dir ./output
```

---

## Version History

| Version | Date | Changes |
|---------|------|---------|
| 5.3.0 | 2026-05-15 | Improved simulated workflow UX and reporting clarity: workflow_dispatch UI now keeps only high-level inputs (`environment`, `validation_mode`, `test_size`, `enable_noisy_search`, `enable_grouped_search`, `allow_stress`, `fail_on_critical`). Low-level tuning inputs are no longer exposed in default workflow UI. Reports now present preset-derived sizing values under **Resolved preset configuration** in `summary.md`, `summary.json`, CSV, and XLSX outputs. Added explicit documentation for workflow UI inputs vs resolved preset values, and clarified that advanced overrides remain CLI/local usage. |
| 5.2.0 | 2026-05-15 | Added Excel/XLSX and CSV structured reporting (v2.2.0): new `excel_report_generator.py` module producing 7 CSV files + multi-sheet XLSX workbook (Run Summary, Performance, Exact/Noisy/Grouped Search Quality, Per-Query Results, Steps), frozen headers, auto-filters, auto-width, status colouring, latency bar chart. Historical comparison sheet auto-generated when prior `summary.json` found. Workflow simplified: removed low-level inputs (`vector_dim`, `vector_count`, `search_top_k`, `query_count`), added `enable_noisy_search` and `enable_grouped_search` toggles. Added `openpyxl>=3.1` to pip install. XLSX/CSV artifacts included in upload. Documentation updated with artifact inventory, Excel sheet descriptions, comparison methodology. |
| 5.1.0 | 2026-05-14 | Extended simulated smoke test v2.1.0: updated presets (small/medium/large/stress with query_count), --query-count CLI param, --allow-stress safety gate for stress mode (10k vectors), evenly-spaced query selection, aggregate search-quality metrics (top1_match_rate, topK_hit_rate, average_expected_rank, p50/p95/p99 latencies), performance metrics (insert_vectors_per_second, estimated_search_qps, all in ms), new artifact files (milvus_search_quality_results.json, milvus_performance_metrics.json), updated Step Summary, workflow inputs (query_count, allow_stress), documentation (preset table, search quality methodology, classification). |
| 5.0.0 | 2026-05-13 | Extended simulated smoke test: multi-vector insert (10/100/1000), dim=1024, explicit schema (id/vector/test_id/record_index/marker), flush/load/entity-wait, query-by-id+metadata check, vector search quality (3 queries, self-recall), performance timings, --test-size presets, --keep-on-failure, new workflow inputs (vector_dim/vector_count/search_top_k/test_size). Script version bumped to 2.0.0. |
| 4.2.0 | 2026-05-13 | Added plain-language explanation sections for simulated mode: what PASS means/does not mean, mentor summary, troubleshooting of previous Kafka/Milvus simulated failures, and next validation steps. Added clarifying comments in simulated smoke test code that it validates infrastructure only using temporary resources with cleanup. |
| 4.1.0 | 2026-05-13 | Added simulated Kafka + Milvus smoke test mode. New script `simulated_kafka_milvus_smoke_test.py`. Extended existing workflow with `validation_mode` input (choice: `em-read-only-validation` / `simulated-kafka-milvus-smoke-test`). Default mode unchanged. Documentation updated. |
| 4.0.0 | 2026-05-11 | Refactored to reuse existing repository tooling. Created `utilities/validation_helpers.py` with shared Kafka/Milvus/kubectl helpers. Removed inline `mask_sensitive_data` fallback — now imports from `utilities/utility.py`. Removed legacy duplicate scripts from `.github/scripts/diagnostics/`. Added "Reuse of Existing Validation Tooling" documentation section. Functions renamed to match spec (`run_kubernetes_checks`, `run_kafka_checks`, etc.). |
| 3.1.0 | 2026-05-12 | Refactored into standalone script at `.github/scripts/enterprise_memory/` and dedicated workflow at `.github/workflows/enterprise_memory_kafka_milvus_validation.yml`. Consolidated read-only + write flow into single entry point. Independent of `all_aws_check_availability.yml`. |
| 3.0.0 | 2026-05-11 | Full validation script: environment-agnostic, AWS S3/EBS/Backup, Pulsar, VolumeSnapshot/Velero, PV→EBS mapping, metrics endpoint, status logic (OK/WARNING/CRITICAL/NOT_CHECKED/NOT_APPLICABLE). Separate write flow script. Updated documentation. |
| 2.1.0 | 2026-05-07 | Removed partial smoke test from workflow. Added API-based E2E design. |
| 2.0.0 | 2026-05 | Recent-window severity, offset-based DLQ, EM log counters, BM25 validation. |
| 1.0.0 | 2026-05 | Initial implementation. |
