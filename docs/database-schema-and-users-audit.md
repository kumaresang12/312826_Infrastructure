# Database Schema & User Audit — Product Modules

This document summarizes the current state of database schema creation and user provisioning
across the 5 product modules (`aws/products/modules/`) and the 6 databases in the infrastructure.

## Product → Database Dependency Matrix

Based on the updated `.github/config/product-matrix.json`:

| Product            | Aurora (direct) | Keycloak (Aurora) | Temporal (Aurora) | Redis | MinIO |
|--------------------|:---------------:|:-----------------:|:-----------------:|:-----:|:-----:|
| Canvas             | ✅              | ✅                | —                 | —     | ✅    |
| Control Tower      | ✅              | ✅                | —                 | ✅    | ✅    |
| Enterprise Memory  | —               | —                 | —                 | —     | ✅    |
| Integration Hub    | ✅              | ✅                | ✅                | —     | —     |
| Marketplace        | ✅              | ✅                | —                 | —     | —     |

---

## Schema Creation Status

### Aurora (PostgreSQL) — `aws/aurora/`

- **Engine:** Aurora PostgreSQL (serverless v2 supported)
- **Default database:** `postgres`
- **Products that depend on it:** Canvas, Control Tower, Integration Hub, Marketplace
- **Schema created per product:** ❌ None
- **Gap:** No product-specific databases, tables, or schemas are created. The Aurora cluster is
  deployed but no product-level data structures exist. Compare with the Audit module
  (`aws/audit/`) which has a full SQL init script creating databases, tables, indexes, and triggers.

### Keycloak (Aurora) — `aws/keycloak/`

- **Database:** `keycloak` (auto-created via init container on Aurora)
- **Schema management:** Keycloak auto-migrates its own schema via Hibernate on startup
- **Products that depend on it:** Canvas, Control Tower, Integration Hub, Marketplace
- **Schema created per product:** ✅ Covered (OIDC clients, not DB schema)
  - Each product registers a public OIDC client + confidential backend client
  - Client roles (manager, viewer) and protocol mappers are created
  - This is Keycloak application-level config, not PostgreSQL schema
- **Gap:** None — Keycloak manages its own schema, and products correctly register their auth config.

### Temporal (Aurora) — `aws/temporal/`

- **Databases:** `temporal`, `temporal_visibility` (on Aurora)
- **Schema management:** Temporal Helm chart runs built-in schema migration jobs
  (`schema.createDatabase`, `schema.setup`, `schema.update` all enabled in `values.postgresql.yaml`)
- **Products that depend on it:** Integration Hub
- **Schema created per product:** ❌ None
- **Gap:** No Integration Hub-specific Temporal namespaces or workflow schemas are created.
  Only the `default` namespace exists.

### Redis — `aws/redis/`

- **Engine:** redis:7-alpine (Kubernetes StatefulSet)
- **Products that depend on it:** Control Tower
- **Schema created per product:** ❌ N/A (key-value store, no schema concept)
- **Gap:** No product-specific keyspaces, DB indexes (Redis DB 0-15), or ACL rules are configured.
  All products share the same Redis instance and default DB 0.

### MinIO — `aws/minio/`

- **Engine:** MinIO Helm chart (standalone or distributed)
- **Products that depend on it:** Canvas, Control Tower, Enterprise Memory
- **Schema created per product:** ❌ None
- **Gap:** No product-specific buckets are created. The `minio_default_buckets` variable exists
  but is not configured per product. All products would share whatever default buckets are set.

---

## User Creation Status

### Aurora (PostgreSQL)

| User | Scope | Created By | Used By |
|------|-------|------------|---------|
| `postgres` (master) | Cluster-wide | `aws/aurora/` — `master_username` variable | Everything (shared) |
| `audit_db_user` | `audit` database only | `aws/audit/` — SQL init script | Audit service only |

- **Per-product users:** ❌ None
- **Gap:** Canvas, Control Tower, Integration Hub, and Marketplace all rely on the shared
  `postgres` master user. No dedicated least-privilege users exist per product.

### Keycloak (Aurora)

| User | Scope | Created By | Used By |
|------|-------|------------|---------|
| `postgresql_user` (shared) | `keycloak` database | `aws/keycloak/` — variable | Keycloak application |

- **Per-product users:** ❌ None (at the PostgreSQL level)
- **Keycloak-level identities:** ✅ Each product creates OIDC clients with service accounts,
  but these are Keycloak application identities, not PostgreSQL database users.

### Temporal (Aurora)

| User | Scope | Created By | Used By |
|------|-------|------------|---------|
| `postgresql_user` (shared) | `temporal` + `temporal_visibility` | `aws/temporal/` — variable | Temporal server |

- **Per-product users:** ❌ None
- **Gap:** Integration Hub uses the same shared Temporal credentials as the Temporal server itself.

### Redis

| User | Scope | Created By | Used By |
|------|-------|------------|---------|
| Single password (no username) | Entire instance | `aws/redis/` — `redis_password` variable | Everything (shared) |

- **Per-product users:** ❌ None
- **Gap:** No Redis ACLs configured. Control Tower (and any future product) shares the same
  password with full access to all keys.

### MinIO

| User | Scope | Created By | Used By |
|------|-------|------------|---------|
| Root user | Full admin | `aws/minio/` — `minio_root_user` variable | Admin only |
| `minio-svc` (service account) | Policy-based | `aws/minio/` — Helm values | All products (shared) |
| `minio-svc-key` (access key) | Tied to `minio-svc` | `aws/minio/` — Helm values | All products (shared) |

- **Per-product users:** ❌ None
- **Gap:** Canvas, Control Tower, and Enterprise Memory all share the same `minio-svc` service
  account and access key. No per-product users, policies, or access keys exist.

---

## Summary

| Database           | Schema per product | Users per product | Status |
|--------------------|:------------------:|:-----------------:|--------|
| Aurora (direct)    | ❌                 | ❌                | Missing — no databases, tables, or users for any product |
| Keycloak (Aurora)  | ✅ (OIDC clients)  | ✅ (OIDC clients) | Covered at Keycloak app level |
| Temporal (Aurora)  | ❌                 | ❌                | Missing — no product-specific namespaces or users |
| Redis              | N/A                | ❌                | Missing — no ACLs or DB index separation |
| MinIO              | ❌ (no buckets)    | ❌                | Missing — no product-specific buckets or access keys |

The only database with proper schema and user isolation is Audit (`aws/audit/`), which serves
as a good reference pattern for what the product modules should implement.
