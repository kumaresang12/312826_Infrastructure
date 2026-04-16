---
post_title: "CloudWatch Dashboard Monitoring Runbook"
author1: "RI.AI SRE DevOps Team"
post_slug: "cloudwatch-dashboard-monitoring"
post_date: "2026-04-01"
summary: "Step-by-step guide to create and manage a CloudWatch dashboard for monitoring ALB, Aurora PostgreSQL, and EKS cluster metrics in the RIAI platform."
---

## Purpose

Create a unified CloudWatch dashboard that provides visibility
into the health and performance of the three core infrastructure
layers of the RIAI platform:

- Application Load Balancer (ALB) — request rates, latency, errors
- Aurora PostgreSQL (RDS) — CPU, connections, memory
- EKS Cluster — node and pod-level metrics (CPU, memory, restarts)

The dashboard is created via AWS CLI so it can be reproduced
across environments consistently.

## Prerequisites

- AWS CLI v2 installed and authenticated (`aws login`)
- Permissions: `cloudwatch:PutDashboard`, `cloudwatch:GetDashboard`, `cloudwatch:ListDashboards`
- CloudWatch Container Insights enabled on the EKS cluster
  (the `amazon-cloudwatch-observability` EKS add-on must be active)

## Resource Naming Reference

All resource names follow the convention `{environment_name}-riai-{resource_type}`:

| Resource | Name Pattern | Example |
|---|---|---|
| ALB | `{env}-riai-alb` | `<env>-riai-alb` |
| EKS Cluster | `{env}-riai-eks` | `<env>-riai-eks` |
| Aurora Cluster | `{env}-riai-sql` | `<env>-riai-sql` |
| Aurora Writer | `{env}-riai-sql-01` | `<env>-riai-sql-01` |
| Dashboard | `{env}-riai-cw-dashboard` | `<env>-riai-cw-dashboard` |

Example (devops11): [CloudWatch Dashboard](https://us-east-1.console.aws.amazon.com/cloudwatch/home?region=us-east-1#dashboards/dashboard/devops11-riai-cw-dashboard)



## Step 1 — Gather Resource Identifiers

All commands target the `devops11` environment. Adjust the
`--region` flag and resource names for other environments.

### ALB

```powershell
aws elbv2 describe-load-balancers --names <env>-riai-alb --region us-east-1 --query "LoadBalancers[0].[LoadBalancerArn,DNSName]" --output table
```

Note the ARN suffix — the portion after `loadbalancer/`.
CloudWatch uses this as the `LoadBalancer` dimension.
Example: `app/devops11-riai-alb/4b4a05436cc73817`

### ALB Target Groups

```powershell
aws elbv2 describe-target-groups --load-balancer-arn <FULL_ALB_ARN> --region us-east-1 --query "TargetGroups[*].[TargetGroupName,TargetGroupArn]" --output table
```

The target group suffix is the portion after the last `:`
in the ARN. Example: `targetgroup/devops11-riai-nginx-tg/ea14147a1b4de45f`

### Aurora PostgreSQL

```powershell
aws rds describe-db-clusters --db-cluster-identifier <env>-riai-sql --region us-east-1 --query "DBClusters[0].[DBClusterIdentifier,DBClusterArn,Engine,EngineVersion]" --output table
```

```powershell
aws rds describe-db-instances --db-instance-identifier <env>-riai-sql-01 --region us-east-1 --query "DBInstances[0].[DBInstanceIdentifier,DBInstanceClass,DBInstanceArn]" --output table
```

Both are needed: cluster-level for replication lag,
instance-level for CPU, connections, and memory.

### EKS Cluster

```powershell
aws eks describe-cluster --name <env>-riai-eks --region us-east-1 --query "cluster.[name,version,status]" --output table
```

### Verify Container Insights Add-on

```powershell
aws eks describe-addon --cluster-name <env>-riai-eks --addon-name amazon-cloudwatch-observability --region us-east-1 --query "addon.[addonName,status]" --output table
```

Expected status: `ACTIVE`. If not active, pod-level metrics
will not be available in CloudWatch.


## Step 2 — Create the Dashboard

The full dashboard definition is maintained in
[dashboard.json](dashboard.json) alongside this runbook.
Each `put-dashboard` call replaces the entire dashboard, so
we build up the JSON incrementally and push after each change.

```powershell
aws cloudwatch put-dashboard --dashboard-name <env>-riai-cw-dashboard --dashboard-body file://docs/runbooks/dashboard.json --region us-east-1
```

## Step 3 — Summary Widgets (Single Value)

The top row of the dashboard shows 5 single-value widgets
with sparklines for at-a-glance health. These use a 5-minute
period and `"view": "singleValue"` with `"sparkline": true`.

| Widget | Namespace | Metric | Statistic |
|---|---|---|---|
| ALB Latency p95 | `AWS/ApplicationELB` | `TargetResponseTime` | p95 |
| Aurora CPU % | `AWS/RDS` | `CPUUtilization` | Average |
| Pod Restarts | `ContainerInsights` | `pod_number_of_container_restarts` | Sum |
| Node CPU % | `ContainerInsights` | `node_cpu_utilization` | Average |
| Node Mem % | `ContainerInsights` | `node_memory_utilization` | Average |

## Step 4 — ALB Metrics

Namespace: `AWS/ApplicationELB`
Dimension: `LoadBalancer` = `app/<env>-riai-alb/<suffix>`

| Widget | Metric(s) | Statistic | Why |
|---|---|---|---|
| Request Count | `RequestCount` | Sum | Overall traffic volume hitting the ALB |
| Target Response Time | `TargetResponseTime` | p50, p95, p99 | Latency distribution — helps spot slow backends |
| HTTP 4xx Errors | `HTTPCode_ELB_4XX_Count`, `HTTPCode_Target_4XX_Count` | Sum | Client errors from ALB vs targets (bad requests, auth failures) |
| HTTP 5xx Errors | `HTTPCode_ELB_5XX_Count`, `HTTPCode_Target_5XX_Count` | Sum | Server errors from ALB vs targets (backend crashes, timeouts) |

All widgets use a 1-minute period for granularity.


## Step 5 — Target Group Metrics

Namespace: `AWS/ApplicationELB`
Dimensions: `TargetGroup` + `LoadBalancer`

Each widget shows all 5 target groups as separate lines:
nginx, keycloak, litellm, temporal, minio.

| Widget | Metric | Statistic | Why |
|---|---|---|---|
| TG Response Time | `TargetResponseTime` | p95 | Per-service latency — isolates which backend is slow |
| TG 5xx Errors | `HTTPCode_Target_5XX_Count` | Sum | Per-service errors — pinpoints which backend is failing |


## Step 6 — EKS Metrics

Requires the `amazon-cloudwatch-observability` EKS add-on
to be active. Verify with:

```powershell
aws eks describe-addon --cluster-name <env>-riai-eks --addon-name amazon-cloudwatch-observability --region us-east-1 --query "addon.[addonName,status]" --output table
```

### Node-Level Metrics

Namespace: `ContainerInsights`
Dimension: `ClusterName` = `<env>-riai-eks`

| Widget | Metric | Statistic | Why |
|---|---|---|---|
| Node CPU Utilization | `node_cpu_utilization` | Average | Overall cluster compute pressure |
| Node Memory Utilization | `node_memory_utilization` | Average | Memory pressure — OOM risk indicator |
| Node Count | `cluster_node_count` | Average | Tracks scaling events and node availability |
| Node CPU Reserved Capacity | `node_cpu_reserved_capacity` | Average | % of CPU allocated to pod requests — scheduling pressure |
| Node Memory Reserved Capacity | `node_memory_reserved_capacity` | Average | % of memory allocated to pod requests — scheduling pressure |

### Pod-Level Metrics by Namespace

Uses `SEARCH` expressions to dynamically aggregate all pods
within each namespace. This means new pods are picked up
automatically without updating the dashboard.

Monitored namespaces: canvas, enterprise-memory, integration-hub,
marketplace, keycloak, temporal, litellm, milvus, minio, kafka,
redis, ingress-nginx, opa.

| Widget | Metric | Statistic | Why |
|---|---|---|---|
| Pod CPU by Namespace | `pod_cpu_utilization` | Average | Identifies which service is consuming CPU |
| Pod Memory by Namespace | `pod_memory_utilization` | Average | Identifies which service is consuming memory |
| Pod Restarts by Pod | `pod_number_of_container_restarts` | Sum | Crash loops and instability — shows individual pod names |


## Step 7 — Aurora PostgreSQL Metrics

Namespace: `AWS/RDS`
Dimension: `DBInstanceIdentifier` = `<env>-riai-sql-01`

| Widget | Metric | Statistic | Why |
|---|---|---|---|
| CPU Utilization | `CPUUtilization` | Average | Is the DB under load? |
| Database Connections | `DatabaseConnections` | Average | Connection pool exhaustion is a common failure mode |
| Freeable Memory | `FreeableMemory` | Average | Low memory leads to performance degradation |
