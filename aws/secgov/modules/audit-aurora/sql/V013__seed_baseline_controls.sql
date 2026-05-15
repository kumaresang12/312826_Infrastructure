-- ============================================================
-- Evidence API — ISMS Baseline Controls Seed Data
-- ============================================================
-- Upserts the default ISMS baseline controls and their
-- compliance set mappings into the controls catalogue.
--
-- Controls  : 3  (ISMS-AUTH-001, ISMS-RES-001, ISMS-CON-001)
-- Set maps  : 5  (ISO27001 ×2, SOC2 ×2, RIAI ×1)
--
-- Uses INSERT … ON CONFLICT so re-running is safe and
-- existing rows with different data are updated in place
-- (controls) or left unchanged (controls_to_control_set).
--
-- Replaces: init_baseline_controls.sh
--           (local developer seed script)
-- ============================================================

SET search_path TO ${audit_db_schema};

-- ============================================================
-- controls
-- ============================================================


-- ISMS-AUTH-001: Least Privilege RBAC/ABAC
INSERT INTO ${audit_db_schema}.controls
    (control_id, title, statement,
     required_tests, required_evidence,
     frequency, owner, description,
     related_controls, is_active, version)
VALUES (
    'ISMS-AUTH-001',
    'Least Privilege RBAC/ABAC',
    'Every access decision made by the policy enforcement engine must be recorded as an audit event to ensure complete auditability of all authorization actions across the platform.',
    '[]'::jsonb,
    '[{"type":"audit_event","pattern":"policy.decision.*","filter":{},"description":"All policy decisions (allow and deny) recorded by the policy enforcement engine during the audit window.","filename":"authorization_policy_decisions.csv"}]'::jsonb,
    'quarterly',
    'platform',
    'Proves that every access decision made by the policy engine is recorded for audit and investigation.',
    '[]'::jsonb,
    true,
    1
)
ON CONFLICT (control_id) DO UPDATE SET
    title             = EXCLUDED.title,
    statement         = EXCLUDED.statement,
    required_tests    = EXCLUDED.required_tests,
    required_evidence = EXCLUDED.required_evidence,
    frequency         = EXCLUDED.frequency,
    owner             = EXCLUDED.owner,
    description       = EXCLUDED.description,
    related_controls  = EXCLUDED.related_controls,
    is_active         = EXCLUDED.is_active,
    updated_at        = NOW(),
    version           = EXCLUDED.version;

-- ISMS-RES-001: Data Residency Enforcement
INSERT INTO ${audit_db_schema}.controls
    (control_id, title, statement,
     required_tests, required_evidence,
     frequency, owner, description,
     related_controls, is_active, version)
VALUES (
    'ISMS-RES-001',
    'Data Residency Enforcement',
    'All cross-region data movement restrictions must be enforced by the policy engine and all residency-related denial events must be captured for audit, covering CROSS_REGION_RESTRICTED and CROSS_REGION_NOT_ALLOWED reason codes.',
    '[]'::jsonb,
    '[{"type":"audit_event","pattern":"policy.decision.denied","filter":{"reason_code":["CROSS_REGION_RESTRICTED","CROSS_REGION_NOT_ALLOWED"]},"description":"All policy decisions where cross-region data movement was restricted or not allowed under tenant residency policy.","filename":"residency_violations.csv"}]'::jsonb,
    'quarterly',
    'platform',
    'Proves that data residency constraints are actively enforced and all cross-region violations are captured in the audit log.',
    '[]'::jsonb,
    true,
    1
)
ON CONFLICT (control_id) DO UPDATE SET
    title             = EXCLUDED.title,
    statement         = EXCLUDED.statement,
    required_tests    = EXCLUDED.required_tests,
    required_evidence = EXCLUDED.required_evidence,
    frequency         = EXCLUDED.frequency,
    owner             = EXCLUDED.owner,
    description       = EXCLUDED.description,
    related_controls  = EXCLUDED.related_controls,
    is_active         = EXCLUDED.is_active,
    updated_at        = NOW(),
    version           = EXCLUDED.version;

-- ISMS-CON-001: Deny-by-Default Connector Policy
INSERT INTO ${audit_db_schema}.controls
    (control_id, title, statement,
     required_tests, required_evidence,
     frequency, owner, description,
     related_controls, is_active, version)
VALUES (
    'ISMS-CON-001',
    'Deny-by-Default Connector Policy',
    'All connector access violations — including gate failures (missing ID, unknown connector, disabled connector) and policy denials (region, classification, role, and action restrictions) — must be enforced by the policy engine and captured as audit events.',
    '[]'::jsonb,
    '[{"type":"audit_event","pattern":"policy.decision.denied","filter":{"reason_code":["CONNECTOR_ID_REQUIRED","CONNECTOR_NOT_FOUND","CONNECTOR_DISABLED","CONNECTOR_REGION_DENIED","CONNECTOR_CLASSIFICATION_DENIED","CONNECTOR_ROLE_DENIED","CONNECTOR_ACTION_DENIED"]},"description":"All policy decisions related to connector access gate failures and policy enforcement violations.","filename":"connector_violations.csv"}]'::jsonb,
    'quarterly',
    'platform',
    'Proves that all connector governance controls (gate validation and policy enforcement) are actively enforced and all violation events are captured for audit.',
    '[]'::jsonb,
    true,
    1
)
ON CONFLICT (control_id) DO UPDATE SET
    title             = EXCLUDED.title,
    statement         = EXCLUDED.statement,
    required_tests    = EXCLUDED.required_tests,
    required_evidence = EXCLUDED.required_evidence,
    frequency         = EXCLUDED.frequency,
    owner             = EXCLUDED.owner,
    description       = EXCLUDED.description,
    related_controls  = EXCLUDED.related_controls,
    is_active         = EXCLUDED.is_active,
    updated_at        = NOW(),
    version           = EXCLUDED.version;

-- ============================================================
-- controls_to_control_set
-- ============================================================
-- Stable UUIDs sourced from seed-controls-isms-baseline.json.
-- ON CONFLICT covers both the PK (id) and the unique constraint on (control_id, control_set).
-- Using DO NOTHING on the unique index ensures that if the same mapping already exists under
-- a different id this migration leaves it untouched rather than failing.

-- ON CONFLICT (control_id, control_set) targets the unique index columns directly.
-- ON CONFLICT ON CONSTRAINT only works with constraints created via ALTER TABLE ADD CONSTRAINT,
-- not with CREATE UNIQUE INDEX, so the column list form must be used here.
INSERT INTO ${audit_db_schema}.controls_to_control_set (id, control_id, control_set)
VALUES ('a1b2c3d4-e5f6-4a7b-8c9d-0e1f2a3b4c5d', 'ISMS-AUTH-001', 'ISO27001')
ON CONFLICT (control_id, control_set) DO NOTHING;

INSERT INTO ${audit_db_schema}.controls_to_control_set (id, control_id, control_set)
VALUES ('b2c3d4e5-f6a7-4b8c-9d0e-1f2a3b4c5d6e', 'ISMS-AUTH-001', 'SOC2')
ON CONFLICT (control_id, control_set) DO NOTHING;

INSERT INTO ${audit_db_schema}.controls_to_control_set (id, control_id, control_set)
VALUES ('c3d4e5f6-a7b8-4c9d-ae1f-2a3b4c5d6e7f', 'ISMS-RES-001', 'ISO27001')
ON CONFLICT (control_id, control_set) DO NOTHING;

INSERT INTO ${audit_db_schema}.controls_to_control_set (id, control_id, control_set)
VALUES ('d4e5f6a7-b8c9-4d0e-bf2a-3b4c5d6e7f80', 'ISMS-RES-001', 'SOC2')
ON CONFLICT (control_id, control_set) DO NOTHING;

INSERT INTO ${audit_db_schema}.controls_to_control_set (id, control_id, control_set)
VALUES ('e5f6a7b8-c9d0-4e1f-8a3b-4c5d6e7f8091', 'ISMS-CON-001', 'RIAI')
ON CONFLICT (control_id, control_set) DO NOTHING;
