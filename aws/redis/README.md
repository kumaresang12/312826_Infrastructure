# Redis Module

Infrastructure module that deploys **both** a self-hosted Redis (K8s StatefulSet) and an AWS managed ElastiCache Serverless (Valkey 8) cache in parallel.

The managed ElastiCache is the replacement for the self-hosted Redis. Both run simultaneously during migration. Once all consumers have switched to the managed endpoint, the self-hosted resources will be removed from this module.

## Architecture

```
┌─────────────────────────────────────────────────────────────────────┐
│                         AWS Cloud                                   │
│                                                                     │
│  ┌──────────────────────────┐    ┌───────────────────────────────┐  │
│  │   EKS Cluster            │    │   ElastiCache Serverless      │  │
│  │   ┌──────────────────┐   │    │   (Valkey 8)                  │  │
│  │   │ Redis StatefulSet │   │    │                               │  │
│  │   │ (8-alpine)        │   │    │   • Auto-scaling              │  │
│  │   │                   │   │    │   • KMS encryption at rest    │  │
│  │   │ Port: 6379        │   │    │   • TLS in transit            │  │
│  │   └──────────────────┘   │    │   • Multi-AZ by default       │  │
│  │                          │    │   • Port: 6379                 │  │
│  │   [LEGACY - to remove]   │    │   [NEW - replacement]         │  │
│  └──────────────────────────┘    └───────────────────────────────┘  │
│                                                                     │
│  SSM: /${env}/riai/redis/*       SSM: /${env}/riai/redis/managed/*  │
└─────────────────────────────────────────────────────────────────────┘
```

## Prerequisites

- **EKS cluster** deployed (Foundation pipeline) — for self-hosted Redis
- **VPC and subnets** deployed (Network pipeline) — for managed ElastiCache
- SSM parameters populated by upstream pipelines:
  - `/${env}/riai/eks/cluster_name`
  - `/${env}/riai/network/vpc_id`
  - `/${env}/riai/network/vpc_cidr`
  - `/${env}/riai/network/sql_subnet_ids`

## Quick Start

### Local Deployment

```bash
cd aws/redis

# Initialize
tofu init -backend-config="environments/devops03.tfbackend"

# Plan
tofu plan -var-file="tfvars/base.tfvars" -var-file="tfvars/sandbox.tfvars" \
  -var="environment_name=devops03" -var="aws_region=us-east-1" \
  -var="client_id=riai" -var="product=riai" -var="owner=RI.AI SRE Devops Team"

# Apply
tofu apply -var-file="tfvars/base.tfvars" -var-file="tfvars/sandbox.tfvars" \
  -var="environment_name=devops03" -var="aws_region=us-east-1" \
  -var="client_id=riai" -var="product=riai" -var="owner=RI.AI SRE Devops Team"
```

### GitHub Actions

Run the **OT Redis AWS Deployment** workflow with your target environment and stage.

## Variables

### Common

| Variable | Description | Default |
|----------|-------------|---------|
| `aws_region` | AWS region | — (required) |
| `environment_name` | Environment name (e.g., devops03) | — (required) |
| `environment_type` | Environment type | `sandbox` |
| `client_id` | Client identifier | `""` |
| `store_credentials_in_ssm` | Write credentials to SSM | `true` |

### Self-hosted Redis (K8s)

| Variable | Description | Default |
|----------|-------------|---------|
| `redis_namespace` | K8s namespace | `redis` |
| `redis_image_tag` | Docker image tag | `8-alpine` |
| `redis_password` | Password (empty = auto-generated) | `""` |
| `redis_maxmemory` | Max memory | `256mb` |
| `redis_maxmemory_policy` | Eviction policy | `allkeys-lru` |
| `redis_persistence_size` | PVC size | `5Gi` |
| `redis_network_policy_enabled` | Enable NetworkPolicy | `true` |

### Managed Redis (ElastiCache Serverless)

| Variable | Description | Default |
|----------|-------------|---------|
| `elasticache_major_engine_version` | Valkey engine version | `8` |
| `elasticache_data_storage_max` | Max storage (GB) | `1` |
| `elasticache_ecpu_max` | Max ECPUs/second | `5000` |
| `elasticache_snapshot_retention` | Snapshot retention (days) | `7` |
| `elasticache_daily_snapshot_time` | Daily snapshot time (UTC) | `03:00` |
| `vpn_cidr` | VPN CIDR for security group | `10.100.0.0/16` |

### Environment Limits

| Environment | Storage (GB) | ECPU/s | Snapshot Retention |
|-------------|:---:|:---:|:---:|
| Sandbox | 1 | 1,000 | 1 day |
| Test | 1 | 1,000 | 1 day |
| Development | 2 | 2,000 | 3 days |
| Performance | 10 | 10,000 | 7 days |
| Production | 15 | 15,000 | 7 days |

## SSM Parameter Outputs

### Self-hosted Redis

| Parameter | Description |
|-----------|-------------|
| `/${env}/riai/redis/host` | K8s service DNS |
| `/${env}/riai/redis/headless_host` | Headless service DNS |
| `/${env}/riai/redis/port` | Port (6379) |
| `/${env}/riai/redis/password` | Auth password |
| `/${env}/riai/redis/url` | `redis://:pass@host:6379` |
| `/${env}/riai/redis/namespace` | K8s namespace |

### Managed Redis (ElastiCache)

| Parameter | Description |
|-----------|-------------|
| `/${env}/riai/redis/managed/host` | ElastiCache endpoint address |
| `/${env}/riai/redis/managed/port` | ElastiCache port |
| `/${env}/riai/redis/managed/url` | `rediss://host:port` (TLS) |

## Migration Guide

1. **Deploy** — Run the pipeline. Both self-hosted and managed are provisioned.
2. **Test** — Connect to the managed endpoint from a test app using `/${env}/riai/redis/managed/url`.
3. **Switch consumers** — Update application configs to read from the `managed/*` SSM paths instead of the self-hosted paths.
4. **Validate** — Monitor both endpoints. Confirm managed is handling all traffic.
5. **Decommission** — Remove self-hosted resources from this module in a future PR.

## Connecting to Managed ElastiCache

```python
# Python example (redis-py)
import redis

# TLS connection to ElastiCache Serverless
r = redis.Redis.from_url("rediss://<endpoint>:6379", ssl=True)
r.ping()
```

```javascript
// Node.js example (ioredis)
const Redis = require('ioredis');
const client = new Redis({ host: '<endpoint>', port: 6379, tls: {} });
```

**Note:** ElastiCache Serverless always requires TLS (`rediss://` scheme). Ensure your clients support TLS connections.

## Design Document

See [docs/managed-redis-design.md](docs/managed-redis-design.md) for the full decision document covering options analysis, architecture, cost estimates, and migration strategy.
