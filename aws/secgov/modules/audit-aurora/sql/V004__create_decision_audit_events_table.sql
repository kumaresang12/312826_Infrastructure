-- ============================================================
-- DECISION SERVICE AUDIT SCHEMA
-- ============================================================

-- Decision audit events (append-only, local write-ahead)
-- This table serves as the local record of every policy decision.
-- Audit events are published to Kafka from this table; the startup
-- reconciliation job uses this table to detect and re-publish any
-- events that failed to reach Kafka.
CREATE TABLE IF NOT EXISTS ${audit_db_schema}.decision_audit_events (
    event_id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    -- Decision context
    decision_id         UUID NOT NULL,                  -- OPA decision ID (as applicable)
    trace_id            UUID NOT NULL,                  -- x-trace-id from API request
    request_id          UUID NOT NULL,                  -- x-request-id from API request
    tenant_id           VARCHAR(255) NOT NULL,          -- Extracted from JWT realm
    -- Decision outcome
    decision            VARCHAR(10) NOT NULL,           -- allow / deny
    policy_version      VARCHAR(50) NOT NULL,           -- Policy version used for evaluation
    -- Request context (masked as configured)
    request_payload     JSONB NOT NULL,                 -- Full API request (sensitive fields masked)
    -- Response context (masked as configured)
    response_payload    JSONB NOT NULL,                 -- Full API response (sensitive fields masked)
    -- Actor context
    actor_username      VARCHAR(255),                   -- preferred_username from JWT
    actor_roles         JSONB,                          -- Mapped roles array
    -- Resource context
    api_uri             VARCHAR(500),                   -- API endpoint (if REST request)
    api_verb            VARCHAR(10),                    -- HTTP method (if REST request)
    graphql_type        VARCHAR(20),                    -- query/mutation/subscription (if GraphQL request)
    graphql_operation   VARCHAR(255),                   -- Operation name (if GraphQL request)
    -- Classification context (if provided)
    data_class          VARCHAR(50),                    -- public/confidential/restricted
    target_region       VARCHAR(50),                    -- Cross-region target (if applicable)
    -- Denial details
    denial_reasons      JSONB DEFAULT '[]'::jsonb,      -- Array of denial reason objects
    -- Metadata
    client_azp          VARCHAR(255),                   -- Authorized party from JWT
    client_aud          JSONB,                          -- Audience from JWT
    source_region       VARCHAR(50),                    -- Region from JWT custom claim
    timestamp           TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    evaluation_time_ms  INT,                            -- OPA evaluation latency in milliseconds
    -- Kafka publish tracking (for reconciliation)
    kafka_published     BOOLEAN NOT NULL DEFAULT false, -- Whether event was successfully published to Kafka
    kafka_published_at  TIMESTAMPTZ,                    -- Timestamp of successful Kafka publish
    version             INT NOT NULL DEFAULT 1,         -- Optimistic concurrency for reconciliation
    -- Constraints
    CONSTRAINT chk_decision CHECK (decision IN ('allow', 'deny'))
);
