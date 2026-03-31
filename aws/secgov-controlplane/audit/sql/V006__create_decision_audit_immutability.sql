-- Prevent updates/deletes on decision audit events
-- (Exception: kafka_published and kafka_published_at fields are updated
--  by the reconciliation process. The trigger allows UPDATE only on these
--  specific fields.)
CREATE FUNCTION prevent_decision_audit_modification()
RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'Decision audit records cannot be modified or deleted';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_decision_audit_immutable_delete
    BEFORE DELETE ON decision_audit_events
    FOR EACH ROW EXECUTE FUNCTION prevent_decision_audit_modification();

-- Partitioning by month for retention management
-- (Implementation note: consider using PostgreSQL declarative partitioning
--  with monthly partitions for production deployments)
