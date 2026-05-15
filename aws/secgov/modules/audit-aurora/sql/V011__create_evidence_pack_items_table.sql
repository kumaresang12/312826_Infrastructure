-- ============================================================
-- Evidence API — Evidence Pack Items Table
-- ============================================================
-- Each row is a single piece of evidence collected for one
-- (pack, control) pair.  A pack item can represent audit events,
-- test results, an artifact reference, or a policy document.
--
-- Replaces: init_db.sh (local developer initialisation script)
-- ============================================================

SET search_path TO ${audit_db_schema};

CREATE TABLE IF NOT EXISTS ${audit_db_schema}.evidence_pack_items (
    item_id            UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    pack_id            UUID         NOT NULL
                           REFERENCES ${audit_db_schema}.evidence_packs(pack_id),
    control_id         VARCHAR(50)  NOT NULL
                           REFERENCES ${audit_db_schema}.controls(control_id),
    evidence_type      VARCHAR(50)  NOT NULL,
    audit_event_count  BIGINT                DEFAULT 0,
    audit_event_query  JSONB,
    sample_events      JSONB                 DEFAULT '[]'::jsonb,
    test_name          VARCHAR(255),
    test_passed        BOOLEAN,
    test_result_ref    VARCHAR(500),
    test_executed_at   TIMESTAMPTZ,
    artifact_ref       VARCHAR(500),
    artifact_type      VARCHAR(50),
    evidence_filename  VARCHAR(255),
    item_status        VARCHAR(50)  NOT NULL DEFAULT 'collected',
    validation_notes   TEXT,
    created_at         TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_evidence_type CHECK (evidence_type IN (
        'audit_events', 'test_results', 'artifact', 'policy'
    )),
    CONSTRAINT chk_item_status CHECK (item_status IN (
        'collected', 'validated', 'missing', 'insufficient'
    ))
);

CREATE INDEX IF NOT EXISTS idx_items_pack    ON ${audit_db_schema}.evidence_pack_items(pack_id);
CREATE INDEX IF NOT EXISTS idx_items_control ON ${audit_db_schema}.evidence_pack_items(control_id);
CREATE INDEX IF NOT EXISTS idx_items_status  ON ${audit_db_schema}.evidence_pack_items(item_status);
