-- ============================================================
-- Evidence API — Controls-to-Control-Set Join Table
-- ============================================================
-- Maps individual controls to named control sets (e.g. SOC2, ISO27001).
-- A control may belong to many sets; a set contains many controls.
--
-- Replaces: init_db.sh (local developer initialisation script)
-- ============================================================

SET search_path TO ${audit_db_schema};

CREATE TABLE ${audit_db_schema}.controls_to_control_set (
    -- UUID type is consistent with all other generated primary keys in this schema
    id          UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    control_id  VARCHAR(50) NOT NULL,
    control_set VARCHAR(50) NOT NULL,
    CONSTRAINT fk_controls_to_control_set_control_id
        FOREIGN KEY (control_id)
        REFERENCES ${audit_db_schema}.controls(control_id)
);

-- Prevents the same (control_id, control_set) pair being inserted with a different ID,
-- which would produce duplicate entries in set lookups and distort control counts.
-- No IF NOT EXISTS: this is a versioned migration; a pre-existing index with a different
-- definition should cause a fast failure rather than be silently accepted.
CREATE UNIQUE INDEX idx_controls_to_control_set_unique
    ON ${audit_db_schema}.controls_to_control_set(control_id, control_set);

-- idx_rel_controlset_control is omitted: the unique btree index on (control_id, control_set)
-- already satisfies control_id-only lookups; a separate single-column index would be redundant.
CREATE INDEX IF NOT EXISTS idx_controls_controlset ON ${audit_db_schema}.controls_to_control_set(control_set);

-- ----------------------------------------------------------------
-- Trigger: prevent INSERT/UPDATE/DELETE that would mutate a live set
-- ----------------------------------------------------------------
-- Packs store only the control_set string; item validation reads the current
-- mappings at validation time. Inserting a new control into a set that already
-- has packs would retroactively expand the expected membership of those packs,
-- making old packs appear incomplete. Changing or removing a mapping can orphan
-- packs or make existing items no longer match their pack's set.
CREATE OR REPLACE FUNCTION ${audit_db_schema}.prevent_referenced_control_set_mutation()
RETURNS TRIGGER AS $$
BEGIN
    -- Block INSERT when the target control_set already has active evidence_packs.
    -- Use FOR SHARE to prevent a concurrent DELETE on evidence_packs winning a
    -- READ COMMITTED race between our visibility check and our commit.
    IF TG_OP = 'INSERT' THEN
        IF EXISTS (
            SELECT 1 FROM ${audit_db_schema}.evidence_packs
            WHERE control_set = NEW.control_set
            FOR SHARE
        ) THEN
            RAISE EXCEPTION
                'Cannot add control % to control_set %: evidence_packs already reference this set',
                NEW.control_id, NEW.control_set;
        END IF;
        RETURN NEW;
    END IF;

    -- Block DELETE when any pack references this specific (control_id, control_set) mapping.
    -- Join through evidence_pack_items to evidence_packs to scope the check to exactly
    -- this mapping; a control with items in a *different* control_set must not be blocked.
    IF TG_OP = 'DELETE' THEN
        IF EXISTS (
            SELECT 1 FROM ${audit_db_schema}.evidence_packs
            WHERE control_set = OLD.control_set
        ) THEN
            RAISE EXCEPTION
                'Cannot delete controls_to_control_set mapping (%, %): referenced by evidence_packs',
                OLD.control_id, OLD.control_set;
        END IF;
        IF EXISTS (
            SELECT 1
            FROM ${audit_db_schema}.evidence_pack_items  epi
            JOIN ${audit_db_schema}.evidence_packs        ep  ON ep.pack_id    = epi.pack_id
            WHERE epi.control_id = OLD.control_id
              AND ep.control_set  = OLD.control_set
        ) THEN
            RAISE EXCEPTION
                'Cannot delete controls_to_control_set mapping (%, %): referenced by evidence_pack_items',
                OLD.control_id, OLD.control_set;
        END IF;
        RETURN OLD;
    END IF;

    -- Block UPDATE of control_id or control_set when this specific mapping is already
    -- referenced; join through evidence_packs to match both OLD.control_id and OLD.control_set.
    IF (OLD.control_id IS DISTINCT FROM NEW.control_id
        OR OLD.control_set IS DISTINCT FROM NEW.control_set) THEN
        IF EXISTS (
            SELECT 1 FROM ${audit_db_schema}.evidence_packs
            WHERE control_set = OLD.control_set
        ) OR EXISTS (
            SELECT 1
            FROM ${audit_db_schema}.evidence_pack_items  epi
            JOIN ${audit_db_schema}.evidence_packs        ep  ON ep.pack_id    = epi.pack_id
            WHERE epi.control_id = OLD.control_id
              AND ep.control_set  = OLD.control_set
        ) THEN
            RAISE EXCEPTION
                'Cannot change controls_to_control_set mapping (%, %): referenced by existing evidence data',
                OLD.control_id, OLD.control_set;
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_controls_to_control_set_immutable
    ON ${audit_db_schema}.controls_to_control_set;

CREATE TRIGGER trg_controls_to_control_set_immutable
    BEFORE INSERT OR UPDATE OR DELETE ON ${audit_db_schema}.controls_to_control_set
    FOR EACH ROW EXECUTE FUNCTION ${audit_db_schema}.prevent_referenced_control_set_mutation();
