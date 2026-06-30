## Managed Redis Migration — Design Decision Document

**Date:** 2026-06-30
**Status:** Approved
**Author:** RI.AI SRE DevOps Team
**Module:** `aws/redis/`

---

## Context & Motivation

### Current State

The RIAI platform runs Redis 8 (Alpine) on EKS as a Kubernetes StatefulSet with AOF (Append-Only File) persistence. This deployment provides caching and session storage for multiple product services including Control Tower.

### Why Change

| Concern | Detail |
|---------|--------|
| Operational overhead | Manual upgrades, monitoring, backup management, and incident response |
| Scaling limitations | StatefulSet does not auto-scale; vertical scaling requires pod restart |
| No HA guarantees | Single-node deployment with no automated failover or multi-AZ replication |
| Manual patching | Security patches require manual image builds and rolling restarts |
| StatefulSet complexity | PVC management, pod scheduling constraints, storage class dependencies |

### Goal

Migrate to a fully managed, auto-scaling, encrypted, and highly available cache service that eliminates operational burden while maintaining full protocol compatibility with existing application code.

---

## Options Evaluated

| Criterion | A: ElastiCache Serverless Valkey 8 | B: ElastiCache Node-based Valkey 8 | C: ElastiCache Redis OSS 7.1 | D: MemoryDB for Valkey | E: Keep Self-hosted Redis 8 |
|-----------|:---:|:---:|:---:|:---:|:---:|
| Auto-scaling | ✅ | ❌ | ✅ (serverless) / ❌ (node) | ❌ | ❌ |
| Pay-per-use | ✅ | ❌ | ✅ (serverless) | ❌ | ❌ |
| No capacity planning | ✅ | ❌ | ✅ (serverless) | ❌ | ❌ |
| Cost efficiency | Best | Medium | 33% more (serverless) | ~2x ElastiCache | Hidden (node + ops) |
| Multi-AZ by default | ✅ | ✅ (configurable) | ✅ | ✅ | ❌ |
| KMS encryption | ✅ | ✅ | ✅ | ✅ | Manual |
| Custom config tuning | ❌ | ✅ | ✅ | ✅ | ✅ |
| Future feature updates | ✅ | ✅ | ❌ (capped at 7.1) | ✅ | ✅ |
| Operational overhead | None | Low | None/Low | Low | High |
| Vendor lock-in | AWS | AWS | AWS | AWS | None |
| Deploy time | 2-3 min | 10-15 min | 2-3 min (serverless) | 10-15 min | Variable |

### Option A: ElastiCache Serverless for Valkey 8 (CHOSEN)

**Pros:**
- Auto-scaling with no capacity planning
- Pay-per-use pricing (storage GB-hours + compute ECPUs)
- 33% cheaper than Redis OSS on serverless
- Full Redis wire-protocol compatibility
- KMS encryption at rest, TLS in transit
- Automated backups
- Multi-AZ by default
- 2-3 minute deployment time

**Cons:**
- No custom configuration (maxmemory-policy, AOF, etc.)
- Slightly higher latency on first request (cold start)
- Less tuning control compared to node-based
- Limited to AWS (vendor lock-in)

### Option B: ElastiCache Node-based for Valkey 8

**Pros:**
- Specific instance types for predictable performance
- Predictable monthly pricing
- Full parameter group tuning
- Multi-AZ failover with read replicas

**Cons:**
- Capacity planning required
- Over-provisioning risk during low-traffic periods
- Manual scaling operations

### Option C: ElastiCache for Redis OSS 7.1

**Pros:**
- Actual Redis engine (not a fork)
- Battle-tested and proven in production

**Cons:**
- Capped at version 7.1 forever (Redis changed to dual-license)
- 33% more expensive on serverless / 20% more on node-based
- Will receive no new features from AWS

### Option D: Amazon MemoryDB for Valkey

**Pros:**
- Durable with disk-persisted transaction log
- Strong consistency guarantees
- Multi-AZ with automatic failover

**Cons:**
- Most expensive option (~2x ElastiCache cost)
- Overkill for cache/session use case (durability not needed)

### Option E: Keep Self-hosted Redis 8 on EKS

**Pros:**
- Full control over configuration and version
- Exact Redis 8 engine
- No vendor lock-in

**Cons:**
- Ongoing operational overhead
- Manual HA configuration
- Manual patching and upgrades
- No auto-scaling
- StatefulSet complexity (PVCs, scheduling, storage)

---

## Decision

**Option A — ElastiCache Serverless for Valkey 8**

### Rationale

ElastiCache Serverless for Valkey 8 is the best fit for the RIAI platform's cache and session storage use case:

1. **Eliminates operational burden** — no patching, no capacity planning, no failover management
2. **Auto-scales** — handles traffic spikes without intervention
3. **Cheapest managed option** — 33% less than Redis OSS serverless, no over-provisioning waste
4. **Protocol-compatible** — zero application code changes required
5. **Security by default** — KMS encryption, TLS, multi-AZ replication

---

## Redis vs Valkey Compatibility

Valkey 8 is a fork of Redis 7.2 maintained under the BSD-3-Clause license by the Linux Foundation. Key compatibility facts:

| Aspect | Compatibility |
|--------|--------------|
| Wire protocol | Identical (RESP2/RESP3) |
| Commands | Same command set, same semantics |
| Data structures | Strings, Hashes, Lists, Sets, Sorted Sets, Streams — all identical |
| Client libraries | All Redis clients work unchanged (ioredis, redis-py, Jedis, Lettuce, go-redis) |
| Connection URL | Same `redis://` / `rediss://` scheme |
| Cluster mode | Compatible (not applicable for serverless) |

AWS recommends Valkey for all new ElastiCache workloads. Existing Redis client code connects to Valkey endpoints without modification.

---

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                        VPC (Private)                        │
│                                                             │
│  ┌─────────────────────┐    ┌────────────────────────────┐ │
│  │   EKS Cluster        │    │  Data-Tier Private Subnets │ │
│  │  ┌───────────────┐   │    │                            │ │
│  │  │ App Pods       │───┼────┼──► ElastiCache Serverless │ │
│  │  │ (redis client) │   │    │    (Valkey 8)             │ │
│  │  └───────────────┘   │    │    ┌──────────────────┐   │ │
│  └─────────────────────┘    │    │ - KMS at rest     │   │ │
│                              │    │ - TLS in transit  │   │ │
│  ┌─────────────────────┐    │    │ - Multi-AZ        │   │ │
│  │   VPN Clients        │────┼──► │ - Auto-scaling    │   │ │
│  └─────────────────────┘    │    └──────────────────┘   │ │
│                              └────────────────────────────┘ │
└─────────────────────────────────────────────────────────────┘
```

### Network

- Deployed in data-tier private subnets (same subnets used by Aurora PostgreSQL)
- No subnet group resource needed — serverless accepts `subnet_ids` directly

### Security

- **Encryption at rest:** AWS KMS (customer-managed or AWS-managed key)
- **Encryption in transit:** TLS required (all serverless connections use TLS)
- **Security Group:** ingress restricted to VPC CIDR + VPN CIDR only
- **No public access:** endpoints are VPC-internal only

### Access Pattern

- Applications connect via the ElastiCache endpoint address
- Endpoint published to SSM Parameter Store at existing paths
- Connection scheme: `rediss://<endpoint>:6379` (TLS)

---

## Migration Strategy

Both self-hosted Redis and managed ElastiCache Serverless are deployed simultaneously. No feature flags — the module always provisions both resources.

| Phase | Action | Impact | Rollback |
|-------|--------|--------|----------|
| 1 | Deploy module (both self-hosted + managed provisioned) | ElastiCache appears alongside existing K8s Redis | `tofu destroy` the ElastiCache resources |
| 2 | Update application configs to point to managed endpoint (via SSM at `/redis/managed/*`) | Applications switch to managed cache | Revert SSM references to `/redis/host` |
| 3 | Verify all consumers work with managed Redis | Validation period | Revert to Phase 2 state |
| 4 | Remove self-hosted Redis resources from module (future cleanup) | K8s StatefulSet code removed | Git revert |

### Key Principles

- **Dual-running by default:** Both systems run simultaneously — no flag to manage
- **SSM-driven switching:** Self-hosted at `/${env}/riai/redis/*`, managed at `/${env}/riai/redis/managed/*` — applications choose which to consume
- **Environment-by-environment:** Sandbox first, then engineering, then production
- **No data migration:** Cache data is ephemeral; no state transfer required

---

## Cost Considerations

### Pricing Model

ElastiCache Serverless charges for two dimensions:

| Dimension | Rate (us-east-1, Valkey) | Unit |
|-----------|--------------------------|------|
| Storage | $0.084 | per GB-hour |
| Compute | $0.0023 | per million ECPUs |

Minimum cache data storage: **100 MB** (Valkey) vs 1 GB (Redis OSS).

### Cost Examples

| Scenario | Storage | Compute | Hourly | Monthly |
|----------|---------|---------|--------|---------|
| Sandbox (1 GB, 10k req/s) | $0.084/hr | $0.083/hr | ~$0.17 | ~$122 |
| Production (12 GB, 50k req/s) | $1.008/hr | $0.414/hr | ~$1.42 | ~$1,022 |

### Cost Comparison vs Current

| Cost Factor | Self-hosted (EKS) | Managed (Serverless) |
|-------------|-------------------|---------------------|
| Compute | EKS node CPU/memory allocation | Included in ECPUs |
| Storage | EBS volumes (gp3) | Included in GB-hours |
| Networking | No cross-AZ charges (single node) | No cross-AZ charges (same AZ endpoints) |
| Operations | SRE team time (patching, monitoring, incidents) | None |
| Scaling | Manual (potential over-provisioning) | Automatic (pay for actual usage) |

---

## Risks & Mitigations

| Risk | Likelihood | Impact | Mitigation |
|------|:---:|:---:|------------|
| Valkey subtle incompatibility | Low | Medium | Extensive testing in sandbox; Valkey 8 passes full Redis test suite |
| Serverless cold start latency | Low | Low | Minimum data storage ensures baseline capacity; monitor P99 latency via CloudWatch |
| Feature flag complexity | Medium | Low | Clean module structure; both resources always deployed, no conditional logic |
| SSM parameter format change | Low | Medium | Same SSM paths maintained; managed endpoint uses same URL format |
| TLS requirement for serverless | Medium | Medium | Ensure all clients support TLS (`rediss://` scheme); test in sandbox first |
| Cost surprise at scale | Low | Medium | Set CloudWatch alarms on ElastiCache costs; review after 30 days in production |

---

## Implementation

### Module Structure

```
aws/redis/
├── main.tf                  # Providers (AWS + K8s), data sources
├── variables.tf             # Self-hosted + managed variables
├── outputs.tf               # Both self-hosted and managed outputs
├── locals.tf                # Naming, tags, endpoint resolution
├── versions.tf              # Required providers
├── ssm-inputs.tf            # EKS, VPC, subnet IDs from upstream
├── ssm-outputs.tf           # Both endpoints published to SSM
├── elasticache-core.tf      # aws_elasticache_serverless_cache + KMS + SG
├── redis-core.tf            # K8s manifests for self-hosted Redis
├── tfvars/
│   ├── base.tfvars
│   ├── sandbox.tfvars
│   └── production.tfvars
└── docs/
    └── managed-redis-design.md  # This document
```

### Key Terraform Resources

Both are always deployed (no conditionals):

```hcl
# Managed ElastiCache Serverless (Valkey 8)
resource "aws_elasticache_serverless_cache" "redis" {
  engine               = "valkey"
  name                 = "${var.environment_name}-riai-redis"
  major_engine_version = "8"

  subnet_ids         = local.resolved_sql_subnet_ids
  security_group_ids = [aws_security_group.elasticache.id]
  kms_key_id         = aws_kms_key.elasticache.arn

  cache_usage_limits {
    data_storage { maximum = var.elasticache_data_storage_max; unit = "GB" }
    ecpu_per_second { maximum = var.elasticache_ecpu_max }
  }
}

# Self-hosted Redis (K8s StatefulSet) - runs in parallel
resource "kubectl_manifest" "redis_statefulset" { ... }
```

### SSM Parameter Paths

Both endpoints are published to SSM simultaneously:

| Path | Value | Purpose |
|------|-------|---------|
| `/${env}/riai/redis/host` | `redis.redis.svc.cluster.local` | Self-hosted endpoint |
| `/${env}/riai/redis/port` | `6379` | Self-hosted port |
| `/${env}/riai/redis/password` | (generated) | Self-hosted password |
| `/${env}/riai/redis/url` | `redis://:pass@host:6379` | Self-hosted connection URL |
| `/${env}/riai/redis/managed/host` | `*.serverless.use1.cache.amazonaws.com` | Managed endpoint |
| `/${env}/riai/redis/managed/port` | `6379` | Managed port |
| `/${env}/riai/redis/managed/url` | `rediss://host:port` | Managed connection URL (TLS) |

Applications switch by updating which SSM path they consume — no infrastructure changes needed.

### Workflow

The existing `ot_redis_aws_deployment.yml` workflow remains the same pipeline. EKS-specific steps (Helm install, kubeconfig) become conditional on the feature flag value.

---

## References

- [AWS ElastiCache Serverless Documentation](https://docs.aws.amazon.com/AmazonElastiCache/latest/dg/serverless.html)
- [Terraform Resource: aws_elasticache_serverless_cache](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/elasticache_serverless_cache)
- [AWS Blog — Building Secure ElastiCache for Valkey with Terraform](https://aws.amazon.com/blogs/database/building-secure-amazon-elasticache-for-valkey-deployments-with-terraform/)
- [ElastiCache Pricing](https://aws.amazon.com/elasticache/pricing/)
- [Valkey Project](https://valkey.io/)
- [RIAI Naming Standards](../../../NAMING_STANDARDS.md)
