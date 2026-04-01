---
post_title: "NGINX Ingress Manual Scaling Runbook"
author1: "RI.AI SRE DevOps Team"
post_slug: "nginx-ingress-manual-scaling"
post_date: "2026-04-01"
summary: "Manual procedure to scale and resize the NGINX Ingress Controller in EKS before Terraform applies the permanent fix."
---

## Purpose

Emergency manual procedure to scale the NGINX Ingress Controller
replicas and increase resource limits when pods are OOMKilled.
These changes are temporary and will be overwritten on the next
Terraform apply. Use this to stabilize the environment while
the permanent Terraform fix is prepared.

## Prerequisites

- `kubectl` configured with access to the target EKS cluster
- Permissions to modify deployments in the `ingress-nginx` namespace
- Confirm which cluster you are targeting:
  ```powershell
  kubectl config current-context
  ```

## Symptoms

- NGINX Ingress Controller pods restarting frequently (OOMKilled)
- `kubectl describe pod -n ingress-nginx <pod>` shows
  `Last State: Terminated - Reason: OOMKilled`
- 502/504 errors on `/api/*` routes

## Procedure

> **IMPORTANT: Order matters.** Always scale replicas first, then
> update resource limits. Changing resource limits triggers a
> rolling restart of all pods. If you only have 1 replica when
> that happens, there is a risk of downtime during the restart.
> By scaling first, the additional pods absorb traffic while the
> rolling restart cycles through each pod one at a time.

### Step 1 — Check current state

```powershell
kubectl get deployment ingress-nginx-controller -n ingress-nginx
```

```powershell
kubectl get pods -n ingress-nginx -o wide
```

Record the current replica count, pod status, and restart count.

### Step 2 — Scale replicas

```powershell
kubectl scale deployment ingress-nginx-controller -n ingress-nginx --replicas=6
```

This adds new pods alongside the existing one. No restart is
triggered. No downtime.

### Step 3 — Confirm all replicas are running

```powershell
kubectl rollout status deployment ingress-nginx-controller -n ingress-nginx
```

```powershell
kubectl get pods -n ingress-nginx -o wide
```

All 6 pods should show `Running` status before proceeding.
Do not continue to Step 4 until all pods are healthy.

### Step 4 — Increase resource limits

```powershell
kubectl set resources deployment ingress-nginx-controller -n ingress-nginx --requests=cpu=200m,memory=256Mi --limits=cpu=1000m,memory=512Mi
```

This triggers a rolling restart. Because 6 replicas are already
running, Kubernetes restarts pods one at a time while the
remaining 5 handle traffic. No downtime.

### Step 5 — Confirm healthy state

```powershell
kubectl rollout status deployment ingress-nginx-controller -n ingress-nginx
```

```powershell
kubectl get pods -n ingress-nginx -o wide
```

All 6 pods should show `Running` with 0 restarts.

### Step 6 — Validate traffic

```powershell
aws elbv2 describe-target-health --target-group-arn <nginx-target-group-arn>
```

```powershell
curl -s -o NUL -w "%{http_code}" https://<environment>.riai.accenture.com/api/health
```

## Rollback

If the scaling causes issues (e.g., insufficient node resources):

```powershell
kubectl set resources deployment ingress-nginx-controller -n ingress-nginx --requests=cpu=50m,memory=90Mi --limits=cpu=200m,memory=128Mi
```

```powershell
kubectl scale deployment ingress-nginx-controller -n ingress-nginx --replicas=1
```

## Permanent Fix

The Terraform configuration has been updated in
`aws/foundation/tfvars/production.tfvars`:

```hcl
nginx_ingress_replica_count    = 6
nginx_ingress_requests_cpu     = "200m"
nginx_ingress_requests_memory  = "256Mi"
nginx_ingress_limits_cpu       = "1000m"
nginx_ingress_limits_memory    = "512Mi"
```

Once the foundation Terraform pipeline runs for the target
environment, these values become permanent and this manual
procedure is no longer needed.

## Notes

- Manual `kubectl` changes are temporary. The next `tofu apply`
  on the foundation module resets the deployment to whatever is
  in tfvars.
- Monitor after scaling:
  `kubectl get pods -n ingress-nginx`
- If pods still OOM at 512Mi, increase the limit further or
  investigate which requests are consuming excessive memory
  (large request bodies, websockets, etc.).
