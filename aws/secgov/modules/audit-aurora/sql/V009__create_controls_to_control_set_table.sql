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
    control_set VARCHAR(50)  NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_rel_controlset_control ON ${audit_db_schema}.controls_to_control_set(control_id);
CREATE INDEX IF NOT EXISTS idx_controls_controlset    ON ${audit_db_schema}.controls_to_control_set(control_set);