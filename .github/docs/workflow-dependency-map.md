# Workflow Dependency Map

## Overview

This document maps the dependencies between all infrastructure deployment workflows,
identifies parallel execution opportunities, and defines the execution strategy for
the master orchestration workflow (ot_riai_all).

---

## Workflow Inventory

| Workflow | File | Description |
|----------|------|-------------|
| Foundation | `ot_foundation_aws_deployment.yml` | EKS cluster, VPC resources, ALB, EFS, autoscaling |
| Aurora | `ot_aurora_aws_deployment.yml` | Aurora PostgreSQL database cluster |
| Keycloak | `ot_keycloak_aws_deployment.yml` | Keycloak identity provider on EKS |
| Temporal | `ot_temporal_aws_deployment.yml` | Temporal workflow engine on EKS |
| Milvus | `ot_milvus_aws_deployment.yml` | Milvus vector database on EKS |
| KEDA | `ot_keda_aws_deployment.yml` | Kubernetes Event-driven Autoscaling |
| OPA | `ot_opa_aws_deployment.yml` | Open Policy Agent on EKS |

---

## Dependency Analysis

### SSM Parameter Dependencies

Each workflow declares its required SSM parameters. The table below shows what each
workflow consumes and produces:

#### Foundation Workflow

| Direction | SSM Parameters |
|-----------|----------------|
| **Requires** | `/$ENV/riai/network/vpc_id` |
| | `/$ENV/riai/network/vpc_cidr` |
| | `/$ENV/riai/network/eks_subnet_ids` |
| | `/$ENV/riai/network/sql_subnet_ids` |
| | `/$ENV/riai/network/gateway_subnet_ids` |
| **Produces** | `/$ENV/riai/eks/cluster_name` |
| | `/$ENV/riai/eks/cluster_endpoint` |
| | `/$ENV/riai/eks/oidc_provider_arn` |
| | `/$ENV/riai/eks/oidc_provider_url` |
| | `/$ENV/riai/vpc/id` |
| | `/$ENV/riai/alb/https_listener_arn` |
| | `/$ENV/riai/autoscaling/group_name` |

#### Aurora Workflow

| Direction | SSM Parameters |
|-----------|----------------|
| **Requires** | `/$ENV/riai/network/vpc_id` |
| | `/$ENV/riai/network/vpc_cidr` |
| | `/$ENV/riai/network/sql_subnet_ids` |
| **Produces** | `/$ENV/riai/aurora/endpoint` |

#### Keycloak Workflow

| Direction | SSM Parameters |
|-----------|----------------|
| **Requires** | `/$ENV/riai/eks/cluster_name` |
| | `/$ENV/riai/eks/cluster_endpoint` |
| | `/$ENV/riai/eks/oidc_provider_arn` |
| | `/$ENV/riai/vpc/id` |
| | `/$ENV/riai/alb/https_listener_arn` |
| | `/$ENV/riai/aurora/endpoint` |
| **Produces** | `/$ENV/riai/keycloak/url` |
| | `/$ENV/riai/keycloak/admin_url` |

#### Temporal Workflow

| Direction | SSM Parameters |
|-----------|----------------|
| **Requires** | `/$ENV/riai/eks/cluster_name` |
| | `/$ENV/riai/eks/cluster_endpoint` |
| | `/$ENV/riai/eks/oidc_provider_arn` |
| | `/$ENV/riai/eks/oidc_provider_url` |
| | `/$ENV/riai/vpc/id` |
| | `/$ENV/riai/alb/https_listener_arn` |
| | `/$ENV/riai/autoscaling/group_name` |
| | `/$ENV/riai/aurora/endpoint` |
| **Produces** | `/$ENV/riai/temporal/url` |
| | `/$ENV/riai/temporal/grpc_endpoint` |

#### Milvus Workflow

| Direction | SSM Parameters |
|-----------|----------------|
| **Requires** | `/$ENV/riai/eks/cluster_name` |
| | `/$ENV/riai/eks/cluster_endpoint` |
| | `/$ENV/riai/eks/oidc_provider_arn` |
| | `/$ENV/riai/eks/oidc_provider_url` |
| | `/$ENV/riai/vpc/id` |
| | `/$ENV/riai/alb/https_listener_arn` |
| | `/$ENV/riai/autoscaling/group_name` |
| **Produces** | `/$ENV/riai/milvus/endpoint` |

#### KEDA Workflow

| Direction | SSM Parameters |
|-----------|----------------|
| **Requires** | `/$ENV/riai/eks/cluster_name` |
| | `/$ENV/riai/eks/cluster_endpoint` |
| **Produces** | (KEDA controller ready status) |

#### OPA Workflow

| Direction | SSM Parameters |
|-----------|----------------|
| **Requires** | `/$ENV/riai/eks/cluster_name` |
| | `/$ENV/riai/eks/cluster_endpoint` |
| | `/$ENV/riai/eks/oidc_provider_arn` |
| | `/$ENV/riai/eks/oidc_provider_url` |
| | `/$ENV/riai/vpc/id` |
| **Produces** | `/$ENV/riai/opa/endpoint` |

---

## Dependency Graph

```
                    ┌─────────────┐
                    │   Network   │  (Pre-existing)
                    │  (external) │
                    └──────┬──────┘
                           │
           ┌───────────────┼───────────────┐
           │               │               │
           ▼               ▼               │
    ┌─────────────┐ ┌─────────────┐        │
    │  Foundation │ │   Aurora    │        │
    │   (EKS)     │ │  (Postgres) │        │
    └──────┬──────┘ └──────┬──────┘        │
           │               │               │
           │    ┌──────────┼───────────────┘
           │    │          │
           ▼    ▼          ▼
    ┌─────────────┐ ┌─────────────┐
    │  Keycloak   │ │  Temporal   │
    │  (EKS+DB)   │ │  (EKS+DB)   │
    └─────────────┘ └─────────────┘
           │
           │  (Foundation only)
           ▼
    ┌─────────────┐ ┌─────────────┐ ┌─────────────┐
    │   Milvus    │ │    KEDA     │ │     OPA     │
    │   (EKS)     │ │   (EKS)     │ │    (EKS)    │
    └─────────────┘ └─────────────┘ └─────────────┘
```

---

## Execution Phases

Based on the dependency analysis, workflows can be organized into execution phases:

### Phase 1: Infrastructure Foundation (Sequential Start)

| Workflow | Can Parallel | Notes |
|----------|--------------|-------|
| Foundation | ✅ | Creates EKS, VPC resources, ALB |
| Aurora | ✅ | Creates database, no EKS dependency |

**Note**: Foundation and Aurora can start in parallel as they both only depend on
the pre-existing network configuration.

### Phase 2: Core Services (After Phase 1)

| Workflow | Depends On | Can Parallel |
|----------|------------|--------------|
| Keycloak | Foundation, Aurora | ✅ |
| Temporal | Foundation, Aurora | ✅ |
| Milvus | Foundation | ✅ |
| KEDA | Foundation | ✅ |
| OPA | Foundation | ✅ |

**Note**: After Foundation and Aurora complete:
- Keycloak and Temporal require both Foundation and Aurora
- Milvus, KEDA, and OPA only require Foundation

### Optimal Execution Order

```
Phase 1 (Parallel):
├── Foundation ─────────────────────────┐
└── Aurora ─────────────────────────────┤
                                        │
Phase 2 (After Phase 1, Parallel):      ▼
├── Keycloak ───────── (needs Foundation + Aurora)
├── Temporal ───────── (needs Foundation + Aurora)
├── Milvus ─────────── (needs Foundation)
├── KEDA ───────────── (needs Foundation)
└── OPA ────────────── (needs Foundation)
```

---

## Master Workflow Job Structure (ot_riai_all)

```yaml
jobs:
  # Phase 0: Network Infrastructure
  network:
    # No dependencies - runs first
    
  # Phase 1: Infrastructure Foundation (after Network)
  foundation:
    needs: [network]
    
  aurora:
    needs: [network]  # runs parallel with foundation
    
  # Manual Approval: DNS Configuration
  dns-approval:
    needs: [foundation, aurora]
    environment: dns-approval
    
  # Phase 2: Core Services (after DNS Approval)
  keycloak:
    needs: [foundation, aurora, dns-approval]
    
  temporal:
    needs: [foundation, aurora, keycloak, dns-approval]
    
  milvus:
    needs: [foundation, dns-approval]
    
  opa:
    needs: [foundation, dns-approval]
    
  # Final: Summary
  summary:
    needs: [keycloak, temporal, milvus, opa]
    if: always()
```

---

## Error Handling Strategy

### Failure Modes

| Scenario | Impact | Recovery Action |
|----------|--------|-----------------|
| Network fails | All subsequent phases blocked | Fix and re-run ot_riai_all |
| Foundation fails | All Phase 2 blocked | Fix and re-run ot_riai_all |
| Aurora fails | Keycloak, Temporal blocked | Milvus/OPA continue |
| Single service fails | Other services unaffected | Re-run individual workflow |

### Error Handling Implementation

1. **Job-level failure isolation**: Each reusable workflow handles its own errors
2. **Continue on non-critical failure**: Use `if: always()` for summary job
3. **Failure notification**: Summary job reports which workflows failed
4. **No automatic rollback**: Manual intervention required for failed deployments

### Retry Strategy

```yaml
# Individual workflow retry capability
retry-strategy:
  max-attempts: 1  # No automatic retries
  on-failure: stop # Stop and report
  
# Manual retry via workflow_dispatch
# Each workflow can be re-run independently
```

---

## Estimated Execution Times

| Workflow | Estimated Duration | Notes |
|----------|-------------------|-------|
| Foundation | 15-25 minutes | EKS cluster creation is slowest |
| Aurora | 10-15 minutes | Database cluster provisioning |
| Keycloak | 5-10 minutes | Helm deployment |
| Temporal | 5-10 minutes | Helm deployment |
| Milvus | 5-10 minutes | Helm deployment |
| KEDA | 3-5 minutes | Small footprint |
| OPA | 3-5 minutes | Small footprint |

### Total Execution Time Estimates

| Execution Mode | Estimated Time |
|----------------|----------------|
| Sequential (worst case) | ~55-80 minutes |
| Parallel (optimal) | ~25-40 minutes |

**Parallel execution reduces total time by ~50%**

---

## Implementation Checklist

- [x] Create `ot_riai_all.yml` with reusable workflow calls
- [x] Implement Phase 0 network deployment
- [x] Implement Phase 1 parallel execution (Foundation + Aurora)
- [x] Add DNS approval manual step
- [x] Implement Phase 2 with correct `needs` dependencies
- [x] Add summary job with status reporting
- [x] Add workflow-level error handling
- [x] Test in development environment
- [x] Document in main README.md

---

## Related Documentation

- [Reusable Actions](.github/docs/reusable-actions.md) - Composite action documentation
- [Workflow Pattern Audit](.github/docs/workflow-pattern-audit.md) - Original workflow analysis
- [Security Model](.github/docs/security-model.md) - OIDC authentication details

---

*Document created: 2026-01-29*
*Last updated: 2026-01-29*
