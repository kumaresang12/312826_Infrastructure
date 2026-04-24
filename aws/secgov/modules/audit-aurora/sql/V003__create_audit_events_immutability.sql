-- ============================================================
-- IMMUTABILITY ENFORCEMENT
-- ============================================================

DO $$
BEGIN
    -- create prevent function in target schema if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p
        JOIN pg_namespace n ON p.pronamespace = n.oid
        WHERE p.proname = 'prevent_audit_modification' AND n.nspname = '${audit_db_schema}'
    ) THEN
        EXECUTE format($f$
            CREATE FUNCTION %I.prevent_audit_modification()
            RETURNS TRIGGER AS $$
            BEGIN
                RAISE EXCEPTION 'Audit event records cannot be modified or deleted';
            END;
            $$ LANGUAGE plpgsql;
        $f$, '${audit_db_schema}');
    END IF;

    -- create triggers only if target table exists and triggers are absent
    IF EXISTS (
        SELECT 1 FROM information_schema.tables
        WHERE table_schema = '${audit_db_schema}' AND table_name = 'audit_events'
    ) THEN
        IF NOT EXISTS (
            SELECT 1 FROM pg_trigger t JOIN pg_class c ON t.tgrelid = c.oid JOIN pg_namespace n ON c.relnamespace = n.oid
            WHERE t.tgname = 'trg_audit_immutable_update' AND n.nspname = '${audit_db_schema}'
        ) THEN
            EXECUTE format('CREATE TRIGGER trg_audit_immutable_update BEFORE UPDATE ON %I.audit_events FOR EACH ROW EXECUTE FUNCTION %I.prevent_audit_modification();', '${audit_db_schema}', '${audit_db_schema}');
        END IF;

        IF NOT EXISTS (
            SELECT 1 FROM pg_trigger t JOIN pg_class c ON t.tgrelid = c.oid JOIN pg_namespace n ON c.relnamespace = n.oid
            WHERE t.tgname = 'trg_audit_immutable_delete' AND n.nspname = '${audit_db_schema}'
        ) THEN
            EXECUTE format('CREATE TRIGGER trg_audit_immutable_delete BEFORE DELETE ON %I.audit_events FOR EACH ROW EXECUTE FUNCTION %I.prevent_audit_modification();', '${audit_db_schema}', '${audit_db_schema}');
        END IF;
    END IF;
END$$;

-- ============================================================
-- RBAC: INSERT-only access for the Kafka consumer service account
-- ============================================================
-- GRANT INSERT ON ${audit_db_schema}.audit_events TO pg_audit_writer_svc;
-- REVOKE UPDATE, DELETE ON ${audit_db_schema}.audit_events FROM pg_audit_writer_svc;

-- ============================================================
-- PARTITIONING (recommended for production)
-- ============================================================
-- Consider PostgreSQL declarative partitioning by month:
--   CREATE TABLE audit_events (...) PARTITION BY RANGE (timestamp);
--   CREATE TABLE audit_events_2025_01 PARTITION OF audit_events
--       FOR VALUES FROM ('2025-01-01') TO ('2025-02-01');
-- This enables efficient partition pruning for time-window queries
-- and simplified retention management (DROP PARTITION vs DELETE).
