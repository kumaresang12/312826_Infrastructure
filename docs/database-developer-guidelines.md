# Database Developer Guidelines

These guidelines define the rules and conventions developers must follow when interacting
with the shared database infrastructure. This document is intended to be consumed as AI
context (steering file) to enforce consistent database practices across all product teams.

---

## 0. Schema and User Isolation Model

All databases are shared across products. Each product gets its own isolated schema and
dedicated service user. This is non-negotiable.

### 0.1 Aurora PostgreSQL — Schema Per Product

All products share a single Aurora PostgreSQL cluster. Each product has a dedicated schema
within the `postgres` database and a dedicated service user scoped to that schema.

| Product            | Schema           | Service User         | Access Scope |
|--------------------|------------------|----------------------|--------------|
| Canvas             | `canvas`         | `canvas_svc`         | Full CRUD on `canvas` schema only |
| Control Tower      | `control_tower`  | `control_tower_svc`  | Full CRUD on `control_tower` schema only |
| Enterprise Memory  | `ent_memory`     | `ent_memory_svc`     | Full CRUD on `ent_memory` schema only |
| Integration Hub    | `integration_hub` | `integration_hub_svc` | Full CRUD on `integration_hub` schema only |
| Marketplace        | `marketplace`    | `marketplace_svc`    | Full CRUD on `marketplace` schema only |

Other Aurora databases (managed by their own services, not by products):

| Database              | Managed By | Service User    | Notes |
|-----------------------|------------|-----------------|-------|
| `keycloak`            | Keycloak (auto-migration) | `keycloak_svc` | Products interact via Keycloak API/Terraform only |
| `temporal` / `temporal_visibility` | Temporal Helm chart | `temporal_svc` | Products interact via Temporal SDK (gRPC) only |
| `audit`               | Audit init job | `audit_svc` | Products emit events via Kafka, never write directly |

**Rules:**
- Products MUST use their dedicated `<product>_svc` user. Never the `postgres` master user
- Products MUST create all tables within their own schema. Never in `public` or another product's schema
- The `search_path` is set to the product schema at the user level, so unqualified table names resolve correctly
- Cross-schema queries are forbidden. Use APIs or Kafka for cross-product data access

### 0.2 Redis — DB Index and ACL Per Product

Each product gets a dedicated Redis DB index and ACL user:

| Product           | Redis DB Index | ACL User              | Key Pattern |
|-------------------|:--------------:|-----------------------|-------------|
| Control Tower     | `1`            | `control_tower_svc`   | `control_tower:*` |
| Canvas            | `2`            | `canvas_svc`          | `canvas:*` |
| Integration Hub   | `3`            | `integration_hub_svc` | `integration_hub:*` |
| Marketplace       | `4`            | `marketplace_svc`     | `marketplace:*` |

> **Note:** Additional products will be assigned DB indexes as they onboard. Contact the infrastructure team to request an allocation.

**Rules:**
- All keys MUST be prefixed with the product name: `<product>:<entity>:<id>`
- Products can only access their assigned DB index
- DB 0 is reserved and must not be used by any product

### 0.3 MinIO — Bucket and User Per Product

Each product gets dedicated bucket(s) and a scoped service account:

| Product            | Bucket(s)                         | MinIO User          | Policy Scope |
|--------------------|-----------------------------------|---------------------|--------------|
| Canvas             | `canvas-assets`, `canvas-uploads` | `canvas-svc`        | `canvas-*` buckets only |
| Control Tower      | `control-tower-data`              | `control-tower-svc` | `control-tower-*` buckets only |
| Enterprise Memory  | `enterprise-memory-store`         | `em-svc`            | `enterprise-memory-*` buckets only |

**Rules:**
- Products can only read/write to their own buckets
- Bucket names follow `<product>-<purpose>` convention
- Products MUST NOT use the shared `minio-svc` root service account

### 0.4 Provisioning Responsibility

- **Terraform** generates passwords, stores them in SSM, and creates K8s secrets
- **Helm chart init jobs** create the PostgreSQL schema, user, and grants (following the Audit module pattern in `aws/audit/`)
- **Developers** own table migrations, application code, and queries using the provisioned user

See `docs/database-best-practices.md` for the full provisioning details, Terraform patterns,
and Helm init job templates.

---

## 1. Schema Design

### 1.1 Table Naming

- Use snake_case for all table and column names
- Use plural nouns for table names: `users`, `audit_events`, `workflow_runs`
- Prefix with the domain entity, not the product name (the schema already provides product scope)
- Junction/join tables: `<table_a>_<table_b>` in alphabetical order: `roles_users`
- Avoid reserved SQL keywords as names (`user`, `order`, `group`). If unavoidable, always quote them

### 1.2 Column Types

- Primary keys: use `UUID` (via `gen_random_uuid()`), not `SERIAL`/`BIGSERIAL`
  - UUIDs avoid enumeration attacks, work across distributed systems, and don't leak row counts
  - Exception: high-throughput append-only tables where UUID index fragmentation is a concern
- Timestamps: always use `TIMESTAMPTZ`, never `TIMESTAMP`
  - `TIMESTAMPTZ` stores in UTC and converts on read based on session timezone
  - `TIMESTAMP` silently drops timezone info and causes bugs across regions
- Booleans: use `BOOLEAN`, not integer flags
- Money/currency: use `NUMERIC(precision, scale)`, never `FLOAT` or `DOUBLE PRECISION`
- JSON data: use `JSONB`, never `JSON`
  - `JSONB` supports indexing (GIN), is stored in decomposed binary format, and is faster to query
  - Limit JSONB usage to truly dynamic/schemaless data. If you query a field frequently, promote it to a proper column
- Text: use `TEXT` for unbounded strings, `VARCHAR(n)` only when a hard limit is meaningful
- Enums: prefer `VARCHAR` with `CHECK` constraints over PostgreSQL `ENUM` types
  - `ENUM` types require `ALTER TYPE` to add values, which can be painful in migrations

### 1.3 Constraints and Naming

- Every constraint must be explicitly named (don't rely on auto-generated names):
  - Primary key: `pk_<table>`
  - Foreign key: `fk_<table>_<referenced_table>_<column>`
  - Unique: `uq_<table>_<columns>`
  - Check: `chk_<table>_<description>`
  - Index: `idx_<table>_<columns>`
- Foreign keys: always define `ON DELETE` behavior explicitly (`CASCADE`, `SET NULL`, or `RESTRICT`)
- Use deferred constraints (`DEFERRABLE INITIALLY DEFERRED`) only for circular references or bulk imports
- NOT NULL by default. Make columns nullable only when there's a clear business reason

### 1.4 Soft Deletes vs Hard Deletes

- Default to soft deletes for user-facing data: add `deleted_at TIMESTAMPTZ DEFAULT NULL`
- Hard deletes are acceptable for:
  - Ephemeral data (cache entries, temp records)
  - GDPR/compliance-driven data removal (after soft delete + retention period)
  - Append-only audit tables (these should never be deleted at all)
- When using soft deletes:
  - Add a partial index: `CREATE INDEX idx_<table>_active ON <table>(...) WHERE deleted_at IS NULL`
  - All queries must filter `WHERE deleted_at IS NULL` unless explicitly querying deleted records
  - Consider a view: `CREATE VIEW <table>_active AS SELECT * FROM <table> WHERE deleted_at IS NULL`

---

## 2. Query and Performance

### 2.1 Indexing Strategy

- Every foreign key column must have an index
- Create indexes based on actual query patterns, not speculative ones
- Composite index column order matters: put equality conditions first, range conditions last
  - Good: `CREATE INDEX idx_events_tenant_type_ts ON events(tenant_id, event_type, timestamp)`
  - The query `WHERE tenant_id = ? AND event_type = ? AND timestamp > ?` uses all three columns
- Use partial indexes to reduce index size when queries always filter on a condition:
  - `CREATE INDEX idx_orders_pending ON orders(created_at) WHERE status = 'pending'`
- Use GIN indexes for JSONB columns: `CREATE INDEX idx_payload ON events USING GIN (payload jsonb_path_ops)`
- Avoid over-indexing: each index adds write overhead and storage. Remove unused indexes periodically
- Use `pg_stat_user_indexes` to identify unused indexes:
  ```sql
  SELECT indexrelname, idx_scan FROM pg_stat_user_indexes WHERE idx_scan = 0 ORDER BY pg_relation_size(indexrelid) DESC;
  ```

### 2.2 Query Performance

- Never use `SELECT *` in application code. Always list specific columns
- Use `EXPLAIN ANALYZE` to verify query plans before deploying new queries:
  ```sql
  EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT) SELECT ... FROM ... WHERE ...;
  ```
- Watch for sequential scans on large tables. If `Seq Scan` appears on a table with >10k rows, add an index
- Pagination: use cursor-based pagination, not `OFFSET`
  - Bad: `SELECT * FROM events ORDER BY created_at LIMIT 20 OFFSET 1000` (scans 1020 rows)
  - Good: `SELECT * FROM events WHERE created_at > :last_seen ORDER BY created_at LIMIT 20`
- Avoid `COUNT(*)` on large tables. Use `pg_class.reltuples` for approximate counts:
  ```sql
  SELECT reltuples::bigint FROM pg_class WHERE relname = 'events';
  ```
- Use `EXISTS` instead of `COUNT` when checking for presence:
  - Bad: `SELECT COUNT(*) FROM users WHERE email = ?` then check > 0
  - Good: `SELECT EXISTS(SELECT 1 FROM users WHERE email = ?)`

### 2.3 Connection Pooling

- All applications MUST use connection pooling (PgBouncer, HikariCP, SQLAlchemy pool, etc.)
- Recommended pool sizing per product:
  - Min idle connections: 2-5
  - Max connections: 20-50 (depends on workload)
  - Idle timeout: 300 seconds (5 minutes)
  - Max lifetime: 1800 seconds (30 minutes)
- Formula for max connections: `connections = core_count * 2`
  - The classic formula `(core_count * 2) + effective_spindle_count` is for spinning disks; Aurora uses SSDs, so spindle count is irrelevant
  - For Aurora Serverless, start with 20 and scale based on monitoring
- Each product's pool is capped independently to prevent one product from exhausting the cluster
- Aurora max connections is determined by instance size. Monitor `numbackends` in `pg_stat_database`

### 2.4 Slow Query Monitoring

- Aurora parameter group sets `log_min_duration_statement = 1000` (1 second)
- Any query exceeding 1 second is logged to CloudWatch
- Developers must:
  - Review slow query logs during development and load testing
  - Add indexes or optimize queries that consistently appear in slow logs
  - Report persistent slow queries (>5 seconds) to the infrastructure team
- Use `pg_stat_statements` extension to identify top queries by total time:
  ```sql
  SELECT query, calls, mean_exec_time, total_exec_time
  FROM pg_stat_statements
  ORDER BY total_exec_time DESC
  LIMIT 20;
  ```

**pg_stat_statements Setup (DBA-managed):**
The `pg_stat_statements` extension requires cluster-level configuration:
1. Add `pg_stat_statements` to `shared_preload_libraries` in the Aurora parameter group
2. Apply the parameter group (requires cluster reboot)
3. Run `CREATE EXTENSION IF NOT EXISTS pg_stat_statements` in each database

This is pre-configured in all environments. If you don't see data, contact the infrastructure team.

---

## 3. Data Integrity

### 3.1 Transaction Isolation Levels

- Default isolation level: `READ COMMITTED` (PostgreSQL default). Suitable for most operations
- Use `SERIALIZABLE` only when:
  - Financial transactions or balance updates
  - Inventory/stock management with concurrent writes
  - Any operation where phantom reads would cause data corruption
- Use advisory locks for application-level coordination:
  ```sql
  SELECT pg_advisory_lock(hashtext('process-tenant-' || :tenant_id));
  -- do work
  SELECT pg_advisory_unlock(hashtext('process-tenant-' || :tenant_id));
  ```
- Never hold transactions open for extended periods. Keep transaction duration under 5 seconds
- Set a lock timeout to prevent DDL from blocking queries indefinitely:
  ```sql
  SET lock_timeout = '5s';  -- Fail if lock cannot be acquired within 5 seconds
  ```

### 3.2 Locking Patterns

- Default to optimistic locking for most use cases:
  - Add a `version INT NOT NULL DEFAULT 1` column
  - Update with: `UPDATE ... SET version = version + 1 WHERE id = ? AND version = ?`
  - If 0 rows affected, the record was modified concurrently -- retry or fail
- Use pessimistic locking (`SELECT ... FOR UPDATE`) only when:
  - Conflict rate is very high (>10% of operations)
  - The cost of retry is higher than the cost of waiting
  - Always use `FOR UPDATE SKIP LOCKED` for queue-like patterns to avoid blocking
- Never use `LOCK TABLE` in application code

### 3.3 Data Validation

- Enforce critical constraints at the database level (defense in depth):
  - NOT NULL for required fields
  - CHECK constraints for value ranges and enums
  - UNIQUE constraints for natural keys
  - Foreign keys for referential integrity
- Application-level validation handles:
  - Business logic validation (e.g., "end date must be after start date" with complex rules)
  - User-facing error messages
  - Input sanitization
- Both layers must agree. If the DB has a CHECK constraint, the application should validate
  the same rule before sending the query (to provide better error messages)

---

## 4. Schema Migrations

### 4.1 Migration Tool

- Each product chooses its own migration tool (Flyway, Liquibase, golang-migrate, Alembic, etc.)
- Migrations run as an init container or pre-deploy CI/CD step, using the product's `<product>_svc` user
- Never run migrations as the `postgres` master user from application code

### 4.2 Migration Rules

- Every migration MUST have a corresponding rollback/down script
- Migrations must be idempotent: use `IF NOT EXISTS`, `IF EXISTS` guards
- One logical change per migration file. Don't bundle unrelated changes
- Migration files are numbered sequentially or timestamped: `V001__create_users_table.sql`
- All DDL must explicitly reference the product schema: `CREATE TABLE canvas.workflows (...)`

### 4.3 Zero-Downtime Migrations

- Never rename a column directly. Instead:
  1. Add the new column
  2. Deploy code that writes to both columns
  3. Backfill the new column
  4. Deploy code that reads from the new column
  5. Drop the old column
- Never add a NOT NULL column without a DEFAULT value to an existing table
- Never drop a column that's still referenced by running application code
- Large data migrations (backfills) must run in batches:
  ```sql
  UPDATE events SET new_col = old_col WHERE id IN (SELECT id FROM events WHERE new_col IS NULL LIMIT 1000);
  ```
- Adding an index on a large table: use `CREATE INDEX CONCURRENTLY` to avoid locking:
  ```sql
  CREATE INDEX CONCURRENTLY idx_events_new ON events(new_column);
  ```
  **Warning:** `CREATE INDEX CONCURRENTLY` can fail silently and leave an invalid index. Always verify after creation:
  ```sql
  SELECT indexname, indexdef FROM pg_indexes WHERE indexname = 'idx_events_new';
  SELECT indisvalid FROM pg_index WHERE indexrelid = 'idx_events_new'::regclass;
  ```
  If `indisvalid = false`, drop the invalid index and retry: `DROP INDEX CONCURRENTLY idx_events_new;`

### 4.4 Branching Strategy

- Migration scripts live in the product repository, not the infrastructure repo
- Feature branches can add migrations, but:
  - Never modify an already-applied migration
  - If two branches add migrations, resolve ordering conflicts before merge
  - Use timestamp-based naming to reduce conflicts: `20260310120000_add_status_column.sql`

---

## 5. Security

### 5.1 Row-Level Security (RLS)

- Products with multi-tenant data MUST implement RLS at the database level:
  ```sql
  ALTER TABLE canvas.workflows ENABLE ROW LEVEL SECURITY;

  CREATE POLICY tenant_isolation ON canvas.workflows
    USING (tenant_id = current_setting('app.current_tenant')::text);
  ```
- Set the tenant context on each connection:
  ```sql
  SET app.current_tenant = '<tenant_id>';
  ```

**Critical RLS Behavior:**
- RLS policies do NOT apply to superusers or table owners by default
- The `<product>_svc` user typically owns the tables it creates, so RLS won't protect against bugs in that service
- To enforce RLS even on the table owner, you MUST run:
  ```sql
  ALTER TABLE canvas.workflows FORCE ROW LEVEL SECURITY;
  ```
- Always use `FORCE ROW LEVEL SECURITY` for multi-tenant tables to ensure defense-in-depth
- Test RLS policies thoroughly -- a misconfigured policy can leak data across tenants
- Test as both the service user AND as a superuser to verify `FORCE` is working

### 5.2 Audit Logging

- All write operations on sensitive data should emit audit events to the audit database
- Use the existing audit infrastructure (Kafka topic `secgov.audit.events` -> `pg-audit-writer`)
- Do NOT write directly to the `audit` database from product code
- Audit event payload must include: `tenant_id`, `actor_id`, `resource_type`, `resource_id`, `action`
- Refer to the audit schema in `aws/audit/audit-config/audit-db-init-script.yaml` for the event structure

### 5.3 Credential Handling

- Credentials are provided via Kubernetes secrets (managed by Terraform)
- Read credentials from environment variables or mounted secret files, never from config files
- Never log database credentials, connection strings with passwords, or query parameters containing PII
- Credential rotation procedure:
  1. SRE updates the Terraform `random_password` resource (taint + apply)
  2. Terraform updates SSM and K8s secrets
  3. Helm init job re-runs and updates the PostgreSQL user password
  4. Application pods are restarted to pick up new secrets
- Target rotation frequency: every 90 days for production, 180 days for non-production (organizational policy — adjust as needed)

### 5.4 Network Access

- Database access is restricted to pods within the EKS cluster
- Each database has a Kubernetes NetworkPolicy limiting which namespaces can connect
- Products can only reach databases they depend on (per the product matrix)
- Direct database access from developer machines is only allowed via VPN + bastion in non-production
- Production databases are never directly accessible from developer machines

---

## 6. Operational

### 6.1 Backup and Restore

- Aurora: automated backups with 7-day retention (configurable per environment)
- Point-in-time recovery (PITR) is available for the entire cluster
- Schema-level restore is NOT natively supported by Aurora. To restore a single schema:
  1. Restore the cluster to a new instance (PITR)
  2. Export the target schema using `pg_dump -n <schema>`
  3. Import into the production cluster
- To request a restore: file a ticket with the infrastructure team including:
  - Environment name
  - Schema/product name
  - Target restore timestamp
  - Reason for restore

### 6.2 Monitoring and Alerting

Developers should monitor these metrics for their product's database usage:

**Aurora (via CloudWatch and Performance Insights):**
- `DatabaseConnections` -- alert if approaching max connections
- `CPUUtilization` -- alert at 80%
- `FreeableMemory` -- alert if below 500MB
- `ReadLatency` / `WriteLatency` -- alert if p99 > 100ms
- `BufferCacheHitRatio` -- should be > 99%. Below 95% indicates insufficient memory
- `ReplicationLag` -- alert if > 1 second (for read replicas)
- `DiskQueueDepth` -- alert if consistently > 10

**Redis:**
- `used_memory` vs `maxmemory` -- alert at 80%
- `connected_clients` -- alert if approaching max
- `keyspace_hits` / `keyspace_misses` -- cache hit ratio should be > 90%
- `evicted_keys` -- alert if > 0 (means Redis is running out of memory)

**MinIO:**
- Bucket size growth rate
- Request error rate (4xx, 5xx)
- Disk usage percentage

### 6.3 Maintenance Windows

- Aurora maintenance window: Sundays 04:00-05:00 UTC (configurable per environment)
- Minor version upgrades and patches are applied during maintenance windows
- Major version upgrades are scheduled and communicated 2 weeks in advance
- Developers should design applications to handle brief connection interruptions (retry logic)

---

## 7. Redis-Specific Guidelines

### 7.1 TTL Policies

- Every key MUST have a TTL unless explicitly justified and documented
- Default TTLs by use case:
  - Session data: 30 minutes
  - Cache entries: 5-15 minutes (depends on data freshness requirements)
  - Rate limiting counters: match the rate limit window
  - Temporary locks: 30 seconds max
- Set TTL at write time, not as a separate command:
  ```
  SET key value EX 900   # 15 minutes
  ```
- Never use `PERSIST` to remove TTL from a key without DBA approval

### 7.2 Memory Management

- Each product is allocated a memory budget (configured via Redis ACLs and monitoring)
- Eviction policy is set at the Redis instance level (`allkeys-lru` recommended)
- Products must monitor their key count and memory usage
- If a product's keys are being evicted, it's using too much memory -- optimize or request more
- Avoid storing large values (>1MB). If needed, compress before storing or use MinIO instead

### 7.3 Data Serialization

- Use JSON for human-readable data that may need debugging
- Use MessagePack or Protobuf for high-throughput data where size matters
- Key naming and prefixes:
  - ACL enforcement uses the full product prefix pattern from Section 0.2 (e.g., `control_tower:*`)
  - Within that namespace, you MAY use abbreviated prefixes for memory efficiency: `control_tower:sess:abc123`
  - Document any abbreviations in the product's README (e.g., `sess` = session, `rl` = rate limit)
  - The ACL pattern must still match: `control_tower:sess:*` matches `control_tower:*`
- Maximum key size: 512 bytes. Maximum value size: 1MB (soft limit, enforced by convention)

### 7.4 Pub/Sub vs Streams

- Use Pub/Sub for fire-and-forget notifications where message loss is acceptable
- Use Redis Streams for:
  - Message persistence (consumers can replay)
  - Consumer groups (multiple consumers processing different messages)
  - At-least-once delivery guarantees
- For critical event processing, prefer Kafka over Redis Streams
- Redis Streams consumer groups must use the product prefix: `<product>:stream:<name>`

---

## 8. MinIO-Specific Guidelines

### 8.1 Object Lifecycle Policies

- Define lifecycle rules for each bucket:
  - Temporary uploads: expire after 24 hours
  - Generated reports: expire after 90 days
  - Long-term storage: no expiration, but review annually
- Lifecycle rules are configured via MinIO bucket policies (managed by Terraform or the MinIO API)
- Products must document their retention requirements per bucket

### 8.2 Object Naming Conventions

- Use path-style naming within buckets:
  ```
  <tenant_id>/<entity_type>/<entity_id>/<filename>
  ```
- Examples:
  ```
  tenant-abc/workflows/wf-123/output.json
  tenant-abc/uploads/2026/03/10/document.pdf
  ```
- Avoid special characters in object keys. Use alphanumeric, hyphens, underscores, and forward slashes
- Include date partitioning for time-series data: `<tenant>/<year>/<month>/<day>/`

### 8.3 Multipart Uploads

- Use multipart upload for objects larger than 100MB
- Configure part size: 64MB-128MB per part
- Always implement cleanup for failed multipart uploads (abort after timeout)
- MinIO supports automatic cleanup of incomplete multipart uploads via lifecycle rules:
  ```json
  {
    "Rules": [{
      "ID": "cleanup-incomplete-uploads",
      "Status": "Enabled",
      "Filter": {},
      "AbortIncompleteMultipartUpload": { "DaysAfterInitiation": 1 }
    }]
  }
  ```

### 8.4 Versioning

- Enable bucket versioning for:
  - User-uploaded content (to support undo/recovery)
  - Configuration files or templates
  - Any data where accidental overwrites would cause data loss
- Do NOT enable versioning for:
  - Temporary/cache data
  - Generated reports that can be regenerated
  - High-volume append-only data (versioning adds significant storage overhead)
- When versioning is enabled, configure lifecycle rules to expire old versions after a retention period

---

## 9. Common Anti-Patterns (Do NOT Do This)

- Do NOT use the `postgres` master user in application code
- Do NOT use the `public` schema for product data
- Do NOT create tables, users, or schemas manually (use Helm init jobs and Terraform)
- Do NOT store binary blobs in PostgreSQL (use MinIO)
- Do NOT use Redis as a primary data store (it's a cache/session store)
- Do NOT run `ALTER TABLE` with locks on large tables during business hours
- Do NOT use `TRUNCATE` or `DROP TABLE` without DBA approval in production
- Do NOT disable SSL/TLS on any database connection
- Do NOT query across product schemas directly (use APIs or Kafka)
- Do NOT store credentials in environment variables that are logged or exposed in pod specs
