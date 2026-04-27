-- ============================================================
-- Move audit tables to ${audit_db_schema} schema
-- ============================================================

CREATE SCHEMA IF NOT EXISTS ${audit_db_schema};

ALTER TABLE public.audit_events SET SCHEMA ${audit_db_schema};
ALTER TABLE public.decision_audit_events SET SCHEMA ${audit_db_schema};

ALTER FUNCTION public.prevent_audit_modification() SET SCHEMA ${audit_db_schema};
ALTER FUNCTION public.prevent_decision_audit_modification() SET SCHEMA ${audit_db_schema};
