-- ============================================================================
-- V015__align_schema_with_scripts_direct.sql
-- ============================================================================
-- Brings environments deployed from the pre-V015 baseline (commit 2c178faa,
-- e.g. devops18) into alignment with the current scripts-direct schema and
-- seed-controls-isms-baseline.json.
--
-- Flyway runs V014 (waivers table) automatically as a net-new file.
-- This migration handles all ALTER / data changes to already-applied tables.
--
-- Tables changed:
--   controls_to_control_set : id UUID → VARCHAR(50); control_set → VARCHAR(100)
--   evidence_packs           : control_set → VARCHAR(100); generated_by → UUID;
--                              drop 10 obsolete constraints; add chk_time_window_not_future
--   evidence_audit_trail     : drop tenant_id; drop inline CHECKs;
--                              rename actor_roles JSONB → actor_role VARCHAR(100);
--                              rename immutability trigger function
--   controls (data)          : update required_evidence patterns to match JSON seed file
-- ============================================================================

-- ============================================================
-- controls_to_control_set
-- ============================================================

-- id: UUID → VARCHAR(50)
-- Seed data uses UUID-format strings; cast to text is lossless.
ALTER TABLE ${audit_db_schema}.controls_to_control_set
    ALTER COLUMN id TYPE VARCHAR(50) USING id::text;

-- control_set: widen VARCHAR(50) → VARCHAR(100) to match evidence_packs
ALTER TABLE ${audit_db_schema}.controls_to_control_set
    ALTER COLUMN control_set TYPE VARCHAR(100);

-- ============================================================
-- evidence_packs
-- ============================================================

-- control_set: widen VARCHAR(50) → VARCHAR(100)
ALTER TABLE ${audit_db_schema}.evidence_packs
    ALTER COLUMN control_set TYPE VARCHAR(100);

-- generated_by: VARCHAR(255) → UUID
-- Guard: null out any rows whose generated_by is not a valid UUID before
-- casting; a bare USING generated_by::uuid raises "invalid input syntax"
-- on any non-UUID value (empty strings, free-text, etc.).
-- Idempotent: the DO block only runs while the column is still VARCHAR.
DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = '${audit_db_schema}'
          AND table_name   = 'evidence_packs'
          AND column_name  = 'generated_by'
          AND data_type    = 'character varying'
    ) THEN
        UPDATE ${audit_db_schema}.evidence_packs
            SET generated_by = NULL
            WHERE generated_by IS NOT NULL
              AND generated_by !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
    END IF;
END $$;

ALTER TABLE ${audit_db_schema}.evidence_packs
    ALTER COLUMN generated_by TYPE UUID USING generated_by::uuid;

-- Drop obsolete artifact_refs shape constraint
ALTER TABLE ${audit_db_schema}.evidence_packs
    DROP CONSTRAINT IF EXISTS chk_artifact_refs_is_object;

-- Restore time-window future guard (matches scripts-direct)
ALTER TABLE ${audit_db_schema}.evidence_packs
    DROP CONSTRAINT IF EXISTS chk_time_window_not_future;

ALTER TABLE ${audit_db_schema}.evidence_packs
    ADD CONSTRAINT chk_time_window_not_future
        CHECK (time_window_end <= NOW()) NOT VALID;
-- NOT VALID skips scanning existing rows at migration time (existing rows may
-- pre-date the constraint and have time_window_end in the future relative to
-- their insert time). New inserts and updates are always validated.

-- Drop non-negative numeric guards (enforced in application layer)
ALTER TABLE ${audit_db_schema}.evidence_packs
    DROP CONSTRAINT IF EXISTS chk_generation_duration_non_negative,
    DROP CONSTRAINT IF EXISTS chk_total_controls_non_negative,
    DROP CONSTRAINT IF EXISTS chk_controls_with_evidence_non_neg,
    DROP CONSTRAINT IF EXISTS chk_controls_missing_evidence_non_neg,
    DROP CONSTRAINT IF EXISTS chk_total_audit_events_non_negative,
    DROP CONSTRAINT IF EXISTS chk_total_test_results_non_negative;

-- Drop coherency guards (enforced in application layer)
ALTER TABLE ${audit_db_schema}.evidence_packs
    DROP CONSTRAINT IF EXISTS chk_control_counts_consistent,
    DROP CONSTRAINT IF EXISTS chk_validation_metadata_coherent,
    DROP CONSTRAINT IF EXISTS chk_status_validation_coherent,
    DROP CONSTRAINT IF EXISTS chk_signature_coherent;

-- ============================================================
-- evidence_audit_trail
-- ============================================================

-- Drop tenant_id (not present in scripts-direct schema)
ALTER TABLE ${audit_db_schema}.evidence_audit_trail
    DROP COLUMN IF EXISTS tenant_id;

-- Drop inline CHECK constraints (open-ended values; enforced in application layer)
ALTER TABLE ${audit_db_schema}.evidence_audit_trail
    DROP CONSTRAINT IF EXISTS chk_evidence_audit_entity_type,
    DROP CONSTRAINT IF EXISTS chk_evidence_audit_action;

-- Rename actor_roles JSONB → actor_role VARCHAR(100)
-- Adds the new column, backfills from the first element of the JSON array
-- (COALESCE handles empty-array rows safely), then drops the old column.
ALTER TABLE ${audit_db_schema}.evidence_audit_trail
    ADD COLUMN IF NOT EXISTS actor_role VARCHAR(100);

-- Only backfill from actor_roles if the old column still exists.
-- Environments already migrated will have actor_roles dropped; skip safely.
DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = '${audit_db_schema}'
          AND table_name = 'evidence_audit_trail'
          AND column_name = 'actor_roles'
    ) THEN
        UPDATE ${audit_db_schema}.evidence_audit_trail
            SET actor_role = COALESCE(actor_roles ->> 0, 'unknown')
            WHERE actor_role IS NULL;
    ELSE
        UPDATE ${audit_db_schema}.evidence_audit_trail
            SET actor_role = 'unknown'
            WHERE actor_role IS NULL;
    END IF;
END $$;

ALTER TABLE ${audit_db_schema}.evidence_audit_trail
    ALTER COLUMN actor_role SET NOT NULL;

ALTER TABLE ${audit_db_schema}.evidence_audit_trail
    DROP COLUMN IF EXISTS actor_roles;

-- Rename immutability trigger function to match current V012 definition.
-- CREATE OR REPLACE the new name, recreate triggers, then drop the old name.
CREATE OR REPLACE FUNCTION ${audit_db_schema}.prevent_audit_event_modification()
RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'Audit event records cannot be modified or deleted';
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_evidence_audit_immutable_update
    ON ${audit_db_schema}.evidence_audit_trail;

CREATE TRIGGER trg_evidence_audit_immutable_update
    BEFORE UPDATE ON ${audit_db_schema}.evidence_audit_trail
    FOR EACH ROW EXECUTE FUNCTION ${audit_db_schema}.prevent_audit_event_modification();

DROP TRIGGER IF EXISTS trg_evidence_audit_immutable_delete
    ON ${audit_db_schema}.evidence_audit_trail;

CREATE TRIGGER trg_evidence_audit_immutable_delete
    BEFORE DELETE ON ${audit_db_schema}.evidence_audit_trail
    FOR EACH ROW EXECUTE FUNCTION ${audit_db_schema}.prevent_audit_event_modification();

DROP FUNCTION IF EXISTS ${audit_db_schema}.prevent_evidence_audit_modification();

-- ============================================================
-- controls (seed data) — align patterns with seed-controls-isms-baseline.json
-- ============================================================
-- WHERE guards make each UPDATE idempotent: runs only when the old pattern is
-- still present, so re-running V015 is safe.

UPDATE ${audit_db_schema}.controls
SET
    required_evidence = jsonb_set(required_evidence, '{0,pattern}', '"policy.decision.made*"'),
    updated_at        = NOW()
WHERE control_id = 'ISMS-AUTH-001'
  AND required_evidence -> 0 ->> 'pattern' = 'policy.decision.*';

UPDATE ${audit_db_schema}.controls
SET
    required_evidence = jsonb_set(required_evidence, '{0,pattern}', '"policy.decision.made.denied"'),
    updated_at        = NOW()
WHERE control_id = 'ISMS-RES-001'
  AND required_evidence -> 0 ->> 'pattern' = 'policy.decision.denied';

UPDATE ${audit_db_schema}.controls
SET
    required_evidence = jsonb_set(required_evidence, '{0,pattern}', '"policy.decision.made.denied"'),
    updated_at        = NOW()
WHERE control_id = 'ISMS-CON-001'
  AND required_evidence -> 0 ->> 'pattern' = 'policy.decision.denied';
