# Milvus Pulsar V2 → V3 Upgrade Runbook

## Overview

This runbook documents the procedure to upgrade Milvus Pulsar from V2 to V3 on our Terraform-managed Helm deployments. The official Milvus guide recommends a full `helm uninstall` + reinstall, but since we manage deployments via Terraform `helm_release`, we perform an in-place upgrade with manual cleanup steps.

## Prerequisites

- `kubectl` access to the target cluster (VPN connected)
- Terraform/OpenTofu pipeline access for the Milvus module
- No active write operations during the migration window

## Procedure

### Step 1: Flush all collection data to object storage

This ensures all in-flight data in Pulsar is persisted to S3 before we remove Pulsar v2.

```bash
# Port-forward the Milvus proxy management API
kubectl -n milvus port-forward deploy/milvus-proxy 9091:9091 &
PID=$!

# Trigger flush for all collections and capture segment IDs
curl 127.0.0.1:9091/api/v1/collections \
  | curl 127.0.0.1:9091/api/v1/persist -d @/dev/stdin \
  | jq '.flush_coll_segIDs' | jq '[.[] | .data[]]' | jq '{segmentIDs: (.)}' \
  > flushing_segments.json

cat flushing_segments.json

# Wait for flush to complete
cat flushing_segments.json | curl -X GET 127.0.0.1:9091/api/v1/persist/state -d @/dev/stdin
# Expected output: {"status":{},"flushed":true}

# Stop port-forward
kill $PID
```

On Windows/PowerShell, use `kubectl port-forward` in a separate terminal and use `Invoke-RestMethod` equivalents.

### Step 2: Run the Milvus Terraform pipeline

Deploy with the Pulsar flag flip:
- `pulsar_enabled = false`
- `pulsarv3_enabled = true`

These are already set in `aws/milvus/tfvars/base.tfvars` (commit 86658ee0). The pipeline will:
- Remove Pulsar v2 pods/services
- Deploy Pulsar v3 chart (zookeeper, bookies, brokers, proxy, recovery, init jobs)
- Restart Milvus components to connect to v3

### Step 3: Delete old Pulsar V2 PVCs

After the pipeline completes and v2 pods are gone, manually delete the stale Pulsar v2 PVCs. Terraform does not manage these — they were created by the Pulsar v2 subchart's StatefulSets.

```bash
# List Pulsar v2 PVCs (verify before deleting!)
kubectl -n milvus get pvc -l app=pulsar,release=milvus

# Delete them
kubectl -n milvus delete pvc -l app=pulsar,release=milvus --wait=false
```

If the labels don't match, identify them by name pattern:
```bash
kubectl -n milvus get pvc | grep -E "pulsar.*(bookie|zookeeper)"
```

### Step 4: Verify

```bash
# All pods should be Running
kubectl -n milvus get pods

# Expected: pulsarv3-* pods running, no pulsar-* (v2) pods
# Expected: milvus-proxy, milvus-mixcoord, milvus-datanode, milvus-querynode all Running

# Verify Milvus is healthy
kubectl -n milvus port-forward deploy/milvus-proxy 9091:9091 &
curl 127.0.0.1:9091/api/v1/health
# Expected: {"status":"ok"}
```

### Step 5: Troubleshooting — Streaming node WAL crash (if flush was incomplete)

If the streaming node crashes with errors about replaying from v2 BookKeeper MessageIDs:

```bash
# Scale down streaming node
kubectl -n milvus scale deploy milvus-streamingnode --replicas=0

# Connect to etcd and delete stale WAL checkpoints
kubectl -n milvus exec -it milvus-etcd-0 -- etcdctl get --prefix "by-dev/meta/streamingnode-meta/wal/" --keys-only
# Count keys, then delete:
kubectl -n milvus exec -it milvus-etcd-0 -- etcdctl del --prefix "by-dev/meta/streamingnode-meta/wal/"

# Scale streaming node back up
kubectl -n milvus scale deploy milvus-streamingnode --replicas=1

# Restart proxy and mixcoord to clear stuck gRPC calls
kubectl -n milvus rollout restart deploy milvus-proxy milvus-mixcoord
```

## Environments

| Cluster | Status | Date |
|---------|--------|------|
| dev01-riai-eks | ✅ Completed (with manual WAL fix) | 2026-07-01 |
| devops18-riai-eks | ✅ Completed | 2026-06-17 |
| demo01-riai-eks | ⏳ Pending | |
| devops19-riai-eks | ⏳ Pending | |
| uat01-riai-eks | ⏳ Pending | |
| sec01-riai-eks | ⏳ Pending | |

## Lessons Learned (dev01)

- **Always flush first** — skipping the flush leaves unflushed WAL data that the streaming node tries to replay from v2 offsets the v3 broker can't resolve
- **Delete v2 PVCs** — leftover PVCs can cause StatefulSet immutable field errors if storage sizes differ between v2 and v3 charts
- **`initialize-cluster-metadata` is NOT needed** — the pulsarv3 chart's `pulsar-init` job handles cluster/tenant/namespace creation automatically
- **No `alterWALState` config needed** — if data is properly flushed, the streaming node starts fresh with v3

## References

- [Official Milvus Pulsar V2→V3 Guide](https://milvus.io/docs/upgrade-pulsar-v3.md)
- Milvus Helm chart: `zilliztech/milvus` v5.0.22
- Pulsar v3 subchart: `apache/pulsar` (bundled in milvus-helm as `pulsarv3`)
