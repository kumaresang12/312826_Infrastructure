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
