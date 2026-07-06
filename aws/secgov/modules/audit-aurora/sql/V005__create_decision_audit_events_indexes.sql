-- Indexes for performance
CREATE INDEX idx_decision_audit_tenant     ON decision_audit_events(tenant_id);
CREATE INDEX idx_decision_audit_timestamp  ON decision_audit_events(timestamp);
CREATE INDEX idx_decision_audit_decision   ON decision_audit_events(tenant_id, decision, timestamp);
CREATE INDEX idx_decision_audit_trace      ON decision_audit_events(trace_id);
CREATE INDEX idx_decision_audit_run        ON decision_audit_events(request_id);
CREATE INDEX idx_decision_audit_api        ON decision_audit_events(tenant_id, api_uri, api_verb)
    WHERE api_uri IS NOT NULL;
CREATE INDEX idx_decision_audit_graphql    ON decision_audit_events(tenant_id, graphql_type, graphql_operation)
    WHERE graphql_type IS NOT NULL;
-- Index for reconciliation job (find unpublished events)
CREATE INDEX idx_decision_audit_unpublished ON decision_audit_events(kafka_published, timestamp)
    WHERE kafka_published = false;
