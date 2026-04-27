-- ============================================================
-- IMMUTABILITY ENFORCEMENT
-- ============================================================

CREATE FUNCTION prevent_audit_modification()
RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'Audit event records cannot be modified or deleted';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_audit_immutable_update
    BEFORE UPDATE ON audit_events
    FOR EACH ROW EXECUTE FUNCTION prevent_audit_modification();

CREATE TRIGGER trg_audit_immutable_delete
    BEFORE DELETE ON audit_events
    FOR EACH ROW EXECUTE FUNCTION prevent_audit_modification();

-- ============================================================
-- RBAC: INSERT-only access for the Kafka consumer service account
-- ============================================================
-- GRANT INSERT ON audit_events TO pg_audit_writer_svc;
-- REVOKE UPDATE, DELETE ON audit_events FROM pg_audit_writer_svc;

-- ============================================================
-- PARTITIONING (recommended for production)
-- ============================================================
-- Consider PostgreSQL declarative partitioning by month:
--   CREATE TABLE audit_events (...) PARTITION BY RANGE (timestamp);
--   CREATE TABLE audit_events_2025_01 PARTITION OF audit_events
--       FOR VALUES FROM ('2025-01-01') TO ('2025-02-01');
-- This enables efficient partition pruning for time-window queries
-- and simplified retention management (DROP PARTITION vs DELETE).
