TABLE_QUERY = """
SELECT table_name
FROM information_schema.tables
WHERE table_schema = 'public'
"""

PROJECTS_SCHEMA = """
CREATE TABLE IF NOT EXISTS {schema}.projects (
    id UUID PRIMARY KEY,
    project_status VARCHAR(64) NOT NULL DEFAULT 'active',
    purged_at TIMESTAMPTZ NULL,
    tenant_id UUID NOT NULL,
    CONSTRAINT projects_tenant_status_uq UNIQUE (tenant_id, project_status)
)
"""

PROJECTS_TABLE_NAME = "projects"
PROJECTS_REQUIRED_COLUMNS = {
    "project_status": "VARCHAR(64) NOT NULL DEFAULT 'active'",
    "purged_at": "TIMESTAMPTZ NULL",
}
