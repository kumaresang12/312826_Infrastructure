-- ============================================================================
-- V016__waivers_rename_constraints_and_add_cancelled_check.sql
-- ============================================================================
-- Reconciles the live waivers table (created before V014 was finalised)
-- with the constraint names and new constraint introduced in V014.
--
-- Changes:
--   1. Rename chk_waiver_status            → chk_status
--   2. Rename chk_expires_after_requested  → chk_expires_future
--   3. Rename chk_approved_fields_coherent → chk_approved_fields
--   4. Rename chk_rejected_fields_coherent → chk_rejected_fields
--   5. Add    chk_cancelled_requires_cancelled_at (was absent from live DB)
-- ============================================================================

ALTER TABLE ${audit_db_schema}.waivers
    RENAME CONSTRAINT chk_waiver_status TO chk_status;

ALTER TABLE ${audit_db_schema}.waivers
    RENAME CONSTRAINT chk_expires_after_requested TO chk_expires_future;

ALTER TABLE ${audit_db_schema}.waivers
    RENAME CONSTRAINT chk_approved_fields_coherent TO chk_approved_fields;

ALTER TABLE ${audit_db_schema}.waivers
    RENAME CONSTRAINT chk_rejected_fields_coherent TO chk_rejected_fields;

ALTER TABLE ${audit_db_schema}.waivers
    ADD CONSTRAINT chk_cancelled_requires_cancelled_at
        CHECK (status <> 'cancelled' OR cancelled_at IS NOT NULL);
