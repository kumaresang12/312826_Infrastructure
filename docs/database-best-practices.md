# Database Best Practices Guide

This guide defines the standards for how product teams interact with the shared database
infrastructure. All databases are shared across products â€” proper isolation through schemas,
dedicated users, and access controls is mandatory.

**Key principle:** Database credential generation and storage is managed through Terraform
(`aws/products/modules/<product>/`). Schema and user creation is handled by Helm chart
init jobs in each product's deployment, following the existing Audit module pattern.
Developers MUST NOT manually create schemas, users, or modify permissions. Changes to
database bootstrapping go through the product's Helm chart, and credential changes go
through Terraform.

---

## Architecture Overview

All products share a single instance of each database:

```mermaid
graph TB
    subgraph Aurora["Aurora PostgreSQL (Single Cluster)"]
        keycloak_db["keycloak (db)"]
        temporal_db["temporal (db)"]
        temporal_vis_db["temporal_visibility (db)"]
        audit_db["audit (db)"]
        postgres_db["postgres (db)"]

        subgraph ProductSchemas["Product Schemas (in postgres db)"]
            canvas_schema["canvas schema"]
            ct_schema["control_tower schema"]
            ih_schema["integration_hub schema"]
            mp_schema["marketplace schema"]
        end
    end

    subgraph SharedServices["Shared Data Stores"]
        redis["Redis (Single Instance)"]
        minio["MinIO (Single Instance)"]
        milvus["Milvus (Single Instance)"]
    end
```

```mermaid
graph LR
    subgraph Products
        canvas["Canvas"]
        ct["Control Tower"]
        em["Enterprise Memory"]
        ih["Integration Hub"]
        mp["Marketplace"]
    end

    subgraph Databases
        aurora["Aurora PostgreSQL"]
        keycloak["Keycloak (Aurora)"]
        temporal["Temporal (Aurora)"]
        redis["Redis"]
        minio["MinIO"]
    end

    canvas --> aurora
    canvas --> keycloak
    canvas --> minio

    ct --> aurora
    ct --> keycloak
    ct --> redis
    ct --> minio

    em --> minio

    ih --> aurora
    ih --> keycloak
    ih --> temporal

    mp --> aurora
    mp --> keycloak
```

---

## 1. Aurora PostgreSQL

### 1.1 Schema-Per-Product Isolation

Each product MUST have its own PostgreSQL schema within the shared `postgres` database.
Do NOT use the `public` schema for product data.

**Required schemas:**

| Product            | Schema Name          |
|--------------------|----------------------|
| Canvas             | `canvas`             |
| Control Tower      | `control_tower`      |
| Enterprise Memory  | `ent_memory`         |
| Integration Hub    | `integration_hub`    |
| Marketplace        | `marketplace`        |

**Why schemas instead of separate databases:**
- Shared Aurora cluster means cross-database queries are not possible in PostgreSQL
- Schemas provide logical isolation within the same database
- Easier connection management â€” one connection string, different `search_path`
- Simpler backup and restore at the cluster level

### 1.2 User-Per-Product Isolation

Each product MUST have a dedicated PostgreSQL user. Products MUST NOT use the `postgres`
master user for application access.

**Required users:**

| Product            | Username               | Access                          |
|--------------------|------------------------|---------------------------------|
| Canvas             | `canvas_svc`           | Full access to `canvas` schema  |
| Control Tower      | `control_tower_svc`    | Full access to `control_tower` schema |
| Enterprise Memory  | `ent_memory_svc`       | Full access to `ent_memory` schema |
| Integration Hub    | `integration_hub_svc`  | Full access to `integration_hub` schema |
| Marketplace        | `marketplace_svc`      | Full access to `marketplace` schema |

### 1.3 Schema and User Provisioning

Schema and user creation follows the Helm chart init job pattern, consistent with how
Audit (`aws/audit/`), Keycloak (`aws/keycloak/`), and Temporal (`aws/temporal/`) handle
their database bootstrapping today.

**Existing reference implementations in this repo:**

| Service | Pattern | Location |
|---------|---------|----------|
| Audit | Kubernetes Job via `kubectl_manifest` | `aws/audit/audit-core.tf` â†’ `aws/audit/audit-config/audit-db-init-job.yaml` + `audit-db-init-script.yaml` |
| Keycloak | Init container in Deployment | `aws/keycloak/keycloak-config/keycloak-deployment-aurora.yaml` |
| Temporal | Helm chart built-in schema jobs | `aws/temporal/values.postgresql.yaml` (`schema.createDatabase`, `schema.setup`, `schema.update`) |

The Audit module is the most complete reference â€” it uses a Kubernetes Job that:
1. Waits for PostgreSQL to be available
2. Creates the database if it doesn't exist
3. Runs an init SQL script that creates the user, grants, and tables

**Responsibility split:**

```mermaid
graph LR
    subgraph Terraform["Terraform (aws/products/modules/<product>/)"]
        creds["Generate password (random_password)"]
        ssm["Store credentials in SSM"]
        k8s_secret["Create K8s secret with credentials"]
    end

    subgraph HelmInitJob["Helm Chart Init Job (product repo)"]
        create_schema["CREATE SCHEMA IF NOT EXISTS"]
        create_user["CREATE USER with password from K8s secret"]
        grants["GRANT privileges on schema"]
        search_path["SET search_path on user"]
    end

    subgraph AppMigrations["Application Startup (product repo)"]
        tables["CREATE TABLE via migration tool"]
        indexes["CREATE INDEX"]
        constraints["ADD constraints, triggers"]
    end

    creds --> k8s_secret
    k8s_secret --> HelmInitJob
    HelmInitJob --> AppMigrations
```

**What Terraform manages (in `aws/products/modules/<product>/`):**
- Password generation (`random_password` resource)
- Credential storage in SSM Parameter Store (`SecureString`)
- Kubernetes secret creation for the product namespace

**What the Helm chart init job manages (in the product's Helm chart):**
- PostgreSQL schema creation
- Dedicated service user creation
- Schema-scoped grants and default privileges
- `search_path` configuration on the user

**What developers manage (in the product application):**
- Table creation, indexes, constraints via migration tool
- Application data and queries

**Terraform module structure per product (target state):**

```
aws/products/modules/<product>/
â”œâ”€â”€ main.tf                    # Keycloak OIDC clients (existing)
â”œâ”€â”€ db-credentials.tf          # Password generation + SSM + K8s secret
â”œâ”€â”€ redis-init.tf              # Redis ACL user (if product uses Redis)
â”œâ”€â”€ minio-init.tf              # MinIO bucket + user (if product uses MinIO)
â”œâ”€â”€ outputs.tf
â””â”€â”€ variables.tf
```

**Terraform resource pattern (in `db-credentials.tf`):**

```hcl
# Generate password for the product DB user
resource "random_password" "db_password" {
  length           = 24
  special          = true
  override_special = "!#$%&*()-_=+[]{}:?"
}

# Store credentials in SSM
resource "aws_ssm_parameter" "db_username" {
  name  = "/${var.environment_name}/riai/<product>/aurora/username"
  type  = "SecureString"
  value = "<product>_svc"
}

resource "aws_ssm_parameter" "db_password" {
  name  = "/${var.environment_name}/riai/<product>/aurora/password"
  type  = "SecureString"
  value = random_password.db_password.result
}

# K8s secret for the Helm chart init job and application to consume
resource "kubernetes_secret" "db_credentials" {
  metadata {
    name      = "<product>-db-credentials"
    namespace = var.product_namespace
  }
  data = {
    username = "<product>_svc"
    password = random_password.db_password.result
  }
}
```

**Helm chart init job pattern (in the product's Helm chart, NOT in Terraform):**

The product's Helm chart includes a Kubernetes Job (or init container) that runs
before the application starts. It uses the Aurora admin credentials to bootstrap
the schema and product user, following the Audit module pattern:

```yaml
# Example: init job in the product Helm chart
apiVersion: batch/v1
kind: Job
metadata:
  name: <product>-db-init
  annotations:
    "helm.sh/hook": pre-install,pre-upgrade
    "helm.sh/hook-weight": "-5"
    "helm.sh/hook-delete-policy": hook-succeeded
spec:
  template:
    spec:
      restartPolicy: OnFailure
      containers:
        - name: db-init
          image: postgres:15-alpine
          env:
            - name: PGHOST
              valueFrom:
                secretKeyRef:
                  name: aurora-admin-secret
                  key: host
            - name: PGUSER
              valueFrom:
                secretKeyRef:
                  name: aurora-admin-secret
                  key: username
            - name: PGPASSWORD
              valueFrom:
                secretKeyRef:
                  name: aurora-admin-secret
                  key: password
            - name: PRODUCT_USER
              valueFrom:
                secretKeyRef:
                  name: <product>-db-credentials
                  key: username
            - name: PRODUCT_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: <product>-db-credentials
                  key: password
          command:
            - /bin/sh
            - -c
            - |
              psql -d postgres -f /scripts/init.sql
          volumeMounts:
            - name: init-script
              mountPath: /scripts
      volumes:
        - name: init-script
          configMap:
            name: <product>-db-init-script
```

**Reference SQL executed by the init job (`init.sql`):**

```sql
-- 1. Create the product schema
CREATE SCHEMA IF NOT EXISTS <product_schema>;

-- 2. Create the product user (password from K8s secret env var)
DO $$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = :'PRODUCT_USER') THEN
    EXECUTE format('CREATE USER %I WITH PASSWORD %L', :'PRODUCT_USER', :'PRODUCT_PASSWORD');
  ELSE
    EXECUTE format('ALTER USER %I WITH PASSWORD %L', :'PRODUCT_USER', :'PRODUCT_PASSWORD');
  END IF;
END
$$;

-- 3. Grant schema access
GRANT CONNECT ON DATABASE postgres TO <product_user>;
GRANT USAGE ON SCHEMA <product_schema> TO <product_user>;
GRANT CREATE ON SCHEMA <product_schema> TO <product_user>;

-- 4. Grant table/sequence permissions within the schema
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA <product_schema> TO <product_user>;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA <product_schema> TO <product_user>;

-- 5. Set default privileges for future objects
ALTER DEFAULT PRIVILEGES IN SCHEMA <product_schema>
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO <product_user>;
ALTER DEFAULT PRIVILEGES IN SCHEMA <product_schema>
  GRANT USAGE, SELECT ON SEQUENCES TO <product_user>;

-- 6. Restrict the user's search_path to their schema only
ALTER USER <product_user> SET search_path TO <product_schema>;

-- 7. Revoke access to public schema
REVOKE ALL ON SCHEMA public FROM <product_user>;
```

### 1.4 Connection String Convention

Products receive their credentials via Kubernetes secrets (created by Terraform).
The `search_path` is set at the user level by the Helm init job, so it applies
automatically on every connection. No application-side configuration needed.

```
postgresql://<product_user>:<password>@<aurora_endpoint>:5432/postgres?sslmode=require
```

The user's `search_path` is already set to `<product_schema>` by the init job, so all
unqualified table references resolve to the product's schema automatically.

### 1.5 Migration Management (Developer Responsibility)

The Helm init job bootstraps the empty schema and user. From there, developers own the
schema evolution:

- Use a migration tool (Flyway, Liquibase, golang-migrate, Alembic, etc.)
- Migration scripts MUST explicitly reference the product schema: `CREATE TABLE <schema>.table_name`
- Run migrations using the product's dedicated `<product>_svc` user, never the `postgres` master
- Store migration scripts in the product's own repository, not in the infrastructure repo
- Migrations run as part of the application deployment (init container or CI/CD step)
- Every migration MUST have a corresponding rollback script

### 1.6 Cross-Product Data Access

- Products MUST NOT directly query another product's schema
- If cross-product data is needed, use APIs or event-driven patterns (Kafka)
- Read-only cross-schema access can be granted via Terraform if justified, by adding
  explicit grants in the product's `db-init.tf`
- Any cross-schema grant must be documented and approved by the infrastructure team

---

## 2. Keycloak (Aurora)

Keycloak manages its own database schema automatically via Hibernate.

### 2.1 Rules

- Products MUST NOT create tables or modify data directly in the `keycloak` database
- All Keycloak interaction happens through the Keycloak Admin API or Terraform Keycloak provider
- Product modules correctly register OIDC clients via Terraform â€” this is the approved pattern

### 2.2 Keycloak User Isolation (Terraform-Managed)

| User | Purpose | Managed By | Current State |
|------|---------|------------|---------------|
| `postgres` (master) | Should NOT be used by Keycloak | â€” | âš ï¸ Currently shared |
| `keycloak_svc` (dedicated) | Keycloak application access | `aws/keycloak/` Terraform | âŒ Not yet created |

Terraform in `aws/keycloak/` will create a dedicated `keycloak_svc` user with access
limited to the `keycloak` database only. The Keycloak deployment will be updated to
use this user instead of the master credentials.

---

## 3. Temporal (Aurora)

Temporal manages its own schema via Helm chart migration jobs.

### 3.1 Rules

- Products MUST NOT create tables in the `temporal` or `temporal_visibility` databases
- Temporal schema is managed by the Temporal Helm chart (`schema.setup` and `schema.update`)
- Product interaction with Temporal is through the Temporal SDK (gRPC), not SQL

### 3.2 Temporal User Isolation (Terraform-Managed)

| User | Purpose | Managed By | Current State |
|------|---------|------------|---------------|
| `postgres` (master) | Should NOT be used by Temporal | â€” | âš ï¸ Currently shared |
| `temporal_svc` (dedicated) | Temporal server access | `aws/temporal/` Terraform | âŒ Not yet created |

Terraform in `aws/temporal/` will create a dedicated `temporal_svc` user with access
limited to the `temporal` and `temporal_visibility` databases.

### 3.3 Temporal Namespaces (Terraform-Managed)

- Each product that uses Temporal gets a dedicated namespace provisioned by Terraform
- Integration Hub: `integration-hub` namespace
- Do not use the `default` namespace for production workloads
- Namespace creation is configured via the Temporal Helm chart `server.config.namespaces` values

---

## 4. Redis

### 4.1 Database Index Isolation (Terraform-Managed)

Redis supports 16 logical databases (DB 0â€“15). Terraform assigns a dedicated DB index per product:

| Product        | Redis DB Index | Managed By | Purpose |
|----------------|:--------------:|------------|---------|
| Control Tower  | `1`            | `aws/products/modules/control-tower/redis-init.tf` | Caching, sessions |
| (reserved)     | `2â€“15`         | â€” | Future products |
| (default)      | `0`            | â€” | Do not use for products |

### 4.2 Key Naming Convention

All Redis keys MUST be prefixed with the product name to avoid collisions:

```
<product>:<entity>:<id>
```

Examples:
```
control_tower:session:abc123
control_tower:cache:dashboard:tenant-1
```

### 4.3 User Isolation via Redis ACLs (Terraform-Managed)

Redis 7 supports ACLs. Terraform provisions a dedicated ACL user per product in the
Redis config (`aws/redis/redis-config/configmap.yaml`):

| Product        | Redis User           | Permissions |
|----------------|----------------------|-------------|
| Control Tower  | `control_tower_svc`  | Access to `control_tower:*` keys, DB 1 only |

**Current state:** âŒ Single shared password, no ACLs configured.

**Target ACL rule (provisioned by Terraform):**

```
user control_tower_svc on ><password> ~control_tower:* &* +@all -@dangerous
```

---

## 5. MinIO (Object Storage)

### 5.1 Bucket-Per-Product Isolation (Terraform-Managed)

Each product gets dedicated bucket(s) provisioned by Terraform in the product module's
`minio-init.tf`:

| Product            | Bucket Name(s)                    | Managed By | Purpose |
|--------------------|-----------------------------------|------------|---------|
| Canvas             | `canvas-assets`, `canvas-uploads` | `aws/products/modules/canvas/minio-init.tf` | User uploads, generated assets |
| Control Tower      | `control-tower-data`              | `aws/products/modules/control-tower/minio-init.tf` | Reports, exports |
| Enterprise Memory  | `enterprise-memory-store`         | `aws/products/modules/enterprise-memory/minio-init.tf` | Memory/knowledge storage |

> Bucket names are examples â€” product teams define their requirements, SRE implements in Terraform.

### 5.2 User-Per-Product Isolation (Terraform-Managed)

Terraform creates a dedicated MinIO service account per product with a scoped IAM-style policy:

| Product            | MinIO User          | Policy |
|--------------------|---------------------|--------|
| Canvas             | `canvas-svc`        | Read/write to `canvas-*` buckets only |
| Control Tower      | `control-tower-svc` | Read/write to `control-tower-*` buckets only |
| Enterprise Memory  | `em-svc`            | Read/write to `enterprise-memory-*` buckets only |

**Current state:** âŒ Single shared `minio-svc` user with a single access key for all products.

**Target MinIO policy per product (provisioned by Terraform):**

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:ListBucket"],
      "Resource": [
        "arn:aws:s3:::<product>-*",
        "arn:aws:s3:::<product>-*/*"
      ]
    }
  ]
}
```

### 5.3 Naming Convention

```
<product>-<purpose>[-<environment>]
```

Examples: `canvas-uploads`, `control-tower-exports-dev`

---

## 6. General Rules (All Databases)

### 6.1 Credential Management (Terraform-Managed)

- All database passwords are generated by Terraform (`random_password` resource)
- Credentials are stored in AWS SSM Parameter Store (`SecureString`) by Terraform
- Kubernetes secrets are created by Terraform for Helm init jobs and application pods to consume
- SSM path convention: `/<environment>/riai/<product>/<database>/<key>`
- Example: `/sandbox01/riai/canvas/aurora/password`
- Credentials MUST NOT be hardcoded in application code, Helm values, or ConfigMaps
- Credential rotation is handled by re-running the Terraform module with a new password

### 6.2 Connection Pooling

- Applications MUST use connection pooling (PgBouncer, HikariCP, etc.)
- Max connections per product should be capped to prevent one product from exhausting the pool
- Recommended limits per product on Aurora: 20â€“50 connections depending on workload

### 6.3 SSL/TLS

- All database connections MUST use SSL/TLS
- Aurora: `sslmode=require` minimum, `sslmode=verify-full` for production
- Redis: Enable TLS if supported by the deployment
- MinIO: HTTPS only in production

### 6.4 Naming Conventions Summary

| Database | Convention | Example | Managed By |
|----------|-----------|---------|------------|
| Aurora schema | `<product>` (snake_case) | `canvas`, `control_tower` | Terraform |
| Aurora user | `<product>_svc` | `canvas_svc` | Terraform |
| Aurora tables | `<product_schema>.<table_name>` | `canvas.workflows` | App migrations |
| Redis keys | `<product>:<entity>:<id>` | `control_tower:session:abc` | Application |
| Redis user | `<product>_svc` | `control_tower_svc` | Terraform |
| MinIO buckets | `<product>-<purpose>` | `canvas-uploads` | Terraform |
| MinIO user | `<product>-svc` | `canvas-svc` | Terraform |
| SSM params | `/<env>/riai/<product>/<db>/<key>` | `/prod/riai/canvas/aurora/password` | Terraform |

---

## 7. Responsibility Matrix

```mermaid
graph TD
    subgraph Terraform["Terraform (SRE/Infrastructure)"]
        passwords["Generate DB passwords"]
        ssm["Store credentials in SSM"]
        k8s_secrets["Create K8s secrets"]
        buckets["Create MinIO buckets"]
        acls["Configure Redis ACLs"]
    end

    subgraph HelmInitJob["Helm Chart Init Jobs (Product Repo)"]
        schema["Create PostgreSQL schemas"]
        users["Create dedicated DB users"]
        grants["Configure grants & privileges"]
        temporal_ns["Create Temporal namespaces"]
    end

    subgraph Developers["Developers (Product Teams)"]
        migrations["Run schema migrations (tables, indexes)"]
        app_code["Application code & queries"]
        conn_pool["Configure connection pooling"]
        key_naming["Follow Redis key naming conventions"]
        obj_naming["Follow MinIO object naming conventions"]
    end

    passwords --> k8s_secrets
    k8s_secrets --> HelmInitJob
    schema --> migrations
    users --> app_code
    ssm --> app_code
    k8s_secrets --> app_code
    buckets --> obj_naming
    acls --> key_naming
```

---

## 8. Implementation Priority

1. **Aurora schemas + users per product** -- highest priority, 4 products need this (Helm init jobs + Terraform for credentials)
2. **Keycloak dedicated user** -- stop using master credentials (Terraform)
3. **Temporal dedicated user** -- stop using master credentials (Terraform)
4. **MinIO per-product buckets + users** -- 3 products need this (Terraform)
5. **Redis ACLs** -- 1 product currently, but good to set up early (Terraform)
6. **Temporal namespaces** -- Integration Hub needs a dedicated namespace (Terraform)

Credential generation and storage is handled by Terraform. Schema and user bootstrapping
is handled by Helm chart init jobs in each product's deployment. Developers receive
credentials via K8s secrets and can begin running their application migrations once
the infrastructure and init jobs have run.
