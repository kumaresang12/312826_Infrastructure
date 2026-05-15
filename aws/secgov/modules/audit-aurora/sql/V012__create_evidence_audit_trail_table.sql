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

CREATE TABLE IF NOT EXISTS ${audit_db_schema}.evidence_audit_trail (
    audit_id    UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    entity_type VARCHAR(50)  NOT NULL,
    entity_id   VARCHAR(255) NOT NULL,
    action      VARCHAR(50)  NOT NULL,
    actor_id    UUID         NOT NULL,
    actor_role  VARCHAR(100) NOT NULL,
    timestamp   TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    details     JSONB,
    ip_address  INET,
    user_agent  TEXT
);

-- Composite indexes for the two dominant query patterns
CREATE INDEX IF NOT EXISTS idx_evidence_audit_entity
    ON ${audit_db_schema}.evidence_audit_trail(entity_type, entity_id, timestamp);

CREATE INDEX IF NOT EXISTS idx_evidence_audit_actor
    ON ${audit_db_schema}.evidence_audit_trail(actor_id, timestamp);

-- ----------------------------------------------------------------
-- Immutability trigger — prevents modification or deletion of rows
-- ----------------------------------------------------------------
-- Security note: this enforces tamper-evident audit history.
-- Any attempt to UPDATE or DELETE a row raises an exception.


CREATE OR REPLACE FUNCTION ${audit_db_schema}.prevent_evidence_audit_modification()
RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'Audit event records cannot be modified or deleted';
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_evidence_audit_immutable_update
    ON ${audit_db_schema}.evidence_audit_trail;

CREATE TRIGGER trg_evidence_audit_immutable_update
    BEFORE UPDATE ON ${audit_db_schema}.evidence_audit_trail
    FOR EACH ROW EXECUTE FUNCTION ${audit_db_schema}.prevent_evidence_audit_modification();

DROP TRIGGER IF EXISTS trg_evidence_audit_immutable_delete
    ON ${audit_db_schema}.evidence_audit_trail;

CREATE TRIGGER trg_evidence_audit_immutable_delete
    BEFORE DELETE ON ${audit_db_schema}.evidence_audit_trail
    FOR EACH ROW EXECUTE FUNCTION ${audit_db_schema}.prevent_evidence_audit_modification();
