-- ============================================================
-- UNIFIED AUDIT EVENT READ STORE (MVP — PostgreSQL)
-- ============================================================
-- Written by: pg-audit-writer Kafka consumer
-- Read by:    Decision Service, Waiver Service, Evidence Service
-- Source:     secgov.audit.events Kafka topic
--
-- This is the SINGLE audit event table for all services.
-- No service writes directly to this table — all events flow
-- through Kafka. The pg-audit-writer consumer is the sole writer.
--
-- At GA, this table is decommissioned and replaced by the
-- ClickHouse equivalent. The schema structure is identical.
-- ============================================================

-- NOTE: If an existing table lives in the public schema, migrate its data
DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM information_schema.tables
        WHERE table_schema = 'public' AND table_name = 'audit_events'
    ) AND NOT EXISTS (
        SELECT 1 FROM information_schema.tables
        WHERE table_schema = '${audit_db_schema}' AND table_name = 'audit_events'
    ) THEN
        -- ensure schema exists
        EXECUTE format('CREATE SCHEMA IF NOT EXISTS %I', '${audit_db_schema}');

        -- create table structure in new schema like the existing public table
        EXECUTE format('CREATE TABLE %I.audit_events (LIKE public.audit_events INCLUDING DEFAULTS INCLUDING CONSTRAINTS INCLUDING STORAGE)', '${audit_db_schema}');

        -- copy data from public to new schema
        EXECUTE format('INSERT INTO %I.audit_events SELECT * FROM public.audit_events', '${audit_db_schema}');
        RAISE NOTICE 'Migrated public.audit_events -> %', ('${audit_db_schema}' || '.audit_events');
    END IF;
END$$;

-- Create table only if it doesn't already exist in target schema
CREATE TABLE IF NOT EXISTS ${audit_db_schema}.audit_events (
    -- ========================================
    -- Identity
    -- ========================================
    event_id                UUID        PRIMARY KEY,
    event_type              VARCHAR(100) NOT NULL,          -- Namespaced: policy.decision.made, waiver.approved, evidence.pack.generated
    event_version           VARCHAR(20)  NOT NULL DEFAULT '1.0',

    -- ========================================
    -- Tenant
    -- ========================================
    tenant_id               VARCHAR(255) NOT NULL,

    -- ========================================
    -- Temporal
    -- ========================================
    timestamp               TIMESTAMPTZ  NOT NULL,

    -- ========================================
    -- Actor
    -- ========================================
    actor_id                VARCHAR(255) NOT NULL,          -- User UUID or service account ID
    actor_roles             JSONB        NOT NULL DEFAULT '[]'::jsonb,

    -- ========================================
    -- Resource
    -- ========================================
    resource_type           VARCHAR(100) NOT NULL,          -- api, graphql, connector, waiver, evidence_pack, tool, marketplace_item
    resource_id             VARCHAR(500) NOT NULL,          -- URI, waiver_id, pack_id, connector name, etc.
    action                  VARCHAR(100) NOT NULL,          -- GET, POST, approve, reject, generate, export, execute, etc.

    -- ========================================
    -- Payload (service-specific context)
    -- ========================================
    -- All service-specific and event-type-specific data lives here.
    -- This field is the extensibility point — each service defines
    -- its own payload contract (documented below) without requiring
    -- schema changes to the audit table.
    payload                 JSONB        NOT NULL DEFAULT '{}'::jsonb,

    -- ========================================
    -- Tracing
    -- ========================================
    trace_id                VARCHAR(255) NOT NULL,          -- OpenTelemetry / x-trace-id
    request_id              VARCHAR(255),                   -- x-request-id (optional — Decision Service always provides; others may not)

    -- ========================================
    -- Provenance
    -- ========================================
    service                 VARCHAR(100) NOT NULL,          -- decision-service, waiver-service, evidence-service, hub, connectors, etc.
    region                  VARCHAR(50)  NOT NULL,          -- Infrastructure-asserted region

    -- ========================================
    -- Cryptographic Integrity (null in MVP, populated at GA)
    -- ========================================
    previous_event_hash     VARCHAR(128),                   -- SHA-256 hash of preceding event in per-tenant sequence
    signature               TEXT                            -- RSA-SHA256 signature over event payload
);
