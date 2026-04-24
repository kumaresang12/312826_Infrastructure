-- ============================================================
-- INDEXES
-- ============================================================

-- Primary query pattern: tenant-scoped, time-ordered, filtered by event type
CREATE INDEX IF NOT EXISTS idx_audit_tenant_type_ts
    ON ${audit_db_schema}.audit_events(tenant_id, event_type, timestamp);

-- Decision queries: tenant + decision outcome over time
-- (decision is extracted from payload, but for MVP performance
--  we index a generated column or rely on JSONB index)
CREATE INDEX IF NOT EXISTS idx_audit_tenant_ts
    ON ${audit_db_schema}.audit_events(tenant_id, timestamp);

-- Service provenance: find all events from a specific service
CREATE INDEX IF NOT EXISTS idx_audit_service_ts
    ON ${audit_db_schema}.audit_events(service, timestamp);

-- Trace correlation: find all events in a distributed trace
CREATE INDEX IF NOT EXISTS idx_audit_trace
    ON ${audit_db_schema}.audit_events(trace_id)
    WHERE trace_id IS NOT NULL;

-- Run correlation: find all events in a specific run
CREATE INDEX IF NOT EXISTS idx_audit_run
    ON ${audit_db_schema}.audit_events(request_id)
    WHERE request_id IS NOT NULL;

-- Resource lookup: find all events for a specific resource
CREATE INDEX IF NOT EXISTS idx_audit_resource
    ON ${audit_db_schema}.audit_events(tenant_id, resource_type, resource_id, timestamp);

-- Payload-specific indexes for high-frequency query patterns:

-- Decision outcome (Decision Service events)
CREATE INDEX IF NOT EXISTS idx_audit_decision_outcome
    ON ${audit_db_schema}.audit_events(tenant_id, timestamp)
    WHERE event_type IN ('policy.decision.made', 'policy.decision.denied');

-- Waiver lifecycle (Waiver Service events)
CREATE INDEX IF NOT EXISTS idx_audit_waiver_lifecycle
    ON ${audit_db_schema}.audit_events(tenant_id, timestamp)
    WHERE event_type LIKE 'waiver.%';

-- Evidence pack lifecycle (Evidence Service events)
CREATE INDEX IF NOT EXISTS idx_audit_evidence_lifecycle
    ON ${audit_db_schema}.audit_events(tenant_id, timestamp)
    WHERE event_type LIKE 'evidence.%';

-- JSONB payload index for flexible queries into service-specific fields
CREATE INDEX IF NOT EXISTS idx_audit_payload_gin
    ON ${audit_db_schema}.audit_events USING GIN (payload jsonb_path_ops);
