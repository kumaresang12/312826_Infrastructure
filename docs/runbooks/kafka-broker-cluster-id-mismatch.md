# Kafka Broker Recovery — Cluster ID Mismatch

## Root Cause

The Kafka CR (Custom Resource) was deleted and recreated, which caused Strimzi to generate a **new cluster ID**.
The existing PVCs (PersistentVolumeClaims) still held data formatted with the **old cluster ID**.
Kafka's `StorageTool` refuses to start when these do not match, resulting in `CrashLoopBackOff`.

CR: Custom Resource — the Kubernetes object that defines the Kafka cluster configuration, managed by the Strimzi operator
PVC: PersistentVolumeClaims — Kubernetes reservations for persistent disk storage, backed by EBS volumes in AWS

**Error observed in pod logs:**

```
Exception in thread "main" java.lang.RuntimeException: Invalid cluster.id in:
/var/lib/kafka/data/kafka-log0/meta.properties.
Expected OFzbshMVQ6SRk8WKpKDU7A, but read Bw17NQF0SxS8uj9bqi6AyA
```

---

## Symptoms

| Indicator | Detail |
|---|---|
| Pod status | `CrashLoopBackOff` on all brokers |
| Restart count | 600+ over 2+ days |
| Exit code | `1` |
| Event warning | `MountVolume.SetUp failed: secret "dynatrace-bootstrapper-config" not found` (secondary, non-blocking) |

---

## Recovery Steps

### 1. Identify the problem

```bash
kubectl get pods -n kafka -l strimzi.io/component-type=kafka -o wide
kubectl describe pod kafka-cluster-kafka-brokers-0 -n kafka
kubectl logs kafka-cluster-kafka-brokers-0 -n kafka --previous --tail=100
```

### 2. Confirm no cluster ID is recoverable from Strimzi resources

```bash
kubectl get secrets -n kafka
kubectl get kafka kafka-cluster -n kafka -o jsonpath='{.status.clusterId}'
kubectl get configmaps -n kafka
```

> If `status.clusterId` is empty, ID restoration is not possible — proceed with PVC deletion.

### 3. Delete the stale PVCs

```bash
kubectl delete pvc data-kafka-cluster-kafka-brokers-0 data-kafka-cluster-kafka-brokers-1 -n kafka
```

### 4. Force delete pods to release the `kubernetes.io/pvc-protection` finalizer (if PVCs stuck in `Terminating`)

```bash
kubectl delete pod kafka-cluster-kafka-brokers-0 kafka-cluster-kafka-brokers-1 -n kafka --force --grace-period=0
```

### 5. Remove PVC finalizers if still stuck

```bash
kubectl patch pvc data-kafka-cluster-kafka-brokers-0 -n kafka -p '{"metadata":{"finalizers":[]}}' --type=merge
kubectl patch pvc data-kafka-cluster-kafka-brokers-1 -n kafka -p '{"metadata":{"finalizers":[]}}' --type=merge
```

### 6. Watch recovery

```bash
kubectl get pods -n kafka -w
```

Expected pod progression: `Pending` → `Init:0/1` → `PodInitializing` → `Running` → `1/1 Ready`

Total recovery time: approximately **3–5 minutes** after PVCs are released.

---

## Notes

- **Data loss:** Deleting PVCs removes all topic data stored on the brokers. This is acceptable when both brokers are already down (data is inaccessible regardless) and the environment is non-production.
- **Prevention:** Avoid deleting and recreating the Kafka CR while PVCs are retained. If a CR recreation is needed, delete the PVCs first so Strimzi provisions fresh storage with a consistent cluster ID from the start.
