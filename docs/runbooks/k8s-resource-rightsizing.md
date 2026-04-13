---
post_title: "Kubernetes Resource Right-Sizing Runbook"
author1: "RI.AI SRE DevOps Team"
post_slug: "k8s-resource-rightsizing"
microsoft_alias: ""
featured_image: ""
categories: []
tags: ["kubernetes", "right-sizing", "cost-optimization", "eks", "cloudwatch"]
ai_note: "AI-assisted creation"
summary: "Step-by-step runbook for auditing Kubernetes resource requests/limits against actual usage via kubectl and CloudWatch Container Insights, with right-sizing recommendations."
post_date: "2026-04-08"
---

## Overview

This runbook documents the process of auditing Kubernetes pod resource allocations (requests and limits) against actual usage data from CloudWatch Container Insights. The goal is to identify over-provisioned and under-provisioned workloads and produce right-sizing recommendations.

## Prerequisites

- `kubectl` configured with access to the target EKS cluster
- AWS CLI configured with permissions to query CloudWatch metrics
- CloudWatch Container Insights enabled on the EKS cluster
- `jq` installed for JSON parsing (optional — PowerShell native parsing can be used instead)
- Shell: PowerShell on Windows (commands adapted accordingly)

---

## Step 1: Collect Current Resource Requests and Limits

### 1.1 Find and connect to the EKS cluster

```powershell
# List available clusters
aws eks list-clusters --region us-east-1 --output table

# Configure kubectl for the target cluster
aws eks update-kubeconfig --name dev01-riai-eks --region us-east-1

# Verify connectivity
kubectl cluster-info
kubectl get nodes
```

### 1.2 List namespaces

```powershell
kubectl get namespaces
```

Record the namespaces and categorize them (Product, Infrastructure, System, Utility) in the report.

### 1.3 Extract deployment resource specs

```powershell
kubectl get deployments --all-namespaces -o json > deployments.json

$data = Get-Content deployments.json | ConvertFrom-Json
$results = @()
foreach ($item in $data.items) {
    $ns = $item.metadata.namespace
    $dep = $item.metadata.name
    foreach ($c in $item.spec.template.spec.containers) {
        $results += [PSCustomObject]@{
            Namespace = $ns
            Deployment = $dep
            Container = $c.name
            ReqCPU = if ($c.resources.requests.cpu) { $c.resources.requests.cpu } else { "NOT SET" }
            ReqMem = if ($c.resources.requests.memory) { $c.resources.requests.memory } else { "NOT SET" }
            LimCPU = if ($c.resources.limits.cpu) { $c.resources.limits.cpu } else { "NOT SET" }
            LimMem = if ($c.resources.limits.memory) { $c.resources.limits.memory } else { "NOT SET" }
        }
    }
}
$results | Format-Table -AutoSize
```

### 1.4 Extract statefulset resource specs

```powershell
kubectl get statefulsets --all-namespaces -o json > statefulsets.json

$data = Get-Content statefulsets.json | ConvertFrom-Json
$results = @()
foreach ($item in $data.items) {
    $ns = $item.metadata.namespace
    $sts = $item.metadata.name
    foreach ($c in $item.spec.template.spec.containers) {
        $results += [PSCustomObject]@{
            Namespace = $ns
            StatefulSet = $sts
            Container = $c.name
            ReqCPU = if ($c.resources.requests.cpu) { $c.resources.requests.cpu } else { "NOT SET" }
            ReqMem = if ($c.resources.requests.memory) { $c.resources.requests.memory } else { "NOT SET" }
            LimCPU = if ($c.resources.limits.cpu) { $c.resources.limits.cpu } else { "NOT SET" }
            LimMem = if ($c.resources.limits.memory) { $c.resources.limits.memory } else { "NOT SET" }
        }
    }
}
$results | Format-Table -AutoSize
```

### 1.5 Extract daemonset resource specs

```powershell
kubectl get daemonsets --all-namespaces -o json > daemonsets.json

$data = Get-Content daemonsets.json | ConvertFrom-Json
$results = @()
foreach ($item in $data.items) {
    $ns = $item.metadata.namespace
    $ds = $item.metadata.name
    foreach ($c in $item.spec.template.spec.containers) {
        $results += [PSCustomObject]@{
            Namespace = $ns
            DaemonSet = $ds
            Container = $c.name
            ReqCPU = if ($c.resources.requests.cpu) { $c.resources.requests.cpu } else { "NOT SET" }
            ReqMem = if ($c.resources.requests.memory) { $c.resources.requests.memory } else { "NOT SET" }
            LimCPU = if ($c.resources.limits.cpu) { $c.resources.limits.cpu } else { "NOT SET" }
            LimMem = if ($c.resources.limits.memory) { $c.resources.limits.memory } else { "NOT SET" }
        }
    }
}
$results | Format-Table -AutoSize
```

### 1.6 Extract replica counts

```powershell
$data = Get-Content deployments.json | ConvertFrom-Json
$results = @()
foreach ($item in $data.items) {
    $results += [PSCustomObject]@{
        Namespace = $item.metadata.namespace
        Deployment = $item.metadata.name
        Replicas = $item.spec.replicas
        ReadyReplicas = $item.status.readyReplicas
    }
}
$results | Format-Table -AutoSize

$data = Get-Content statefulsets.json | ConvertFrom-Json
$results = @()
foreach ($item in $data.items) {
    $results += [PSCustomObject]@{
        Namespace = $item.metadata.namespace
        StatefulSet = $item.metadata.name
        Replicas = $item.spec.replicas
        ReadyReplicas = $item.status.readyReplicas
    }
}
$results | Format-Table -AutoSize
```

Record the replica counts in the report. Total cluster impact = requests × replicas.

### 1.7 Check for IaC drift

Compare the resource values from the cluster (steps 1.3-1.5) against the IaC definitions in the corresponding `aws/<module>/tfvars/` files. Flag any mismatches in the report as configuration drift.

---

## Step 2: Collect Actual Usage from CloudWatch Container Insights

### 2.1 Verify Container Insights is active

```powershell
aws cloudwatch list-metrics --namespace ContainerInsights --metric-name pod_cpu_usage_total `
    --dimensions "Name=ClusterName,Value=dev01-riai-eks" --region us-east-1 `
    --query "Metrics | length(@)"
```

Should return a number > 0.

### 2.2 Run the CloudWatch usage collection script

Save the script below as `scripts/get-cw-usage.ps1` and run it. It batch-queries CloudWatch for 7-day average and maximum CPU/memory per pod, then exports to `cw-pod-usage.csv`.

```powershell
.\scripts\get-cw-usage.ps1
```

```powershell
# =============================================================================
# CloudWatch Container Insights - Pod Resource Usage Collector
# Cluster: dev01-riai-eks | Region: us-east-1
# Pulls 7-day avg and max CPU (millicores) and Memory (bytes) per pod
# =============================================================================

$ClusterName = "dev01-riai-eks"
$Region = "us-east-1"
$DaysBack = 7
$Period = 3600  # 1 hour resolution

$EndTime = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
$StartTime = (Get-Date).AddDays(-$DaysBack).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")

Write-Host "Collecting metrics from $StartTime to $EndTime" -ForegroundColor Cyan

# Step 1: Get unique pod names from Container Insights
Write-Host "Fetching pod list from CloudWatch..." -ForegroundColor Cyan
$metricsJson = aws cloudwatch list-metrics `
    --namespace ContainerInsights `
    --metric-name pod_cpu_usage_total `
    --dimensions "Name=ClusterName,Value=$ClusterName" `
    --region $Region `
    --output json | ConvertFrom-Json

# Build unique namespace/pod pairs
$pods = @{}
foreach ($metric in $metricsJson.Metrics) {
    $ns = ($metric.Dimensions | Where-Object { $_.Name -eq "Namespace" }).Value
    $pod = ($metric.Dimensions | Where-Object { $_.Name -eq "PodName" }).Value
    if ($ns -and $pod) {
        $key = "$ns/$pod"
        if (-not $pods.ContainsKey($key)) {
            $pods[$key] = @{ Namespace = $ns; PodName = $pod }
        }
    }
}

Write-Host "Found $($pods.Count) unique pods" -ForegroundColor Green

# Step 2: Query CPU and Memory in batches (max 500 queries per call)
# We need 4 queries per pod: avg_cpu, max_cpu, avg_mem, max_mem
# So batch size = 125 pods per call (125 * 4 = 500)

$allResults = @()
$podList = $pods.Values | Sort-Object { $_.Namespace }
$batchSize = 125
$batchNum = 0

for ($i = 0; $i -lt $podList.Count; $i += $batchSize) {
    $batchNum++
    $batch = $podList[$i..([Math]::Min($i + $batchSize - 1, $podList.Count - 1))]
    Write-Host "Processing batch $batchNum ($($batch.Count) pods)..." -ForegroundColor Yellow

    $queries = @()
    $idx = 0
    foreach ($p in $batch) {
        $safeId = ($p.PodName -replace '[^a-zA-Z0-9]', '_')
        if ($safeId.Length -gt 200) { $safeId = $safeId.Substring(0, 200) }
        $safeId = "${idx}_${safeId}"

        $dims = @(
            @{ Name = "ClusterName"; Value = $ClusterName }
            @{ Name = "PodName"; Value = $p.PodName }
            @{ Name = "Namespace"; Value = $p.Namespace }
        )

        $queries += @{
            Id = "avg_cpu_$safeId"
            MetricStat = @{
                Metric = @{
                    Namespace = "ContainerInsights"
                    MetricName = "pod_cpu_usage_total"
                    Dimensions = $dims
                }
                Period = $Period
                Stat = "Average"
            }
        }
        $queries += @{
            Id = "max_cpu_$safeId"
            MetricStat = @{
                Metric = @{
                    Namespace = "ContainerInsights"
                    MetricName = "pod_cpu_usage_total"
                    Dimensions = $dims
                }
                Period = $Period
                Stat = "Maximum"
            }
        }
        $queries += @{
            Id = "avg_mem_$safeId"
            MetricStat = @{
                Metric = @{
                    Namespace = "ContainerInsights"
                    MetricName = "pod_memory_working_set"
                    Dimensions = $dims
                }
                Period = $Period
                Stat = "Average"
            }
        }
        $queries += @{
            Id = "max_mem_$safeId"
            MetricStat = @{
                Metric = @{
                    Namespace = "ContainerInsights"
                    MetricName = "pod_memory_working_set"
                    Dimensions = $dims
                }
                Period = $Period
                Stat = "Maximum"
            }
        }
        $idx++
    }

    # Write query to temp file
    $queryJson = @{ MetricDataQueries = $queries } | ConvertTo-Json -Depth 10
    $queryFile = "cw_query_batch_$batchNum.json"
    $queryJson | Set-Content -Path $queryFile

    # Execute CloudWatch query
    $resultJson = aws cloudwatch get-metric-data `
        --cli-input-json "file://$queryFile" `
        --start-time $StartTime `
        --end-time $EndTime `
        --region $Region `
        --output json | ConvertFrom-Json

    # Parse results back to pod-level
    foreach ($p in $batch) {
        $safeId = ($p.PodName -replace '[^a-zA-Z0-9]', '_')
        if ($safeId.Length -gt 200) { $safeId = $safeId.Substring(0, 200) }
        $pIdx = [array]::IndexOf($batch, $p)
        $safeId = "${pIdx}_${safeId}"

        $avgCpuResult = $resultJson.MetricDataResults |
            Where-Object { $_.Id -eq "avg_cpu_$safeId" }
        $maxCpuResult = $resultJson.MetricDataResults |
            Where-Object { $_.Id -eq "max_cpu_$safeId" }
        $avgMemResult = $resultJson.MetricDataResults |
            Where-Object { $_.Id -eq "avg_mem_$safeId" }
        $maxMemResult = $resultJson.MetricDataResults |
            Where-Object { $_.Id -eq "max_mem_$safeId" }

        $avgCpu = if ($avgCpuResult.Values.Count -gt 0) {
            [math]::Round(($avgCpuResult.Values | Measure-Object -Average).Average, 2)
        } else { "N/A" }
        $maxCpu = if ($maxCpuResult.Values.Count -gt 0) {
            [math]::Round(($maxCpuResult.Values | Measure-Object -Maximum).Maximum, 2)
        } else { "N/A" }
        $avgMem = if ($avgMemResult.Values.Count -gt 0) {
            [math]::Round(($avgMemResult.Values | Measure-Object -Average).Average / 1MB, 1)
        } else { "N/A" }
        $maxMem = if ($maxMemResult.Values.Count -gt 0) {
            [math]::Round(($maxMemResult.Values | Measure-Object -Maximum).Maximum / 1MB, 1)
        } else { "N/A" }

        $allResults += [PSCustomObject]@{
            Namespace = $p.Namespace
            Pod       = $p.PodName
            AvgCPU_m  = $avgCpu
            MaxCPU_m  = $maxCpu
            AvgMem_Mi = $avgMem
            MaxMem_Mi = $maxMem
        }
    }
}

# Step 3: Output results
Write-Host "`n=== RESULTS ===" -ForegroundColor Green
$allResults | Sort-Object Namespace, Pod | Format-Table -AutoSize

# Step 4: Export to markdown table
$sorted = $allResults | Sort-Object Namespace, Pod
$md = @()
$md += "| Namespace | Pod | Avg CPU (m) | Max CPU (m) | Avg Mem (Mi) | Max Mem (Mi) |"
$md += "|-----------|-----|-------------|-------------|--------------|--------------|"
foreach ($r in $sorted) {
    $md += "| $($r.Namespace) | $($r.Pod) | $($r.AvgCPU_m) | $($r.MaxCPU_m) | $($r.AvgMem_Mi) | $($r.MaxMem_Mi) |"
}
$md | Set-Content -Path "cw-pod-usage.md"
Write-Host "Results exported to cw-pod-usage.md" -ForegroundColor Green
```

### 2.3 Record results

The script outputs to `cw-pod-usage.md` as a markdown table. Record the data in the report document (`docs/k8s-resource-rightsizing-report.md`).

---

## Step 3: Assessment

### 3.1 Scope

Focus the assessment on workloads managed through our IaC (Terraform/OpenTofu modules). Skip:
- CronJob pods (e.g., enterprise-memory-purge-*) — ephemeral, not worth right-sizing
- Test/scratch pods (e.g., default/test) — not production workloads
- AWS-managed system daemonsets (aws-node, ebs-csi-node, kube-proxy) — we don't control their resource specs
- AWS-managed system controllers (aws-load-balancer-controller, cluster-autoscaler) — managed by EKS addons

### 3.2 Unit normalization

Before computing ratios, normalize all values to the same units:
- CPU: convert to millicores (e.g., "1" = 1000m, "2" = 2000m, "500m" = 500m)
- Memory: convert to Mi (e.g., "2Gi" = 2048Mi, "512Mi" = 512Mi, "128Mi" = 128Mi)

### 3.3 Compute utilization ratios

For each workload, calculate two ratios per resource (CPU and memory):

- **Request utilization** = `avg_usage / request` — what % of the requested resources are actually used on average
- **Limit headroom** = `max_usage / limit` — how close peak usage gets to the hard ceiling

### 3.4 Classification thresholds

| Utilization Ratio | Classification | Action |
|-------------------|---------------|--------|
| < 30% | Over-provisioned | Reduce requests to ~1.3x average usage |
| 30% - 70% | Right-sized | No action needed |
| 70% - 90% | Slightly tight | Monitor, may need increase |
| > 90% | Under-provisioned | Increase requests immediately |

| Limit Headroom | Risk | Action |
|----------------|------|--------|
| < 50% | Low | Limits can be reduced |
| 50% - 80% | Acceptable | No action |
| > 80% | High | Increase limits (risk of throttle/OOM) |
| No limits set | Unknown | Define explicit limits |

### 3.5 Build the assessment table

Cross-reference Phase 1 (allocations) with Phase 2 (actual usage) and fill in the assessment table in the report document (`docs/k8s-resource-rightsizing-report.md`).

The table should include: namespace, workload, request CPU, avg CPU, CPU utilization %, request mem, avg mem, mem utilization %, classification, and recommendation.

### 3.6 Record findings

Document the assessment results in the report. Flag:
- Workloads with no requests/limits defined as "Needs Configuration"
- Workloads where max usage exceeds limits as "Critical — throttling/OOM risk"
- Workloads with utilization < 30% as candidates for immediate reduction

---

## Step 4: Generate Report

Identify which workloads are managed by this IaC codebase (DevOps-owned) vs deployed by application teams. Split the report accordingly:

**DevOps-owned (IaC-managed in this repo):**

| IaC Module | Cluster Namespace(s) | Workloads Deployed | Has Resource Config |
|------------|---------------------|-------------------|-------------------|
| `aws/foundation/modules/nginx_ingress` | ingress-nginx | ingress-nginx-controller | Yes (tfvars) |
| `aws/kafka` | kafka | strimzi-cluster-operator, kafka-cluster-* | Partial |
| `aws/keycloak` | keycloak | keycloak | No (chart defaults) |
| `aws/litellm` | litellm | litellm, litellm-postgresql | Yes (tfvars) |
| `aws/milvus` | milvus | milvus-*, milvus-pulsar-* | Partial (Pulsar has tfvars, core components don't) |
| `aws/minio` | minio | minio | Yes (tfvars) |
| `aws/opa` | opa | opa | No (chart defaults) |
| `aws/redis` | redis | redis | Yes (tfvars) |
| `aws/temporal` | temporal | temporal-*, elasticsearch-master | Partial (ES has config, Temporal services don't) |

**Application-owned (deployed separately, not in this repo):**
- `canvas`, `enterprise-memory`, `integration-hub`, `integration-hub-v3` — Product teams
- `golden-fastapi`, `security-api`, `tools` — Application teams
- `amazon-cloudwatch`, `cert-manager`, `kube-system`, `twistlock` — AWS/system managed

Record all assessment findings, recommendations, and IaC drift in the report document (`docs/<environment>-k8s-resource-rightsizing-report.md`). The report should include:
- Current resource allocations (deployments, statefulsets, daemonsets, replica counts)
- Actual usage data from CloudWatch
- Assessment with utilization ratios and classifications
- Prioritized recommendations split by DevOps-owned vs Application-owned
- Configuration drift detected between IaC and cluster
- Estimated savings from proposed changes

Schedule this runbook to be re-executed quarterly or after significant traffic changes.

---

## Execution Log

| Date | Environment | Executed By | Notes |
|------|-------------|-------------|-------|
| 2026-04-08 | dev01 (us-east-1) | RI.AI SRE | Cluster identified: dev01-riai-eks. Kubeconfig configured. |
| 2026-04-08 | dev01 (us-east-1) | RI.AI SRE | Step 1.2: Namespaces listed (23 found). |
| 2026-04-08 | dev01 (us-east-1) | RI.AI SRE | Step 1.3: Deployment resource specs extracted (43 containers across 38 deployments). |
| 2026-04-08 | dev01 (us-east-1) | RI.AI SRE | Step 1.4: StatefulSet resource specs extracted (9 containers across 9 statefulsets). |
| 2026-04-08 | dev01 (us-east-1) | RI.AI SRE | Step 1.5: DaemonSet resource specs extracted (20 containers across 11 daemonsets). Phase 1 complete. |
| 2026-04-08 | dev01 (us-east-1) | RI.AI SRE | Step 2.1: Container Insights confirmed active (305 pod metrics). |
| 2026-04-08 | dev01 (us-east-1) | RI.AI SRE | Step 2.2: CloudWatch usage script executed. 7-day avg/max CPU and memory collected for all pods. Phase 2 complete. |
| 2026-04-08 | dev01 (us-east-1) | RI.AI SRE | Step 3: Assessment complete. 34 workloads analyzed. 19 CPU over-prov, 9 mem under-prov, 13 need config. Phase 3 complete. |
| 2026-04-08 | dev01 (us-east-1) | RI.AI SRE | Step 4: Recommendations complete. 3 priority tiers: 10 critical mem fixes, 14 need config, 11 over-provisioned reductions. Est. 84% CPU request reduction. |
