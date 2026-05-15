-- ============================================================
-- Evidence API — Controls Table
-- ============================================================
-- Defines the controls catalogue used by the Evidence API.
-- Includes the validate_required_evidence_structure() function
-- that enforces a strict JSON shape on the required_evidence column.
--
-- Replaces: init_db.sh (local developer initialisation script)
-- ============================================================

SET search_path TO ${audit_db_schema};

-- ----------------------------------------------------------------
-- Validation function for required_evidence JSONB structure
-- ----------------------------------------------------------------
CREATE OR REPLACE FUNCTION ${audit_db_schema}.validate_required_evidence_structure(evidence JSONB)
RETURNS BOOLEAN AS $$
DECLARE
    elem      JSONB;
    elem_type TEXT;
BEGIN
    -- Evidence must be a non-null JSON array
    IF evidence IS NULL OR jsonb_typeof(evidence) <> 'array' THEN
        RETURN FALSE;
    END IF;

    -- Allow empty arrays
    IF jsonb_array_length(evidence) = 0 THEN
        RETURN TRUE;
    END IF;

    -- Type-aware validation: each element is validated based on its type field
    FOR elem IN SELECT * FROM jsonb_array_elements(evidence)
    LOOP
        IF jsonb_typeof(elem) <> 'object' THEN
            RETURN FALSE;
        END IF;

        IF NOT (elem ? 'type') OR elem->>'type' IS NULL THEN
            RETURN FALSE;
        END IF;

        elem_type := elem->>'type';

        IF elem_type = 'audit_event' THEN
            -- audit_event: require pattern and filename as JSON strings; validate optional fields when present
            IF NOT (
                elem ? 'pattern'
                AND elem->'pattern' IS NOT NULL
                AND jsonb_typeof(elem->'pattern') = 'string'
                AND elem ? 'filename'
                AND elem->'filename' IS NOT NULL
                AND jsonb_typeof(elem->'filename') = 'string'
            ) THEN
                RETURN FALSE;
            END IF;

            IF elem ? 'filter' AND elem->'filter' IS NOT NULL THEN
                IF jsonb_typeof(elem->'filter') <> 'object' THEN
                    RETURN FALSE;
                END IF;

                IF (elem->'filter') ? 'reason_code'
                   AND (elem->'filter'->'reason_code') IS NOT NULL THEN
                    IF jsonb_typeof(elem->'filter'->'reason_code') NOT IN ('string', 'array') THEN
                        RETURN FALSE;
                    END IF;
                    -- When reason_code is an array, each element must be a string
                    IF jsonb_typeof(elem->'filter'->'reason_code') = 'array' THEN
                        IF EXISTS (
                            SELECT 1 FROM jsonb_array_elements(elem->'filter'->'reason_code') AS rc
                            WHERE jsonb_typeof(rc) <> 'string'
                        ) THEN
                            RETURN FALSE;
                        END IF;
                    END IF;
                END IF;
            END IF;

            IF elem ? 'description'
               AND elem->'description' IS NOT NULL
               AND jsonb_typeof(elem->'description') <> 'string' THEN
                RETURN FALSE;
            END IF;

        ELSIF elem_type = 'policy' THEN
            -- policy: require path and filename as JSON strings; description is optional but if present must be string
            IF NOT (
                elem ? 'path'
                AND elem->'path' IS NOT NULL
                AND jsonb_typeof(elem->'path') = 'string'
                AND elem ? 'filename'
                AND elem->'filename' IS NOT NULL
                AND jsonb_typeof(elem->'filename') = 'string'
            ) THEN
                RETURN FALSE;
            END IF;

            IF elem ? 'description'
               AND elem->'description' IS NOT NULL
               AND jsonb_typeof(elem->'description') <> 'string' THEN
                RETURN FALSE;
            END IF;

        ELSIF elem_type = 'artifact' OR elem_type = 'test_results' THEN
            -- artifact/test_results: recognised evidence categories;
            -- description is optional but if present must be a string
            IF elem ? 'description'
               AND elem->'description' IS NOT NULL
               AND jsonb_typeof(elem->'description') <> 'string' THEN
                RETURN FALSE;
            END IF;

        ELSE
            -- Unknown type: fail the constraint
            RETURN FALSE;
        END IF;
    END LOOP;

    RETURN TRUE;
END;
$$ LANGUAGE plpgsql IMMUTABLE;

-- ----------------------------------------------------------------
-- Validation function for required_tests JSONB structure
-- ----------------------------------------------------------------
-- Each element must be an object with at least a 'name' string field.
-- 'description' is optional but must be a string when present.
CREATE OR REPLACE FUNCTION ${audit_db_schema}.validate_required_tests_structure(tests JSONB)
RETURNS BOOLEAN AS $$
DECLARE
    elem JSONB;
BEGIN
    IF tests IS NULL OR jsonb_typeof(tests) <> 'array' THEN
        RETURN FALSE;
    END IF;
    IF jsonb_array_length(tests) = 0 THEN
        RETURN TRUE;
    END IF;
    FOR elem IN SELECT * FROM jsonb_array_elements(tests)
    LOOP
        IF jsonb_typeof(elem) <> 'object' THEN
            RETURN FALSE;
        END IF;
        -- 'name' is required and must be a non-null string
        IF NOT (elem ? 'name'
                AND elem->'name' IS NOT NULL
                AND jsonb_typeof(elem->'name') = 'string') THEN
            RETURN FALSE;
        END IF;
        -- 'description' is optional; if present it must be a string
        IF elem ? 'description'
           AND elem->'description' IS NOT NULL
           AND jsonb_typeof(elem->'description') <> 'string' THEN
            RETURN FALSE;
        END IF;
    END LOOP;
    RETURN TRUE;
END;
$$ LANGUAGE plpgsql IMMUTABLE;

-- ----------------------------------------------------------------
-- Validation function for related_controls JSONB structure
-- ----------------------------------------------------------------
-- CHECK constraints cannot contain subqueries in PostgreSQL, so
-- per-element string validation is delegated to this IMMUTABLE function.
CREATE OR REPLACE FUNCTION ${audit_db_schema}.validate_related_controls_structure(controls JSONB)
RETURNS BOOLEAN AS $$
DECLARE
    elem JSONB;
BEGIN
    IF controls IS NULL OR jsonb_typeof(controls) <> 'array' THEN
        RETURN FALSE;
    END IF;
    IF jsonb_array_length(controls) = 0 THEN
        RETURN TRUE;
    END IF;
    FOR elem IN SELECT * FROM jsonb_array_elements(controls)
    LOOP
        IF jsonb_typeof(elem) <> 'string' THEN
            RETURN FALSE;
        END IF;
    END LOOP;
    RETURN TRUE;
END;
$$ LANGUAGE plpgsql IMMUTABLE;

-- ----------------------------------------------------------------
-- Controls catalogue
-- ----------------------------------------------------------------
-- Flyway versioned migration: omit IF NOT EXISTS so a pre-existing
-- incompatible table causes the migration to fail fast rather than
-- silently succeed with missing columns or constraints.
CREATE TABLE ${audit_db_schema}.controls (
    control_id          VARCHAR(50)  PRIMARY KEY,
    title               VARCHAR(255) NOT NULL,
    statement           TEXT         NOT NULL,
    required_tests      JSONB        NOT NULL DEFAULT '[]'::jsonb,
    required_evidence   JSONB        NOT NULL DEFAULT '[]'::jsonb,
    -- required_tests shape check: each element must be an object with a 'name' string field
    CONSTRAINT chk_required_tests_is_array
        CHECK (${audit_db_schema}.validate_required_tests_structure(required_tests)),
    frequency           VARCHAR(50)  NOT NULL,
    owner               VARCHAR(100) NOT NULL,
    description         TEXT,
    related_controls    JSONB        NOT NULL DEFAULT '[]'::jsonb,
    is_active           BOOLEAN      NOT NULL DEFAULT true,
    created_at          TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    version             INT          NOT NULL DEFAULT 1,
    CONSTRAINT chk_frequency CHECK (frequency IN (
        'every_build', 'every_release', 'quarterly', 'annual'
    )),
    -- related_controls must always be a JSON array where every element is a string (control ID).
    -- Per-element type validation is done via a helper function because PostgreSQL CHECK
    -- constraints cannot contain subqueries.
    CONSTRAINT chk_related_controls_is_array
        CHECK (${audit_db_schema}.validate_related_controls_structure(related_controls)),
    CONSTRAINT chk_required_evidence_structure
        CHECK (${audit_db_schema}.validate_required_evidence_structure(required_evidence))
);

CREATE INDEX IF NOT EXISTS idx_controls_owner     ON ${audit_db_schema}.controls(owner);
CREATE INDEX IF NOT EXISTS idx_controls_frequency ON ${audit_db_schema}.controls(frequency);
-- Partial index — only active controls are queried hot-path
CREATE INDEX IF NOT EXISTS idx_controls_active    ON ${audit_db_schema}.controls(is_active)
    WHERE is_active = true;
