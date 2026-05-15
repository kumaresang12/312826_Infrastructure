-- ============================================================
-- Evidence API — Evidence Packs Table
-- ============================================================
-- An evidence pack is a point-in-time bundle of evidence
-- collected for a given control set and tenant, covering a
-- defined time window.  Supports full lifecycle tracking:
-- generating → generated → validating → validated / incomplete / failed / exported.
--
-- Replaces: init_db.sh (local developer initialisation script)
-- ============================================================

SET search_path TO ${audit_db_schema};

CREATE TABLE ${audit_db_schema}.evidence_packs (
    pack_id                   UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id                 VARCHAR(255) NOT NULL,
    time_window_start         TIMESTAMPTZ  NOT NULL,
    time_window_end           TIMESTAMPTZ  NOT NULL,
    -- control_set identifies the control set for this pack.
    -- Cross-table existence cannot be enforced with a PostgreSQL CHECK constraint;
    -- validate against controls_to_control_set in application or trigger logic.
    control_set               VARCHAR(50)  NOT NULL,
    status                    VARCHAR(50)  NOT NULL DEFAULT 'generating',
    validation_status         VARCHAR(50),
    validation_details        JSONB,
    validated_at              TIMESTAMPTZ,
    artifact_refs             JSONB        NOT NULL DEFAULT '{}'::jsonb,
    -- artifact_refs must be a JSON object (keyed by control/artifact name) not a scalar or array
    CONSTRAINT chk_artifact_refs_is_object
        CHECK (jsonb_typeof(artifact_refs) = 'object'),
    signature                 TEXT,
    signed_at                 TIMESTAMPTZ,
    signing_key_id            VARCHAR(255),
    generated_by              VARCHAR(255) NOT NULL,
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
    -- chk_time_window_not_future removed: NOW() in a CHECK is evaluated only at write time;
    -- PostgreSQL treats the result as immutable for stored rows, making the constraint
    -- unreliable for historical records. Enforce in application code instead.
    CONSTRAINT chk_validation_status CHECK (
        validation_status IS NULL OR validation_status IN (
            'complete', 'incomplete', 'failed', 'complete_with_warnings'
        )
    ),
    -- Non-negative numeric stats
    CONSTRAINT chk_generation_duration_non_negative  CHECK (generation_duration_ms IS NULL OR generation_duration_ms >= 0),
    CONSTRAINT chk_total_controls_non_negative        CHECK (total_controls >= 0),
    CONSTRAINT chk_controls_with_evidence_non_neg     CHECK (controls_with_evidence >= 0),
    CONSTRAINT chk_controls_missing_evidence_non_neg  CHECK (controls_missing_evidence >= 0),
    CONSTRAINT chk_total_audit_events_non_negative    CHECK (total_audit_events >= 0),
    CONSTRAINT chk_total_test_results_non_negative    CHECK (total_test_results >= 0),
    -- Control count consistency: with + missing must not exceed total
    CONSTRAINT chk_control_counts_consistent
        CHECK (controls_with_evidence + controls_missing_evidence <= total_controls),
    -- Terminal-state count coherency: for terminal validation states all controls must be
    -- accounted for (with_evidence + missing = total) and the counts must be consistent
    -- with the declared validation outcome (complete = no missing; incomplete = some missing).
    -- Also requires total_controls > 0 so a pack cannot reach a terminal
    -- validation state with uninitialised (default 0/0/0) counts.
    CONSTRAINT chk_terminal_control_counts_coherent
        CHECK (
            status NOT IN ('validated', 'exported', 'incomplete')
            OR (
                total_controls > 0
                AND controls_with_evidence + controls_missing_evidence = total_controls
                AND (validation_status <> 'complete' OR controls_missing_evidence = 0)
                AND (validation_status <> 'incomplete' OR controls_missing_evidence > 0)
            )
        ),
    -- Validation metadata coherency: status and timestamp must be set together
    CONSTRAINT chk_validation_metadata_coherent
        CHECK ((validation_status IS NULL) = (validated_at IS NULL)),
    -- Status/validation_status lifecycle coherency: only allow documented pairings.
    -- 'failed' is intentionally allowed with validation_status IS NULL because a pack can
    -- fail during generation or export before validation ever runs; chk_validation_metadata_coherent
    -- already ensures validated_at and validation_status are always set together.
    -- IS NOT NULL guards on terminal arms prevent PostgreSQL NULL-passthrough:
    -- without them, (status = 'validated' AND NULL IN (...)) evaluates to NULL, which
    -- PostgreSQL treats as passing, allowing validated rows with no validation_status.
    CONSTRAINT chk_status_validation_coherent
        CHECK (
            (status IN ('generating', 'generated', 'validating', 'failed') AND validation_status IS NULL)
            OR (status = 'validated'  AND validation_status IS NOT NULL AND validation_status IN ('complete', 'complete_with_warnings'))
            OR (status = 'exported'   AND validation_status IS NOT NULL AND validation_status IN ('complete', 'complete_with_warnings'))
            OR (status = 'incomplete' AND validation_status IS NOT NULL AND validation_status = 'incomplete')
            OR (status = 'failed'     AND validation_status IS NOT NULL AND validation_status = 'failed')
        ),
    -- Signature coherency: all three fields must be set together or all left NULL
    CONSTRAINT chk_signature_coherent
        CHECK (
            (signature IS NULL) = (signed_at IS NULL)
            AND (signature IS NULL) = (signing_key_id IS NULL)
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

-- ----------------------------------------------------------------
-- Trigger: validate control_set exists in controls_to_control_set
-- and prevent changing it after insert
-- ----------------------------------------------------------------
-- PostgreSQL CHECK constraints cannot contain subqueries, so this
-- cross-table existence rule is enforced via a BEFORE trigger.
-- control_set is immutable after insert because changing it without
-- revalidating existing evidence_pack_items can leave the pack in an
-- inconsistent state.
CREATE OR REPLACE FUNCTION ${audit_db_schema}.validate_evidence_pack_control_set()
RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND NEW.control_set IS DISTINCT FROM OLD.control_set THEN
        RAISE EXCEPTION
            'control_set cannot be changed for existing evidence_packs (id: %)',
            OLD.pack_id;
    END IF;

    -- Use SELECT FOR SHARE to take a shared lock on the matching mapping row.
    -- This prevents a concurrent DELETE on controls_to_control_set from removing
    -- the mapping between this trigger's visibility check and the insert commit
    -- (READ COMMITTED race). The lock is held until the inserting transaction commits.
    IF NOT EXISTS (
        SELECT 1 FROM ${audit_db_schema}.controls_to_control_set
        WHERE control_set = NEW.control_set
        FOR SHARE
    ) THEN
        RAISE EXCEPTION
            'control_set % does not exist in controls_to_control_set',
            NEW.control_set;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_evidence_packs_control_set_check
    ON ${audit_db_schema}.evidence_packs;

CREATE TRIGGER trg_evidence_packs_control_set_check
    BEFORE INSERT OR UPDATE ON ${audit_db_schema}.evidence_packs
    FOR EACH ROW EXECUTE FUNCTION ${audit_db_schema}.validate_evidence_pack_control_set();
