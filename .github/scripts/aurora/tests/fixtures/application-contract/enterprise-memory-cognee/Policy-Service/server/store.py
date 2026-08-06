POLICY_SCHEMA = """
CREATE TABLE IF NOT EXISTS {schema}.policy_templates (
    id UUID PRIMARY KEY,
    name TEXT NOT NULL,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT policy_templates_name_uq UNIQUE (name)
)
"""
