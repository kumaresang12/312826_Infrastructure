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
    'Access to systems and data must be governed by RBAC and/or ABAC policies that enforce least privilege, with permissions scoped to job function or service need, role or attribute assignments documented, and authorization decisions enforced and reviewable during the audit window.',
    '[{"name":"entitlement_review","description":"Verify sampled user and service accounts have only approved roles, attributes, and permissions required for their function and that excessive access is removed."},{"name":"authorization_enforcement_test","description":"Verify the policy engine permits approved access paths and denies requests outside assigned roles or attributes."}]'::jsonb,
    '[{"type":"policy","pattern":"rbac_abac_policy.*","filter":{},"description":"Current RBAC/ABAC policy definitions showing roles, attributes, permissions, and scope boundaries.","filename":"rbac_abac_policy.json"},{"type":"audit_event","pattern":"export.*","filter":{},"description":"User and service role/attribute assignment export for the audit window.","filename":"role_attribute_assignments.csv"},{"type":"audit_event","pattern":"access_review.*","filter":{},"description":"Periodic access review or entitlement attestation demonstrating least-privilege validation and remediation of excessive access.","filename":"access_review_report.pdf"},{"type":"audit_event","pattern":"policy.decision.*","filter":{},"description":"Authorization decision events, including allowed and denied requests, demonstrating policy enforcement against assigned roles or attributes.","filename":"authorization_policy_decisions.csv"}]'::jsonb,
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

-- ON CONFLICT (control_id, control_set) handles duplicate unique-index conflicts.
-- A separate PK conflict on `id` (stable UUID reused for a different mapping) is
-- prevented by the WHERE NOT EXISTS guard, which skips the insert when either
-- the id or the (control_id, control_set) pair already exists.
INSERT INTO ${audit_db_schema}.controls_to_control_set (id, control_id, control_set)
SELECT 'a1b2c3d4-e5f6-4a7b-8c9d-0e1f2a3b4c5d'::uuid, 'ISMS-AUTH-001', 'ISO27001'
WHERE NOT EXISTS (
    SELECT 1 FROM ${audit_db_schema}.controls_to_control_set
    WHERE id = 'a1b2c3d4-e5f6-4a7b-8c9d-0e1f2a3b4c5d'
       OR (control_id = 'ISMS-AUTH-001' AND control_set = 'ISO27001')
);

INSERT INTO ${audit_db_schema}.controls_to_control_set (id, control_id, control_set)
SELECT 'b2c3d4e5-f6a7-4b8c-9d0e-1f2a3b4c5d6e'::uuid, 'ISMS-AUTH-001', 'SOC2'
WHERE NOT EXISTS (
    SELECT 1 FROM ${audit_db_schema}.controls_to_control_set
    WHERE id = 'b2c3d4e5-f6a7-4b8c-9d0e-1f2a3b4c5d6e'
       OR (control_id = 'ISMS-AUTH-001' AND control_set = 'SOC2')
);

INSERT INTO ${audit_db_schema}.controls_to_control_set (id, control_id, control_set)
SELECT 'c3d4e5f6-a7b8-4c9d-ae1f-2a3b4c5d6e7f'::uuid, 'ISMS-RES-001', 'ISO27001'
WHERE NOT EXISTS (
    SELECT 1 FROM ${audit_db_schema}.controls_to_control_set
    WHERE id = 'c3d4e5f6-a7b8-4c9d-ae1f-2a3b4c5d6e7f'
       OR (control_id = 'ISMS-RES-001' AND control_set = 'ISO27001')
);

INSERT INTO ${audit_db_schema}.controls_to_control_set (id, control_id, control_set)
SELECT 'd4e5f6a7-b8c9-4d0e-bf2a-3b4c5d6e7f80'::uuid, 'ISMS-RES-001', 'SOC2'
WHERE NOT EXISTS (
    SELECT 1 FROM ${audit_db_schema}.controls_to_control_set
    WHERE id = 'd4e5f6a7-b8c9-4d0e-bf2a-3b4c5d6e7f80'
       OR (control_id = 'ISMS-RES-001' AND control_set = 'SOC2')
);

INSERT INTO ${audit_db_schema}.controls_to_control_set (id, control_id, control_set)
SELECT 'e5f6a7b8-c9d0-4e1f-8a3b-4c5d6e7f8091'::uuid, 'ISMS-CON-001', 'RIAI'
WHERE NOT EXISTS (
    SELECT 1 FROM ${audit_db_schema}.controls_to_control_set
    WHERE id = 'e5f6a7b8-c9d0-4e1f-8a3b-4c5d6e7f8091'
       OR (control_id = 'ISMS-CON-001' AND control_set = 'RIAI')
);
