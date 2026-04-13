---
post_title: "DevOps-Owned Workloads — Right-Sizing Recommendations"
author1: "RI.AI SRE DevOps Team"
post_slug: "devops-rightsizing-recommendations"
microsoft_alias: ""
featured_image: ""
categories: []
tags: ["kubernetes", "right-sizing", "cost-optimization", "eks", "devops"]
ai_note: "AI-assisted creation"
summary: "Combined right-sizing recommendations for DevOps-owned (IaC-managed) Kubernetes workloads, based on audits of dev01 and devops11 clusters."
post_date: "2026-04-08"
---

## Overview

This report combines findings from resource audits across two environments (dev01-riai-eks and devops11-riai-eks) for workloads managed through this IaC repository. All recommendations are actionable via changes to the corresponding Terraform/OpenTofu modules.

Source data: `docs/dev01-k8s-resource-rightsizing-report.md` and `docs/devops11-k8s-resource-rightsizing-report.md`

## Cross-Environment Usage Comparison

| Workload | Req CPU | dev01 Avg CPU (m) | dev01 CPU Util % | devops11 Avg CPU (m) | devops11 CPU Util % | Req Mem | dev01 Avg Mem (Mi) | dev01 Mem Util % | devops11 Avg Mem (Mi) | devops11 Mem Util % |
|----------|---------|-------------------|-----------------|---------------------|--------------------|---------|--------------------|-----------------|----------------------|---------------------|
| ingress-nginx/controller | 200m | 1.34 | 1% | 1.11 | 1% | 256Mi | 116.4 | 45% | 125.3 | 49% |
| kafka/strimzi-cluster-operator | 200m | 2.96 | 1% | 3.51 | 2% | 256Mi | 363.8 | 142% | 375 | 147% |
| kafka/kafka-cluster-entity-operator | NOT SET | 0.87 | — | 1.22 | — | NOT SET | 275.5 | — | 642 | — |
| keycloak/keycloak | NOT SET | 0.89 | — | 1.13 | — | NOT SET | 1124.4 | — | 1084.4 | — |
| litellm/litellm | 500m | 5.8 | 1% | 8.01 | 2% | 1024Mi | 1099.9 | 107% | 1197.6 | 117% |
| litellm/litellm-postgresql | 100m | 6.18 | 6% | 5.78 | 6% | 128Mi | 140.8 | 110% | 92.2 | 72% |
| milvus/milvus-streamingnode | 20m | 66.67 | 333% | 75.14 | 376% | 64Mi | 222.1 | 347% | 402.2 | 628% |
| milvus/milvus-pulsar-bookie | 50m | 1.48 | 3% | 1.45 | 3% | 256Mi | 578 | 226% | 591 | 231% |
| milvus/milvus-pulsar-broker | 250m* | 6.02 | 2%* | 1.85 | 1% | 4Gi* | 809.4 | 20%* | 1411.8 | 34% |
| milvus/milvus-pulsar-proxy | 20m | 0.86 | 4% | 0.84 | 4% | 1024Mi | 751.5 | 73% | 750 | 73% |
| milvus/milvus-pulsar-recovery | 20m | 0.92 | 5% | 0.84 | 4% | 64Mi | 239.8 | 375% | 322.9 | 505% |
| milvus/milvus-pulsar-zookeeper | 20m | 2.06 | 10% | 2.15 | 11% | 128Mi | 804.8 | 629% | 804.5 | 629% |
| milvus/milvus-datanode | NOT SET | 2.57 | — | 2.83 | — | NOT SET | 146.7 | — | 217.2 | — |
| milvus/milvus-etcd | NOT SET | 6.21 | — | 6.55 | — | NOT SET | 53.1 | — | 87 | — |
| milvus/milvus-mixcoord | NOT SET | 20.59 | — | 30.1 | — | NOT SET | 134.3 | — | 220.7 | — |
| milvus/milvus-proxy | NOT SET | 2.76 | — | 2.96 | — | NOT SET | 88.1 | — | 106.7 | — |
| milvus/milvus-querynode | NOT SET | 4.18 | — | 4.35 | — | NOT SET | 157.6 | — | 254.9 | — |
| minio/minio | 250m/100m** | 1.02 | 0.4%/2% | 1.58 | 2% | 512Mi/256Mi** | 212.8 | 42%/103% | 264.9 | 103% |
| opa/opa | NOT SET | 18.73 | — | 18.87 | — | NOT SET | 163.3 | — | 164.7 | — |
| redis/redis | 200m/100m** | 5.48 | 3%/5% | 5.48 | 5% | 256Mi/128Mi** | 4 | 2%/3% | 5.3 | 4% |
| temporal/elasticsearch-master | 1000m | 2.33 | 0.2% | 2.37 | 0.2% | 2048Mi | 1345 | 66% | 1351 | 66% |
| temporal/temporal-history | NOT SET | 29.1 | — | 28.59 | — | NOT SET | 252.6 | — | 275.4 | — |
| temporal/temporal-frontend | NOT SET | 5.22 | — | 4.96 | — | NOT SET | 44.5 | — | 45 | — |
| temporal/temporal-matching | NOT SET | 6.22 | — | 5.77 | — | NOT SET | 57.5 | — | 57.6 | — |
| temporal/temporal-worker | NOT SET | 4.59 | — | 4.67 | — | NOT SET | 43.3 | — | 44.8 | — |
| temporal/temporal-web | NOT SET | 0.12 | — | 0.25 | — | NOT SET | 14.7 | — | 18.7 | — |
| temporal/temporal-admintools | NOT SET | 0.59 | — | 0.61 | — | NOT SET | 0.6 | — | 0.7 | — |

\* Pulsar broker on dev01 had drifted to 50m/512Mi; devops11 matches IaC at 250m/4Gi.
\*\* Different values per environment (dev01/devops11).

## Classification Summary

### Under-Provisioned (utilization > 90% — fix immediately)

| Workload | Resource | Worst Util % | Environments |
|----------|----------|-------------|-------------|
| milvus/milvus-streamingnode | CPU | 376% | Both |
| milvus/milvus-streamingnode | Memory | 628% | Both |
| milvus/milvus-pulsar-bookie | Memory | 231% | Both |
| milvus/milvus-pulsar-zookeeper | Memory | 629% | Both |
| milvus/milvus-pulsar-recovery | Memory | 505% | Both |
| litellm/litellm | Memory | 117% | Both |
| kafka/strimzi-cluster-operator | Memory | 147% | Both |
| minio/minio | Memory | 103% | devops11 |
| litellm/litellm-postgresql | Memory | 110% | dev01 |

### Over-Provisioned (utilization < 30% — reduce)

| Workload | Resource | Worst Util % | Environments |
|----------|----------|-------------|-------------|
| ingress-nginx/controller | CPU | 1% | Both |
| litellm/litellm | CPU | 2% | Both |
| litellm/litellm-postgresql | CPU | 6% | Both |
| milvus/milvus-pulsar-bookie | CPU | 3% | Both |
| milvus/milvus-pulsar-broker | CPU | 2% | Both |
| milvus/milvus-pulsar-proxy | CPU | 4% | Both |
| milvus/milvus-pulsar-recovery | CPU | 5% | Both |
| milvus/milvus-pulsar-zookeeper | CPU | 11% | Both |
| minio/minio | CPU | 2% | Both |
| redis/redis | CPU | 5% | Both |
| redis/redis | Memory | 4% | Both |
| temporal/elasticsearch-master | CPU | 0.2% | Both |
| kafka/strimzi-cluster-operator | CPU | 2% | Both |

### Right-Sized (utilization 30%-70%)

| Workload | Resource | Util % Range | Environments |
|----------|----------|-------------|-------------|
| ingress-nginx/controller | Memory | 45-49% | Both |
| milvus/milvus-pulsar-proxy | Memory | 73% | Both (slightly tight) |
| milvus/milvus-pulsar-broker | Memory | 20-34% | Both |
| temporal/elasticsearch-master | Memory | 66% | Both |
| litellm/litellm-postgresql | Memory | 72% | devops11 (slightly tight) |
| minio/minio | Memory | 42% | dev01 |

### Needs Configuration (no requests/limits defined)

| Workload | Avg CPU (m) | Avg Mem (Mi) |
|----------|-------------|--------------|
| keycloak/keycloak | 1.13 | 1124 |
| temporal/temporal-history | 29.1 | 275 |
| temporal/temporal-frontend | 5.22 | 45 |
| temporal/temporal-matching | 6.22 | 58 |
| temporal/temporal-worker | 4.67 | 45 |
| temporal/temporal-web | 0.25 | 19 |
| temporal/temporal-admintools | 0.61 | 0.7 |
| milvus/milvus-datanode | 2.83 | 217 |
| milvus/milvus-etcd | 6.55 | 87 |
| milvus/milvus-mixcoord | 30.1 | 221 |
| milvus/milvus-proxy | 2.96 | 107 |
| milvus/milvus-querynode | 4.35 | 255 |
| opa/opa | 18.87 | 165 |
| kafka/kafka-cluster-entity-operator | 1.22 | 642 |
## Sizing Methodology

All recommendations use consistent utilization targets:

- **CPU requests**: target ~50% average utilization (request = 2× avg usage, rounded to clean value: 10m, 25m, 50m, 100m, 250m, 500m, 1)
- **Memory requests**: target ~60% average utilization (request = 1.7× avg usage, rounded up to nearest multiple of 64Mi)
- **CPU limits**: target max usage at ~50% of limit (limit = 2× max usage, rounded to clean value)
- **Memory limits**: target max usage at ~60% of limit (limit = 1.7× max usage, rounded up to nearest multiple of 64Mi)
- **Minimums**: 10m CPU request, 64Mi memory request

This approach was chosen because:
- CPU is compressible (throttling, not killing), so 50% avg utilization gives enough burst headroom
- Memory is not compressible (OOM kill), so 60% avg utilization provides a safety margin
- Using the max usage for limits ensures peaks are accommodated without throttling/OOM
- These are dev/sandbox environments; production should be re-evaluated with production traffic patterns

## Recommendations by Namespace

### ingress-nginx

IaC: `aws/foundation/modules/nginx_ingress/` + `aws/foundation/tfvars/`

Avg CPU: 1.3m, Max CPU: 31m, Avg Mem: 125Mi, Max Mem: 179Mi

| Workload | Current Req CPU | Recommended Req CPU | Current Req Mem | Recommended Req Mem | Current Lim CPU | Recommended Lim CPU | Current Lim Mem | Recommended Lim Mem |
|----------|----------------|---------------------|-----------------|---------------------|-----------------|---------------------|-----------------|---------------------|
| ingress-nginx-controller | 200m | 10m | 256Mi | 256Mi | 1 | 100m | 512Mi | 320Mi |

Notes: Mem request 256Mi is already right-sized (49% util). CPU massively over. Limit based on max 31m CPU / 179Mi mem. Drift on dev01.

### kafka

IaC: `aws/kafka/`

| Workload | Avg CPU (m) | Max CPU (m) | Avg Mem (Mi) | Max Mem (Mi) | Rec Req CPU | Rec Req Mem | Rec Lim CPU | Rec Lim Mem |
|----------|-------------|-------------|--------------|--------------|-------------|-------------|-------------|-------------|
| strimzi-cluster-operator | 3.5 | 11 | 375 | 380 | 10m | 640Mi | 25m | 704Mi |
| kafka-cluster-entity-operator | 1.2 | 6.5 | 642 | 643 | 10m | 1152Mi | 25m | 1152Mi |

Notes: strimzi mem 375Mi → req 640Mi (1.7×375=638, round up to 640). Entity operator mem 642Mi → req 1152Mi (1.7×642=1091, round up to 1152=18×64). Both have very low CPU.

### keycloak

IaC: `aws/keycloak/`

Avg CPU: 1.1m, Max CPU: 30m, Avg Mem: 1124Mi, Max Mem: 1133Mi

| Workload | Current Req CPU | Recommended Req CPU | Current Req Mem | Recommended Req Mem | Current Lim CPU | Recommended Lim CPU | Current Lim Mem | Recommended Lim Mem |
|----------|----------------|---------------------|-----------------|---------------------|-----------------|---------------------|-----------------|---------------------|
| keycloak | NOT SET | 10m | NOT SET | 1920Mi | NOT SET | 100m | NOT SET | 1984Mi |

Notes: Mem 1124Mi → req 1920Mi (1.7×1124=1911, round up to 1920=30×64). Max 1133Mi → lim 1984Mi (1.7×1133=1926, round up to 1984=31×64). No config currently.

### litellm

IaC: `aws/litellm/tfvars/`

| Workload | Avg CPU (m) | Max CPU (m) | Avg Mem (Mi) | Max Mem (Mi) | Rec Req CPU | Rec Req Mem | Rec Lim CPU | Rec Lim Mem |
|----------|-------------|-------------|--------------|--------------|-------------|-------------|-------------|-------------|
| litellm | 8 | 823 | 1198 | 1347 | 25m | 2048Mi | 2 | 2304Mi |
| litellm-postgresql | 6.2 | 23 | 141 | 191 | 25m | 256Mi | 50m | 384Mi |

Notes: LiteLLM is very bursty (avg 8m, max 823m CPU). Mem 1198Mi → req 2048Mi (1.7×1198=2037, round up to 2048=32×64). PostgreSQL mem 141Mi → req 256Mi (1.7×141=240, round up to 256=4×64). PG max 191Mi → lim 384Mi (1.7×191=325, round up to 384=6×64).

### milvus

IaC: `aws/milvus/` + `aws/milvus/tfvars/`

| Workload | Avg CPU (m) | Max CPU (m) | Avg Mem (Mi) | Max Mem (Mi) | Rec Req CPU | Rec Req Mem | Rec Lim CPU | Rec Lim Mem |
|----------|-------------|-------------|--------------|--------------|-------------|-------------|-------------|-------------|
| milvus-streamingnode | 75 | 86 | 402 | 504 | 250m | 704Mi | 250m | 896Mi |
| milvus-pulsar-bookie | 1.5 | 213 | 591 | 770 | 10m | 1024Mi | 500m | 1344Mi |
| milvus-pulsar-broker | 6 | 203 | 1412 | 1432 | 25m | 2432Mi | 500m | 2496Mi |
| milvus-pulsar-proxy | 0.9 | 9 | 751 | 751 | 10m | 1280Mi | 25m | 1280Mi |
| milvus-pulsar-recovery | 0.9 | 92 | 323 | 325 | 10m | 576Mi | 250m | 576Mi |
| milvus-pulsar-zookeeper | 2.2 | 46 | 805 | 811 | 10m | 1408Mi | 100m | 1408Mi |
| milvus-datanode | 2.8 | 49 | 217 | 425 | 10m | 384Mi | 100m | 768Mi |
| milvus-etcd | 6.6 | 8.6 | 87 | 127 | 25m | 192Mi | 25m | 256Mi |
| milvus-mixcoord | 30 | 39 | 221 | 238 | 100m | 384Mi | 100m | 448Mi |
| milvus-proxy | 3 | 8.5 | 107 | 153 | 10m | 192Mi | 25m | 320Mi |
| milvus-querynode | 4.4 | 18 | 255 | 274 | 10m | 448Mi | 50m | 512Mi |

Notes: streamingnode avg 75m → req 250m (2×75=150, round up). Bookie max CPU 213m is bursty → lim 500m. Broker mem 1412Mi → req 2432Mi (1.7×1412=2400, round up to 2432=38×64). Drifted from IaC on both envs.

### minio

IaC: `aws/minio/tfvars/`

Avg CPU: 1.6m, Max CPU: 32m, Avg Mem: 265Mi, Max Mem: 400Mi

| Workload | Current Req CPU | Recommended Req CPU | Current Req Mem | Recommended Req Mem | Current Lim CPU | Recommended Lim CPU | Current Lim Mem | Recommended Lim Mem |
|----------|----------------|---------------------|-----------------|---------------------|-----------------|---------------------|-----------------|---------------------|
| minio | 250m/100m* | 10m | 512Mi/256Mi* | 512Mi | 500m/250m* | 100m | 1Gi/512Mi* | 704Mi |

\* Different values between dev01 and devops11.
Notes: Mem 265Mi → req 512Mi (1.7×265=451, round up to 512=8×64). Max 400Mi → lim 704Mi (1.7×400=680, round up to 704=11×64).

### opa

IaC: `aws/opa/`

Avg CPU: 19m, Max CPU: 30m, Avg Mem: 165Mi, Max Mem: 224Mi

| Workload | Current Req CPU | Recommended Req CPU | Current Req Mem | Recommended Req Mem | Current Lim CPU | Recommended Lim CPU | Current Lim Mem | Recommended Lim Mem |
|----------|----------------|---------------------|-----------------|---------------------|-----------------|---------------------|-----------------|---------------------|
| opa | NOT SET | 50m | NOT SET | 320Mi | NOT SET | 100m | NOT SET | 384Mi |

Notes: Mem 165Mi → req 320Mi (1.7×165=281, round up to 320=5×64). Max 224Mi → lim 384Mi (1.7×224=381, round up to 384=6×64).

### redis

IaC: `aws/redis/tfvars/`

Avg CPU: 5.5m, Max CPU: 6.1m, Avg Mem: 5.3Mi, Max Mem: 6.8Mi

| Workload | Current Req CPU | Recommended Req CPU | Current Req Mem | Recommended Req Mem | Current Lim CPU | Recommended Lim CPU | Current Lim Mem | Recommended Lim Mem |
|----------|----------------|---------------------|-----------------|---------------------|-----------------|---------------------|-----------------|---------------------|
| redis | 200m/100m* | 25m | 256Mi/128Mi* | 64Mi | 1/500m* | 25m | 1Gi/512Mi* | 64Mi |

\* Different values between dev01 and devops11.
Notes: Mem 5.3Mi → req 64Mi (minimum). Max 6.8Mi → lim 64Mi (minimum). Note: redis_maxmemory is a separate config that controls Redis internal memory limits.

### temporal

IaC: `aws/temporal/`

| Workload | Avg CPU (m) | Max CPU (m) | Avg Mem (Mi) | Max Mem (Mi) | Rec Req CPU | Rec Req Mem | Rec Lim CPU | Rec Lim Mem |
|----------|-------------|-------------|--------------|--------------|-------------|-------------|-------------|-------------|
| elasticsearch-master | 2.4 | 79 | 1351 | 1386 | 10m | 2304Mi | 250m | 2368Mi |
| temporal-history | 29 | 44 | 276 | 277 | 100m | 512Mi | 100m | 512Mi |
| temporal-frontend | 5.2 | 21 | 45 | 60 | 10m | 128Mi | 50m | 128Mi |
| temporal-matching | 6.2 | 17 | 58 | 76 | 25m | 128Mi | 50m | 192Mi |
| temporal-worker | 4.7 | 6.1 | 45 | 46 | 10m | 128Mi | 25m | 128Mi |
| temporal-web | 0.25 | 0.72 | 19 | 23 | 10m | 64Mi | 10m | 64Mi |
| temporal-admintools | 0.6 | 0.8 | 0.7 | 2.2 | 10m | 64Mi | 10m | 64Mi |

Notes: ES mem 1351Mi → req 2304Mi (1.7×1351=2297, round up to 2304=36×64). History mem 276Mi → req 512Mi (1.7×276=469, round up to 512=8×64). Smaller services use 64Mi minimum.

## Configuration Drift

| Workload | Setting | IaC Value | dev01 Cluster | devops11 Cluster |
|----------|---------|-----------|---------------|-----------------|
| ingress-nginx/controller | Req CPU | 200m | 50m (drifted) | 200m (matches) |
| ingress-nginx/controller | Req Mem | 256Mi | 90Mi (drifted) | 256Mi (matches) |
| ingress-nginx/controller | Lim CPU | 1000m | 200m (drifted) | 1 (matches) |
| ingress-nginx/controller | Lim Mem | 512Mi | 128Mi (drifted) | 512Mi (matches) |
| milvus/milvus-pulsar-bookie | Req Mem | 4Gi | 256Mi (drifted) | 256Mi (drifted) |
| milvus/milvus-pulsar-bookie | Lim Mem | 6Gi | 768Mi (drifted) | 768Mi (drifted) |
| milvus/milvus-pulsar-broker | Req Mem | 4Gi | 512Mi (drifted) | 4Gi (matches) |
| milvus/milvus-pulsar-broker | Lim Mem | 6Gi | 1Gi (drifted) | 6Gi (matches) |

## Next Steps

1. Resolve configuration drift on dev01 (nginx, Pulsar bookie/broker)
2. Apply changes per namespace, starting with milvus (most critical issues)
3. Re-run the runbook (`docs/runbooks/k8s-resource-rightsizing.md`) after changes to validate
4. Run against prod01 before applying production changes
