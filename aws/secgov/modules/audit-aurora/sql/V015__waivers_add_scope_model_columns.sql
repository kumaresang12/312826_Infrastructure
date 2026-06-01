-- ============================================================
-- V015__waivers_add_scope_model_columns.sql
-- ============================================================
-- Adds scope_model_id and scope_usage_type columns to the
-- waivers table to support model-scoped policy exceptions,
-- and creates the corresponding partial index for fast
-- policy-decision-time lookups.
--
-- These columns are defined in init_db.sh but were absent
-- from the V014 deployment of the existing Aurora schema.
-- ============================================================

SET search_path TO ${audit_db_schema};

-- ----------------------------------------------------------------
-- Add model scope columns
-- ----------------------------------------------------------------
ALTER TABLE ${audit_db_schema}.waivers
    ADD COLUMN IF NOT EXISTS scope_model_id   VARCHAR(255),
    ADD COLUMN IF NOT EXISTS scope_usage_type VARCHAR(100);

-- ----------------------------------------------------------------
-- Index for model-scoped active-waiver lookups
-- ----------------------------------------------------------------
-- Supports policy-decision-time checks of the form:
--   "Is there an approved waiver covering this tenant + resource +
--    model + usage type?"
-- Partial index (WHERE status = 'approved') keeps the index small
-- and avoids scanning terminal-state rows.
CREATE INDEX IF NOT EXISTS idx_waivers_scope_model_lookup
    ON ${audit_db_schema}.waivers(
        tenant_id, scope_resource_type, scope_resource_id,
        scope_model_id, scope_usage_type
    )
    WHERE status = 'approved';
