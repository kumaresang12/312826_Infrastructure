-- ============================================================
-- Evidence API — ISMS Baseline Controls Seed Data
-- ============================================================
-- Upserts the default ISMS baseline controls and their
-- compliance set mappings into the controls catalogue.
--
-- Controls  : 3  (ISMS-AUTH-001, ISMS-RES-001, ISMS-CON-001)
-- Set maps  : 5  (ISO27001 ×2, SOC2 ×2, RIAI ×1)
--
-- Uses idempotent inserts so re-running is safe:
-- controls use INSERT … ON CONFLICT to update changed rows,
-- and controls_to_control_set uses INSERT … WHERE NOT EXISTS
-- to leave existing mappings unchanged.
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
    'Access to systems and data must be governed by RBAC and/or ABAC policies that enforce least privilege, with permissions scoped to job function or service need, role or attribute assignments documented, and authorization decisions enforced and reviewable during the audit window.',
    '[{"name":"entitlement_review","description":"Verify sampled user and service accounts have only approved roles, attributes, and permissions required for their function and that excessive access is removed."},{"name":"authorization_enforcement_test","description":"Verify the policy engine permits approved access paths and denies requests outside assigned roles or attributes."}]'::jsonb,
    '[{"type":"policy","path":"rbac_abac_policy","filename":"rbac_abac_policy.json","filter":{},"description":"Current RBAC/ABAC policy definitions showing roles, attributes, permissions, and scope boundaries."},{"type":"audit_event","pattern":"export.*","filename":"role_attribute_assignments.csv","filter":{},"description":"User and service role/attribute assignment export for the audit window."},{"type":"audit_event","pattern":"access_review.*","filename":"access_review_report.pdf","filter":{},"description":"Periodic access review or entitlement attestation demonstrating least-privilege validation and remediation of excessive access."},{"type":"audit_event","pattern":"policy.decision.*","filename":"authorization_policy_decisions.csv","filter":{},"description":"Authorization decision events, including allowed and denied requests, demonstrating policy enforcement against assigned roles or attributes."}]'::jsonb,
    'quarterly',
    'platform',
    'Proves that least-privilege access is defined and enforced through RBAC/ABAC policy, documented role or attribute assignments, periodic entitlement review, and authorization decision evidence.',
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
    '[{"type":"audit_event","pattern":"policy.decision.made","filter":{"outcome":"denied","reason_code":["CROSS_REGION_RESTRICTED","CROSS_REGION_NOT_ALLOWED"]},"description":"All policy decisions where cross-region data movement was restricted or not allowed under tenant residency policy.","filename":"residency_violations.csv"}]'::jsonb,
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
    '[{"type":"audit_event","pattern":"policy.decision.made","filter":{"outcome":"denied","reason_code":["CONNECTOR_ID_REQUIRED","CONNECTOR_NOT_FOUND","CONNECTOR_DISABLED","CONNECTOR_REGION_DENIED","CONNECTOR_CLASSIFICATION_DENIED","CONNECTOR_ROLE_DENIED","CONNECTOR_ACTION_DENIED"]},"description":"All policy decisions related to connector access gate failures and policy enforcement violations.","filename":"connector_violations.csv"}]'::jsonb,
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
-- Stable UUIDs are maintained inline in this migration for these baseline
-- control-to-control-set mappings.
-- Strategy: skip the insert when the (control_id, control_set) pair already exists
-- (idempotent re-run). A PK conflict on `id` for a *different* mapping is a data-
-- corruption signal and is intentionally allowed to fail fast.
INSERT INTO ${audit_db_schema}.controls_to_control_set (id, control_id, control_set)
SELECT 'a1b2c3d4-e5f6-4a7b-8c9d-0e1f2a3b4c5d'::uuid, 'ISMS-AUTH-001', 'ISO27001'
WHERE NOT EXISTS (
    SELECT 1 FROM ${audit_db_schema}.controls_to_control_set
    WHERE control_id = 'ISMS-AUTH-001' AND control_set = 'ISO27001'
);

INSERT INTO ${audit_db_schema}.controls_to_control_set (id, control_id, control_set)
SELECT 'b2c3d4e5-f6a7-4b8c-9d0e-1f2a3b4c5d6e'::uuid, 'ISMS-AUTH-001', 'SOC2'
WHERE NOT EXISTS (
    SELECT 1 FROM ${audit_db_schema}.controls_to_control_set
    WHERE control_id = 'ISMS-AUTH-001' AND control_set = 'SOC2'
);

INSERT INTO ${audit_db_schema}.controls_to_control_set (id, control_id, control_set)
SELECT 'c3d4e5f6-a7b8-4c9d-ae1f-2a3b4c5d6e7f'::uuid, 'ISMS-RES-001', 'ISO27001'
WHERE NOT EXISTS (
    SELECT 1 FROM ${audit_db_schema}.controls_to_control_set
    WHERE control_id = 'ISMS-RES-001' AND control_set = 'ISO27001'
);

INSERT INTO ${audit_db_schema}.controls_to_control_set (id, control_id, control_set)
SELECT 'd4e5f6a7-b8c9-4d0e-bf2a-3b4c5d6e7f80'::uuid, 'ISMS-RES-001', 'SOC2'
WHERE NOT EXISTS (
    SELECT 1 FROM ${audit_db_schema}.controls_to_control_set
    WHERE control_id = 'ISMS-RES-001' AND control_set = 'SOC2'
);

INSERT INTO ${audit_db_schema}.controls_to_control_set (id, control_id, control_set)
SELECT 'e5f6a7b8-c9d0-4e1f-8a3b-4c5d6e7f8091'::uuid, 'ISMS-CON-001', 'RIAI'
WHERE NOT EXISTS (
    SELECT 1 FROM ${audit_db_schema}.controls_to_control_set
    WHERE control_id = 'ISMS-CON-001' AND control_set = 'RIAI'
);
