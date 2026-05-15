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
    -- Ensure the control belongs to the pack's control_set, preventing evidence from
    -- unrelated control sets being attached and skewing completeness counts
    CONSTRAINT chk_control_in_pack_control_set
        CHECK (EXISTS (
            SELECT 1
            FROM ${audit_db_schema}.evidence_packs     ep
            JOIN ${audit_db_schema}.controls_to_control_set cs
              ON cs.control_set = ep.control_set
            WHERE ep.pack_id    = evidence_pack_items.pack_id
              AND cs.control_id = evidence_pack_items.control_id
        )),
    evidence_type      VARCHAR(50)  NOT NULL,
    audit_event_count  BIGINT       NOT NULL DEFAULT 0,
    audit_event_query  JSONB,
    sample_events      JSONB        NOT NULL DEFAULT '[]'::jsonb,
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
    )),
    -- sample_events must always be a JSON array so consumers can iterate without type-checking
    CONSTRAINT chk_sample_events_is_array
        CHECK (jsonb_typeof(sample_events) = 'array'),
    -- Non-negative event count
    CONSTRAINT chk_audit_event_count_non_negative
        CHECK (audit_event_count >= 0),
    -- test_results items must carry the minimum identifying fields
    CONSTRAINT chk_test_results_fields
        CHECK (
            evidence_type <> 'test_results'
            OR (test_name IS NOT NULL AND test_passed IS NOT NULL)
        )
);

CREATE INDEX IF NOT EXISTS idx_items_pack    ON ${audit_db_schema}.evidence_pack_items(pack_id);
CREATE INDEX IF NOT EXISTS idx_items_control ON ${audit_db_schema}.evidence_pack_items(control_id);
CREATE INDEX IF NOT EXISTS idx_items_status  ON ${audit_db_schema}.evidence_pack_items(item_status);
