-- ============================================================
-- Evidence API — Evidence Packs Table
-- ============================================================
-- An evidence pack is a point-in-time bundle of evidence
-- collected for a given control set and tenant, covering a
-- defined time window.  Supports full lifecycle tracking:
-- generating → generated → validating → validated / incomplete / failed.
--
-- Replaces: init_db.sh (local developer initialisation script)
-- ============================================================

SET search_path TO ${audit_db_schema};

CREATE TABLE IF NOT EXISTS ${audit_db_schema}.evidence_packs (
    pack_id                   UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id                 VARCHAR(255) NOT NULL,
    time_window_start         TIMESTAMPTZ  NOT NULL,
    time_window_end           TIMESTAMPTZ  NOT NULL,
    control_set               VARCHAR(100) NOT NULL,
    status                    VARCHAR(50)  NOT NULL DEFAULT 'generating',
    validation_status         VARCHAR(50),
    validation_details        JSONB,
    validated_at              TIMESTAMPTZ,
    artifact_refs             JSONB        NOT NULL DEFAULT '{}'::jsonb,
    signature                 TEXT,
    signed_at                 TIMESTAMPTZ,
    signing_key_id            VARCHAR(255),
    generated_by              UUID         NOT NULL,
    generation_trigger        VARCHAR(50)  NOT NULL DEFAULT 'manual',
    generation_duration_ms    BIGINT,
    total_controls            INT          NOT NULL DEFAULT 0,
    controls_with_evidence    INT          NOT NULL DEFAULT 0,
    controls_missing_evidence INT          NOT NULL DEFAULT 0,
    total_audit_events        BIGINT       NOT NULL DEFAULT 0,
    total_test_results        INT          NOT NULL DEFAULT 0,
    created_at                TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at                TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    version                   INT          NOT NULL DEFAULT 1,
    CONSTRAINT chk_pack_status CHECK (status IN (
        'generating', 'generated', 'validating', 'validated',
        'incomplete', 'failed', 'exported'
    )),
    CONSTRAINT chk_time_window CHECK (time_window_end > time_window_start),
    CONSTRAINT chk_time_window_not_future CHECK (time_window_end <= NOW()),
    CONSTRAINT chk_validation_status CHECK (
        validation_status IS NULL OR validation_status IN (
            'complete', 'incomplete', 'failed', 'complete_with_warnings'
        )
    )
);

CREATE INDEX IF NOT EXISTS idx_packs_tenant      ON ${audit_db_schema}.evidence_packs(tenant_id);
CREATE INDEX IF NOT EXISTS idx_packs_control_set ON ${audit_db_schema}.evidence_packs(control_set);
CREATE INDEX IF NOT EXISTS idx_packs_status      ON ${audit_db_schema}.evidence_packs(status);
CREATE INDEX IF NOT EXISTS idx_packs_validation  ON ${audit_db_schema}.evidence_packs(validation_status);
-- Composite index for time-window queries scoped to a tenant
CREATE INDEX IF NOT EXISTS idx_packs_time_window ON ${audit_db_schema}.evidence_packs(tenant_id, time_window_start, time_window_end);
CREATE INDEX IF NOT EXISTS idx_packs_created     ON ${audit_db_schema}.evidence_packs(created_at);
CREATE INDEX IF NOT EXISTS idx_packs_generated_by ON ${audit_db_schema}.evidence_packs(generated_by);
