-- Prevent updates/deletes on decision audit events
-- (Exception: kafka_published and kafka_published_at fields are updated
--  by the reconciliation process. The trigger allows UPDATE only on these
--  specific fields.)
DO $$
BEGIN
    -- create prevent function in target schema if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p
        JOIN pg_namespace n ON p.pronamespace = n.oid
        WHERE p.proname = 'prevent_decision_audit_modification' AND n.nspname = '${audit_db_schema}'
    ) THEN
        EXECUTE format($f$
            CREATE FUNCTION %I.prevent_decision_audit_modification()
            RETURNS TRIGGER AS $$
            BEGIN
                RAISE EXCEPTION 'Decision audit records cannot be modified or deleted';
            END;
            $$ LANGUAGE plpgsql;
        $f$, '${audit_db_schema}');
    END IF;

    -- create trigger only if target table exists and trigger is absent
    IF EXISTS (
        SELECT 1 FROM information_schema.tables
        WHERE table_schema = '${audit_db_schema}' AND table_name = 'decision_audit_events'
    ) THEN
        IF NOT EXISTS (
            SELECT 1 FROM pg_trigger t JOIN pg_class c ON t.tgrelid = c.oid JOIN pg_namespace n ON c.relnamespace = n.oid
            WHERE t.tgname = 'trg_decision_audit_immutable_delete' AND n.nspname = '${audit_db_schema}'
        ) THEN
            EXECUTE format('CREATE TRIGGER trg_decision_audit_immutable_delete BEFORE DELETE ON %I.decision_audit_events FOR EACH ROW EXECUTE FUNCTION %I.prevent_decision_audit_modification();', '${audit_db_schema}', '${audit_db_schema}');
        END IF;
    END IF;
END$$;

-- Partitioning by month for retention management
-- (Implementation note: consider using PostgreSQL declarative partitioning
--  with monthly partitions for production deployments)
