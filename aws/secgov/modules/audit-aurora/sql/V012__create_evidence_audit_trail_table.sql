-- ============================================================
-- Evidence API — Evidence Audit Trail Table
-- ============================================================
-- Immutable append-only log of every action taken against
-- Evidence API entities (packs, items, controls).
-- UPDATE and DELETE are blocked by triggers to preserve
-- tamper-evident audit history.
--
-- Replaces: init_db.sh (local developer initialisation script)
-- ============================================================

SET search_path TO ${audit_db_schema};

CREATE TABLE ${audit_db_schema}.evidence_audit_trail (
    audit_id    UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    -- tenant_id is NULL for 'control' entity_type because controls are global (not tenant-scoped).
    -- For 'pack' and 'item' entities it must be populated to enable tenant-isolated queries.
    tenant_id   VARCHAR(255),
    CONSTRAINT chk_audit_trail_tenant_id
        CHECK (
            (entity_type = 'control' AND tenant_id IS NULL)
            OR (entity_type <> 'control' AND tenant_id IS NOT NULL)
        ),
    entity_type VARCHAR(50)  NOT NULL
                    CONSTRAINT chk_evidence_audit_entity_type
                        CHECK (entity_type IN ('pack', 'item', 'control')),
    entity_id   VARCHAR(255) NOT NULL,
    action      VARCHAR(50)  NOT NULL
                    CONSTRAINT chk_evidence_audit_action
                        CHECK (action IN ('create', 'update', 'delete', 'validate', 'export', 'sign', 'generate')),
    -- VARCHAR(255) matches audit_events.actor_id which supports both UUID users
    -- and non-UUID service account principals
    actor_id    VARCHAR(255) NOT NULL,
    -- JSONB array matches audit_events.actor_roles; actors may hold multiple roles
    actor_roles JSONB        NOT NULL DEFAULT '[]'::jsonb
                    CONSTRAINT chk_evidence_audit_actor_roles_array
                        CHECK (jsonb_typeof(actor_roles) = 'array'),
    timestamp   TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    details     JSONB,
    ip_address  INET,
    user_agent  TEXT
);

-- Lead with tenant_id so tenant-scoped audit queries, exports, and retention jobs
-- can use index lookups without scanning rows across all tenants.
CREATE INDEX IF NOT EXISTS idx_evidence_audit_entity
    ON ${audit_db_schema}.evidence_audit_trail(tenant_id, entity_type, entity_id, timestamp);

CREATE INDEX IF NOT EXISTS idx_evidence_audit_actor
    ON ${audit_db_schema}.evidence_audit_trail(tenant_id, actor_id, timestamp);

-- Supports tenant-wide time-window queries used by exports and retention jobs.
CREATE INDEX IF NOT EXISTS idx_evidence_audit_tenant_timestamp
    ON ${audit_db_schema}.evidence_audit_trail(tenant_id, timestamp);

-- ----------------------------------------------------------------
-- Append-only enforcement — blocks normal DML modification/deletion
-- ----------------------------------------------------------------
-- Note: blocking UPDATE/DELETE via triggers enforces append-only behaviour
-- for standard DML paths. This is NOT a cryptographic tamper-evident log;
-- a database superuser or partition-drop can still remove data. For full
-- tamper-evidence, pair this table with an external immutable log or
-- hash-chaining mechanism at the application layer.
--
-- Retention / archival: rows must not be deleted via normal DML.
-- Use logical replication to an immutable archive store, or table
-- partitioning with partition detach/drop by a privileged retention role,
-- rather than row-level DELETE statements.


CREATE OR REPLACE FUNCTION ${audit_db_schema}.prevent_evidence_audit_modification()
RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'Evidence audit trail records cannot be modified or deleted';
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_evidence_audit_immutable_update
    ON ${audit_db_schema}.evidence_audit_trail;

CREATE TRIGGER trg_evidence_audit_immutable_update
    BEFORE UPDATE ON ${audit_db_schema}.evidence_audit_trail
    FOR EACH ROW EXECUTE FUNCTION ${audit_db_schema}.prevent_evidence_audit_modification();

-- DELETE is blocked for normal application roles.
-- Retention/archival must use partition-level operations or a privileged role
-- that bypasses this trigger; row-level DELETE is not a supported purge path.
DROP TRIGGER IF EXISTS trg_evidence_audit_immutable_delete
    ON ${audit_db_schema}.evidence_audit_trail;

CREATE TRIGGER trg_evidence_audit_immutable_delete
    BEFORE DELETE ON ${audit_db_schema}.evidence_audit_trail
    FOR EACH ROW EXECUTE FUNCTION ${audit_db_schema}.prevent_evidence_audit_modification();
