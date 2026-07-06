---
post_title: "Milvus Pulsar Broker OOMKilled Runbook"
author1: "RI.AI SRE DevOps Team"
post_slug: "milvus-pulsar-broker-oom"
post_date: "2026-04-01"
summary: "Manual procedure to diagnose and fix OOMKilled Pulsar broker pods in the Milvus deployment."
---

## Purpose

Emergency manual procedure to fix Pulsar broker pods that are
OOMKilled due to a mismatch between JVM memory settings and
container memory limits. The Milvus Helm chart ships with JVM
defaults (`PULSAR_MEM`) sized for large deployments, but the
Terraform tfvars may set container limits too low to accommodate
them.

## Prerequisites

- `kubectl` configured with access to the target EKS cluster
- Permissions to edit StatefulSets in the `milvus` namespace
- Confirm which cluster you are targeting:
  ```powershell
  kubectl config current-context
  ```

## Symptoms

- `milvus-pulsar-broker-0` pod in CrashLoopBackOff with high
  restart count
- `kubectl describe pod` shows `Last State: Terminated`,
  `Reason: OOMKilled`, `Exit Code: 137`
- Milvus operations (vector inserts, searches) failing

## Root Cause

The Pulsar broker is a Java process. Its JVM heap and direct
memory settings (`PULSAR_MEM`) may exceed the Kubernetes
container memory limit. The JVM tries to allocate more memory
than the container allows, and the kernel kills it immediately.

Example mismatch:
- Container limit: 1Gi
- JVM heap: `-Xms4096m -Xmx4096m` (4Gi)
- JVM direct memory: `-XX:MaxDirectMemorySize=8192m` (8Gi)

The JVM cannot fit inside the container. It gets OOMKilled on
every startup attempt.

## Procedure

### Step 1 — Confirm the OOMKill

```powershell
kubectl get pods -n milvus | Select-String pulsar-broker
```

```powershell
kubectl describe pod milvus-pulsar-broker-0 -n milvus
```

Look for:
- `Restart Count` — high number indicates repeated crashes
- `Last State: Terminated`, `Reason: OOMKilled`, `Exit Code: 137`

### Step 2 — Check current container resource limits

```powershell
kubectl get statefulset milvus-pulsar-broker -n milvus -o jsonpath='{.spec.template.spec.containers[0].resources}'
```

Record the current `limits.memory` and `requests.memory`.

### Step 3 — Check JVM memory settings

```powershell
kubectl exec milvus-pulsar-broker-0 -n milvus -- env | Select-String "PULSAR_MEM|JAVA|HEAP"
```

Compare the `-Xmx` value (max heap) with the container memory
limit. If `-Xmx` is greater than or equal to the container
limit, the OOM is guaranteed.

### Step 4 — Increase the container memory limit

> **IMPORTANT:** Do not reduce the JVM memory settings unless
> you are familiar with Pulsar internals. Pulsar brokers use
> direct memory heavily for message caching and IO buffers.
> Reducing JVM memory can cause silent data issues under load.
> The safer fix is to increase the container limit to match
> the JVM.

Edit the StatefulSet:

```powershell
kubectl edit statefulset milvus-pulsar-broker -n milvus
```

Find the `resources` section under the broker container and
change it to:

```yaml
resources:
  limits:
    cpu: "1"
    memory: 6Gi
  requests:
    cpu: "250m"
    memory: 4Gi
```

Save and exit. Kubernetes will perform a rolling restart of
the broker pod with the new limits.

### Step 5 — Confirm the pod starts successfully

```powershell
kubectl get pods -n milvus | Select-String pulsar-broker
```

Wait for the pod to show `Running` with `1/1` ready and
`Restart Count: 0`. This may take 1-2 minutes as the broker
initializes and connects to ZooKeeper and BookKeeper.

### Step 6 — Verify broker health

```powershell
kubectl logs milvus-pulsar-broker-0 -n milvus --tail=20
```

Look for log lines indicating the broker has started
successfully, such as `PulsarService started` or similar.
No `OutOfMemoryError` should appear.

## Expected Outcome

- The broker pod starts and stays running without OOMKills
- Restart count stays at 0
- Milvus operations (vector inserts, searches) resume normally
- The pod will use approximately 4-5Gi of memory at steady
  state, well within the 6Gi limit

## Rollback

If the increased memory causes node resource pressure:

```powershell
kubectl edit statefulset milvus-pulsar-broker -n milvus
```

Restore the original values:

```yaml
resources:
  limits:
    cpu: "250m"
    memory: 1Gi
  requests:
    cpu: "50m"
    memory: 512Mi
```

Note: this will return the pod to OOMKilling. Only roll back
if the larger pod is causing other workloads to be evicted.

## Notes

- Manual `kubectl edit` changes are temporary. The next
  `tofu apply` on the Milvus module resets the StatefulSet
  to whatever is in tfvars.
- The JVM settings come from the Milvus Helm chart defaults
  (`PULSAR_MEM`). If the chart is upgraded, verify the JVM
  settings still fit within the container limits.
- Monitor the pod after fixing:
  `kubectl get pods -n milvus | Select-String pulsar-broker`
- If the pod still OOMs at 6Gi, the JVM settings may have
  changed in a chart upgrade. Re-check Step 3.
