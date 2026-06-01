-- ============================================================
-- Evidence API — Controls-to-Control-Set Join Table
-- ============================================================
-- Maps individual controls to named control sets (e.g. SOC2, ISO27001).
-- A control may belong to many sets; a set contains many controls.
--
-- Replaces: init_db.sh (local developer initialisation script)
-- ============================================================

SET search_path TO ${audit_db_schema};

CREATE TABLE IF NOT EXISTS ${audit_db_schema}.controls_to_control_set (
    id          VARCHAR(50)  PRIMARY KEY,
    control_id  VARCHAR(50)  NOT NULL,
    control_set VARCHAR(100) NOT NULL,
    CONSTRAINT fk_controls_to_control_set_control_id
        FOREIGN KEY (control_id)
        REFERENCES ${audit_db_schema}.controls(control_id)
);

-- Prevents the same (control_id, control_set) pair being inserted with a different ID,
-- which would produce duplicate entries in set lookups and distort control counts.
CREATE UNIQUE INDEX IF NOT EXISTS idx_controls_to_control_set_unique
    ON ${audit_db_schema}.controls_to_control_set(control_id, control_set);

CREATE INDEX IF NOT EXISTS idx_rel_controlset_control ON ${audit_db_schema}.controls_to_control_set(control_id);
CREATE INDEX IF NOT EXISTS idx_controls_controlset    ON ${audit_db_schema}.controls_to_control_set(control_set);