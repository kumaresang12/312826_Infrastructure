-- Indexes for performance
CREATE INDEX IF NOT EXISTS idx_decision_audit_tenant     ON ${audit_db_schema}.decision_audit_events(tenant_id);
CREATE INDEX IF NOT EXISTS idx_decision_audit_timestamp  ON ${audit_db_schema}.decision_audit_events(timestamp);
CREATE INDEX IF NOT EXISTS idx_decision_audit_decision   ON ${audit_db_schema}.decision_audit_events(tenant_id, decision, timestamp);
CREATE INDEX IF NOT EXISTS idx_decision_audit_trace      ON ${audit_db_schema}.decision_audit_events(trace_id);
CREATE INDEX IF NOT EXISTS idx_decision_audit_run        ON ${audit_db_schema}.decision_audit_events(request_id);
CREATE INDEX IF NOT EXISTS idx_decision_audit_api        ON ${audit_db_schema}.decision_audit_events(tenant_id, api_uri, api_verb)
    WHERE api_uri IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_decision_audit_graphql    ON ${audit_db_schema}.decision_audit_events(tenant_id, graphql_type, graphql_operation)
    WHERE graphql_type IS NOT NULL;
-- Index for reconciliation job (find unpublished events)
CREATE INDEX IF NOT EXISTS idx_decision_audit_unpublished ON ${audit_db_schema}.decision_audit_events(kafka_published, timestamp)
    WHERE kafka_published = false;
