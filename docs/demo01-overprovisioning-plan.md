---
post_title: "Demo01 Scale-Up Overprovisioning Plan"
author1: "SRE DevOps Team"
post_slug: "demo01-overprovisioning-plan"
microsoft_alias: ""
featured_image: ""
categories: []
tags: ["demo01", "performance", "overprovisioning", "eks", "aurora"]
ai_note: "AI-assisted document"
summary: "Resource overprovisioning plan for demo01 environment — 25-node EKS cluster with tuned resource limits targeting 10 nodes of total limit capacity for infrastructure services."
post_date: "2026-04-13"
---

## Overview

This document describes the resource overprovisioning plan for the `demo01` environment.
The goal is to eliminate infrastructure bottlenecks for demo/performance workloads by giving
all services generous resource limits on a large EKS cluster, while keeping total limit
capacity within 10 nodes to leave 15+ nodes available for product application pods.

**Environment**: demo01
**Environment Type**: performance (`performance.tfvars`)
**Approach**: Overprovision resource limits, keep replica counts unchanged.
No HPA except NGINX Ingress (new) and LiteLLM (pre-existing).

**Design target**:
- CPU requests: ~5 nodes (~32.5 vCPU)
- CPU limits: ~10 nodes (~66 vCPU)
- Memory limits: ~10 nodes (~580 GiB)
- Remaining ~20 nodes: available for product application pods and headroom

## Cluster Configuration

| Setting | Before | After |
|---------|--------|-------|
| Instance type | r6i.2xlarge (8 vCPU / 64 GiB) | r6i.2xlarge (unchanged) |
| Desired nodes | 3 | 25 |
| Min nodes | 2 | 25 |
| Max nodes | 10 | 50 |
| Total capacity (desired) | 24 vCPU / 192 GiB | 200 vCPU / 1,600 GiB |

**File changed**: `aws/foundation/tfvars/performance.tfvars`

## Aurora PostgreSQL

| Setting | Before | After |
|---------|--------|-------|
| Instance class | db.r6g.large (2 vCPU / 16 GiB) | db.r6g.2xlarge (8 vCPU / 64 GiB) |
| Serverless v2 | Disabled | Disabled (unchanged) |

**File changed**: `aws/aurora/tfvars/performance.tfvars`

## Kafka (5 brokers, replicas unchanged)

### Brokers

| Resource | Before | After |
|----------|--------|-------|
| CPU request | 4000m | 2000m |
| CPU limit | 8000m | 2000m |
| Memory request | 16Gi | 16Gi |
| Memory limit | 32Gi | 48Gi |

### Strimzi Operator (1 pod, previously hardcoded — now configurable)

| Resource | Before | After |
|----------|--------|-------|
| CPU request | 50m | 250m |
| CPU limit | 500m | 500m |
| Memory request | 640Mi | 1Gi |
| Memory limit | 704Mi | 2Gi |

### Topic Operator (1 pod, previously hardcoded — now configurable)

| Resource | Before | After |
|----------|--------|-------|
| CPU request | 10m | 250m |
| CPU limit | 25m | 500m |
| Memory request | 1152Mi | 1Gi |
| Memory limit | 1152Mi | 2Gi |

**Files changed**:
- `aws/kafka/tfvars/performance.tfvars` (values)
- `aws/kafka/variables.tf` (new variables for operator/topic operator resources)
- `aws/kafka/kafka-core.tf` (replaced hardcoded values with variables)

## LiteLLM (3 replicas, HPA 3→15 pre-existing)

| Resource | Before | After |
|----------|--------|-------|
| CPU request | 25m | 500m |
| CPU limit | 2 | 2 |
| Memory request | 2048Mi | 2Gi |
| Memory limit | 2304Mi | 16Gi |

**File changed**: `aws/litellm/tfvars/performance.tfvars`

## Keycloak (3 replicas, unchanged)

| Resource | Before | After |
|----------|--------|-------|
| CPU request | 1 | 1 |
| CPU limit | 4 | 2 |
| Memory request | 2Gi | 4Gi |
| Memory limit | 4Gi | 16Gi |

**File changed**: `aws/keycloak/tfvars/performance.tfvars`

## Redis (1 replica, unchanged)

| Resource | Before | After |
|----------|--------|-------|
| CPU request | 25m | 500m |
| CPU limit | 25m | 1 |
| Memory request | 64Mi | 1Gi |
| Memory limit | 64Mi | 16Gi |
| maxmemory | 1gb | 12gb |

**File changed**: `aws/redis/tfvars/performance.tfvars`

## MinIO (4 distributed replicas, unchanged)

| Resource | Before | After |
|----------|--------|-------|
| CPU request | 10m | 500m |
| CPU limit | 100m | 1 |
| Memory request | 512Mi | 2Gi |
| Memory limit | 704Mi | 16Gi |

**File changed**: `aws/minio/tfvars/performance.tfvars`

## Temporal (all components, replicas unchanged)

| Component | CPU Limit Before | CPU Limit After | Mem Limit Before | Mem Limit After |
|-----------|:----------------:|:---------------:|:----------------:|:---------------:|
| Elasticsearch | 250m | 1 | 2368Mi | 16Gi |
| History | 100m | 1 | 512Mi | 8Gi |
| Frontend | 50m | 500m | 128Mi | 4Gi |
| Matching | 50m | 500m | 192Mi | 4Gi |
| Worker | 50m | 500m | 128Mi | 4Gi |
| Web | 50m | 500m | 64Mi | 1Gi |
| Admin Tools | 50m | 500m | 64Mi | 1Gi |

**File changed**: `aws/temporal/tfvars/performance.tfvars`

## Milvus (all components, replicas unchanged)

### Coordinators

| Component | CPU Limit Before | CPU Limit After | Mem Limit Before | Mem Limit After |
|-----------|:----------------:|:---------------:|:----------------:|:---------------:|
| Root Coordinator (×2) | 2 | 1 | 4Gi | 8Gi |
| Index Coordinator (×2) | 1 | 1 | 1Gi | 8Gi |
| Query Coordinator (×2) | 1 | 1 | 1Gi | 8Gi |
| Data Coordinator (×2) | 1 | 1 | 1Gi | 8Gi |
| Proxy (×3) | 25m | 1 | 320Mi | 8Gi |

### Pulsar (Milvus message streaming)

| Component | CPU Limit Before | CPU Limit After | Mem Limit Before | Mem Limit After |
|-----------|:----------------:|:---------------:|:----------------:|:---------------:|
| Bookie (×3) | 500m | 1 | 1344Mi | 16Gi |
| Broker (×2) | 500m | 1 | 2496Mi | 16Gi |
| Proxy (×2) | 25m | 500m | 1280Mi | 4Gi |
| Zookeeper (×3) | 250m | 500m | 1408Mi | 4Gi |
| Autorecovery (×1) | 250m | 500m | 576Mi | 2Gi |

### Data Path Components

| Component | CPU Limit Before | CPU Limit After | Mem Limit Before | Mem Limit After |
|-----------|:----------------:|:---------------:|:----------------:|:---------------:|
| DataNode (×1) | 100m | 1 | 768Mi | 8Gi |
| QueryNode (×1) | 50m | 1 | 512Mi | 8Gi |
| StreamingNode (×2) | 250m | 1 | 896Mi | 8Gi |
| etcd (×3) | 50m | 500m | 256Mi | 4Gi |
| MixCoord (×1) | 100m | 1 | 448Mi | 8Gi |

**File changed**: `aws/milvus/tfvars/performance.tfvars`

## NGINX Ingress Controller (new HPA: 3→15)

| Resource | Before | After |
|----------|--------|-------|
| CPU request | 10m | 500m |
| CPU limit | 100m | 1 |
| Memory request | 256Mi | 512Mi |
| Memory limit | 320Mi | 4Gi |
| Replicas | 1 (static) | 3 min → 15 max (HPA) |
| HPA target CPU | — | 70% |
| HPA target memory | — | 80% |

**Files changed**:
- `aws/foundation/modules/nginx_ingress/variables.tf` (new HPA variables)
- `aws/foundation/modules/nginx_ingress/main.tf` (HPA Helm values)
- `aws/foundation/variables.tf` (pass-through variables)
- `aws/foundation/main.tf` (module wiring)
- `aws/foundation/tfvars/performance.tfvars` (values)

## Cluster Resource Budget

Based on 25 nodes × r6i.2xlarge (200 vCPU / 1,600 GiB total, ~162.5 vCPU / ~1,450 GiB usable):

| Metric | Total | Nodes Equivalent | % of 25-Node Cluster |
|--------|-------|:----------------:|:--------------------:|
| CPU requests | ~32.5 vCPU | ~5 nodes | 20% |
| CPU limits | ~66 vCPU | ~10 nodes | 40% |
| Memory requests | ~174 GiB | ~3 nodes | 12% |
| Memory limits | ~580 GiB | ~10 nodes | 40% |

**Remaining capacity for product application pods**: ~20 nodes (~130 vCPU / ~1,160 GiB).

Note: These numbers cover only infrastructure services. Product application pods
(Canvas, Control Tower, Enterprise Memory, Integration Hub, Marketplace) will
consume additional resources from the remaining capacity.

## Code Changes Summary

### tfvars only (no module changes):
- `aws/kafka/tfvars/performance.tfvars`
- `aws/litellm/tfvars/performance.tfvars`
- `aws/keycloak/tfvars/performance.tfvars`
- `aws/temporal/tfvars/performance.tfvars`
- `aws/redis/tfvars/performance.tfvars`
- `aws/minio/tfvars/performance.tfvars`
- `aws/milvus/tfvars/performance.tfvars`
- `aws/aurora/tfvars/performance.tfvars`
- `aws/foundation/tfvars/performance.tfvars`

### Module changes:
- `aws/foundation/modules/nginx_ingress/` — added HPA support (variables + Helm values)
- `aws/foundation/variables.tf` + `aws/foundation/main.tf` — pass-through for NGINX HPA
- `aws/kafka/variables.tf` + `aws/kafka/kafka-core.tf` — made operator/topic operator resources configurable

All module changes are backward-compatible. HPA defaults to disabled, and operator
resource defaults match the previous hardcoded values.

## Deployment Steps

1. Merge the PR with all changes
2. Set demo01 GitHub Environment variable `ENVIRONMENT_TYPE=performance`
3. Run the deployment workflow for each module against `demo01`:
   - Foundation (EKS node scaling + NGINX HPA)
   - Aurora (instance class upgrade)
   - Kafka, Milvus, LiteLLM, Keycloak, Temporal, Redis, MinIO (resource limits)
4. Pods will rolling-restart with new resource specs
5. Aurora will undergo a brief modification to change instance class

## Rollback

To revert, change demo01's `ENVIRONMENT_TYPE` back to its previous value and
re-run the pipelines. All changes are tfvars-driven with no module interface
changes (except NGINX HPA which defaults to disabled and Kafka operator
resources which default to previous hardcoded values).
