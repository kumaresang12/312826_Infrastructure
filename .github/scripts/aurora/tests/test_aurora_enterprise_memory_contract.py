"""Focused tests for the Aurora Enterprise Memory Terraform DB contract check.

Run with:
  python -m pytest .github/scripts/aurora/tests/test_aurora_enterprise_memory_contract.py -v
"""

from __future__ import annotations

from contextlib import contextmanager
from functools import lru_cache
import importlib.util
import os
from pathlib import Path
import shutil
import sys
import types
import uuid


@lru_cache(maxsize=1)
def _load_module():
    os.environ.setdefault("AWS_LAMBDA_FUNCTION_NAME", "pytest")

    try:
        import psycopg2  # noqa: F401
    except ModuleNotFoundError:
        fake_psycopg2 = types.ModuleType("psycopg2")
        fake_psycopg2.__version__ = "test"
        fake_psycopg2.connect = lambda **_kwargs: None
        fake_psycopg2.OperationalError = type("OperationalError", (Exception,), {})
        fake_psycopg2.DatabaseError = type("DatabaseError", (Exception,), {})
        fake_psycopg2.sql = types.SimpleNamespace()
        sys.modules["psycopg2"] = fake_psycopg2
        sys.modules["psycopg2.sql"] = fake_psycopg2.sql

    module_path = Path(__file__).resolve().parents[1] / "aurora_sanity.py"
    module_name = f"aurora_sanity_enterprise_memory_test_{os.getpid()}_{id(module_path)}"
    spec = importlib.util.spec_from_file_location(module_name, module_path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Could not load module spec from {module_path}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[module_name] = module
    spec.loader.exec_module(module)
    return module


class _FakeCursor:
    def __init__(self, database_name: str, responses: dict):
        self.database_name = database_name
        self.responses = responses
        self.queries: list[tuple[str, tuple | None]] = []
        self._row = None
        self._rows = []

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False

    def execute(self, query, params=None):
        rendered_query = str(query)
        self.queries.append((rendered_query, params))
        self._rows = []

        if "FROM pg_database" in rendered_query and "FROM pg_roles" in rendered_query:
            self._row = (
                self.responses["database_exists"],
                self.responses["role_exists"],
            )
        elif "FROM pg_database" in rendered_query:
            self._row = (self.responses["database_exists"],)
        elif "FROM pg_roles WHERE rolname" in rendered_query:
            self._row = (self.responses["role_exists"],)
        elif "SELECT nspname FROM pg_namespace" in rendered_query:
            schema_exists = self.responses.get("application_schemas", {}).get(
                params[0], True
            )
            self._row = (params[0],) if schema_exists else None
        elif "FROM pg_namespace" in rendered_query:
            owner = self.responses.get("schema_owner")
            self._row = (owner,) if owner is not None else None
        elif "has_database_privilege" in rendered_query:
            self._row = (self.responses["database_grants"].get(params[2], False),)
        elif "has_schema_privilege" in rendered_query:
            self._row = (
                self.responses["schema_grants"].get((params[1], params[2]), False),
            )
        elif "FROM information_schema.columns" in rendered_query:
            self._rows = self.responses.get("structure_columns", [
                ("documents", "id", "uuid", "uuid", "NO", None),
                ("documents", "status", "text", "text", "NO", "'pending'::text"),
            ])
            self._row = self._rows[0] if self._rows else None
        elif "FROM pg_constraint" in rendered_query:
            self._rows = self.responses.get("structure_constraints", [
                (
                    "documents",
                    "documents_pkey",
                    "PRIMARY KEY",
                    ["id"],
                    "PRIMARY KEY (id)",
                ),
            ])
            self._row = self._rows[0] if self._rows else None
        elif "FROM pg_indexes" in rendered_query:
            self._rows = self.responses.get("structure_indexes", [
                (
                    "documents",
                    "documents_status_idx",
                    "CREATE INDEX documents_status_idx ON app_schema.documents (status)",
                ),
            ])
            self._row = self._rows[0] if self._rows else None
        elif "FROM information_schema.tables" in rendered_query:
            self._row = (self.responses.get("version_table_exists", True),)
        elif "SELECT version_num FROM" in rendered_query:
            self._rows = [
                (version,)
                for version in self.responses.get("migration_heads", ("0002",))
            ]
            self._row = self._rows[0] if self._rows else None
        else:
            raise AssertionError(f"Unexpected query: {rendered_query}")

    def fetchone(self):
        return self._row

    def fetchall(self):
        return self._rows


class _FakeConnection:
    def __init__(self, database_name: str, responses: dict):
        self.database_name = database_name
        self.cursor_instance = _FakeCursor(database_name, responses)
        self.session_kwargs = None
        self.closed = False

    def set_session(self, **kwargs):
        self.session_kwargs = kwargs

    def cursor(self):
        return self.cursor_instance

    def close(self):
        self.closed = True


def _contract():
    return [{
        "logical_name": "memory",
        "database_name": "memory_db",
        "role_name": "memory_role",
        "schema_name": "memory_schema",
        "database_privileges": ("CONNECT",),
        "schema_privileges": {"public": ("CREATE", "USAGE")},
    }]


def _structure_contract():
    return {
        "tables": ({
            "schema_name": "app_schema",
            "table_name": "documents",
            "columns": {
                "id": {
                    "data_type": "uuid",
                    "nullable": False,
                    "default_present": False,
                    "primary_key": True,
                    "unique": False,
                },
                "status": {
                    "data_type": "text",
                    "nullable": False,
                    "default_present": True,
                    "primary_key": False,
                    "unique": False,
                },
            },
            "primary_key": ("id",),
            "unique_constraints": (),
            "foreign_keys": (),
            "check_constraints": (),
            "indexes": ({
                "name": "documents_status_idx",
                "unique": False,
            },),
        },),
        "migrations": ({
            "schema_name": "app_schema",
            "version_table": "em_alembic_version",
            "heads": ("0002",),
        },),
    }


def _prepare(module, monkeypatch):
    monkeypatch.setattr(module, "AURORA_USER", "sanity_admin")
    monkeypatch.setattr(module, "AURORA_PASSWORD", "test-password")
    monkeypatch.setattr(
        module,
        "results",
        module.results.__class__("aurora", "AURORA"),
    )
    monkeypatch.setattr(
        module,
        "load_enterprise_memory_database_contract",
        lambda: _contract(),
    )
    monkeypatch.setattr(
        module,
        "AURORA_CHECK_ENTERPRISE_MEMORY_APP_CONTRACT",
        True,
    )
    monkeypatch.setattr(
        module,
        "load_enterprise_memory_application_contract",
        lambda: [{
            "application": "memory",
            "database_name": "memory_db",
            "database_reference": None,
            "role_reference": None,
            "schema_names": ("app_schema",),
            "structure_contract": _structure_contract(),
        }],
    )


def _checks(module):
    return module.results.to_dict()["checks"]


def _passing_responses():
    return {
        "database_exists": True,
        "role_exists": True,
        "schema_owner": "memory_role",
        "database_grants": {"CONNECT": True},
        "schema_grants": {("public", "CREATE"): True, ("public", "USAGE"): True},
    }


def _write_test_file(root: Path, relative_path: str, content: str) -> None:
    path = root / relative_path
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content.strip() + "\n", encoding="utf-8")


@contextmanager
def _terraform_contract_files():
    """Create minimal Terraform inputs without tracking environment files."""
    root = Path(__file__).resolve().parent / (
        f".tmp-terraform-contract-{uuid.uuid4().hex}"
    )
    tfvars = root / "enterprise-memory.tfvars"
    init_script = root / "enterprise-memory-db-init.yaml"
    _write_test_file(
        root,
        tfvars.name,
        '''
enterprisememory_databases = {
  memory = {
    database_name = "memory_db"
    db_user       = "memory_role"
    db_schema     = "memory_schema"
    db_password   = "must-not-be-extracted"
  }
}
''',
    )
    _write_test_file(
        root,
        init_script.name,
        '''
data:
  init.sql: |
    CREATE SCHEMA IF NOT EXISTS ${enterprisememory_db_schema}
      AUTHORIZATION ${enterprisememory_db_user};
    GRANT CONNECT ON DATABASE ${database_name}
      TO ${enterprisememory_db_user};
    GRANT USAGE, CREATE ON SCHEMA public
      TO ${enterprisememory_db_user};
''',
    )
    try:
        yield tfvars, init_script
    finally:
        shutil.rmtree(root, ignore_errors=True)


@contextmanager
def _application_contract_repositories():
    """Create minimal cross-repository inputs without tracking copied app files."""
    root = Path(__file__).resolve().parent / (
        f".tmp-application-contract-{uuid.uuid4().hex}"
    )
    enterprise_memory = root / "enterprise-memory"
    cognee = root / "enterprise-memory-cognee"

    _write_test_file(
        enterprise_memory,
        "deploy/values.yaml",
        '''
values:
  POSTGRES_DB: "ssm:///${ENVIRONMENT}/riai/aurora/database_name"
  POSTGRES_USER: "ssm:///${ENVIRONMENT}/riai/aurora/master_username"
  POSTGRES_SCHEMA: "public"
''',
    )
    _write_test_file(
        enterprise_memory,
        "src/reinvention_ai_enterprise_memory/repositories/ingestion_repository.py",
        '''
TABLE_QUERY = """
SELECT table_name
FROM information_schema.tables
WHERE table_schema = %s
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
''',
    )

    for workflow_name in (
        "enterprise-memory-cognee-ui.yml",
        "enterprise-memory-cognee-upstream.yml",
        "policy-service.yml",
    ):
        _write_test_file(
            cognee,
            f".github/workflows/{workflow_name}",
            """
ssm-parameters: |
  POSTGRES_USER=/riai/aurora/master_username
""",
        )
    _write_test_file(
        cognee,
        "k8s/cognee-upstream/secret.yaml",
        '''
stringData:
  DB_NAME: "cognee"
''',
    )
    _write_test_file(
        cognee,
        "Cognee-Enterprise-Memory/k8s/configmap.yaml",
        '''
data:
  EM_DB_SCHEMA: "em"
''',
    )
    _write_test_file(
        cognee,
        "Cognee-Enterprise-Memory/k8s/secret.yaml",
        '''
stringData:
  EM_DB_DSN: "postgresql://${POSTGRES_USER}:${POSTGRES_PASSWORD}@${POSTGRES_HOST}:5432/cognee"
''',
    )
    _write_test_file(
        cognee,
        "Policy-Service/k8s/base/configmap.yaml",
        '''
data:
  POLICY_DB_SCHEMA: "policy"
''',
    )
    _write_test_file(
        cognee,
        "Policy-Service/k8s/base/secret.yaml",
        '''
stringData:
  POLICY_DB_DSN: "postgresql://${POSTGRES_USER}:${POSTGRES_PASSWORD}@${POSTGRES_HOST}:5432/cognee"
''',
    )
    _write_test_file(
        cognee,
        "Cognee-Enterprise-Memory/migrations/schema_metadata.py",
        '''
import sqlalchemy as sa


def build_metadata(schema):
    metadata = sa.MetaData()
    sa.Table(
        "em_knowledge",
        metadata,
        sa.Column("id", sa.Text(), primary_key=True),
        sa.Column("status", sa.Text(), nullable=False, server_default="pending"),
        sa.UniqueConstraint("status", name="em_knowledge_status_uq"),
        sa.Index("em_knowledge_status_idx", "status"),
        schema=schema,
    )
    return metadata
''',
    )
    _write_test_file(
        cognee,
        "Cognee-Enterprise-Memory/migrations/env.py",
        '''
context.configure(
    version_table="em_alembic_version",
    version_table_schema=schema,
)
''',
    )
    _write_test_file(
        cognee,
        "Cognee-Enterprise-Memory/migrations/versions/0001_baseline.py",
        '''
revision = "0001"
down_revision = None
''',
    )
    _write_test_file(
        cognee,
        "Cognee-Enterprise-Memory/migrations/versions/0002_current.py",
        '''
revision = "0002"
down_revision = "0001"
''',
    )
    _write_test_file(
        cognee,
        "Policy-Service/server/store.py",
        '''
POLICY_SCHEMA = """
CREATE TABLE IF NOT EXISTS {schema}.policy_templates (
    id UUID PRIMARY KEY,
    name TEXT NOT NULL,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT policy_templates_name_uq UNIQUE (name)
)
"""
''',
    )
    try:
        yield enterprise_memory, cognee
    finally:
        shutil.rmtree(root, ignore_errors=True)


def test_contract_loader_extracts_values_and_grants_without_password():
    module = _load_module()
    with _terraform_contract_files() as (tfvars, init_script):
        contracts = module.load_enterprise_memory_database_contract(
            [tfvars],
            init_script,
        )

    assert contracts == _contract()
    assert "must-not-be-extracted" not in repr(contracts)


def test_repository_enterprise_memory_contract_is_extractable_and_non_sensitive():
    module = _load_module()

    contracts = module.load_enterprise_memory_database_contract()

    assert contracts
    assert all(
        contract["database_name"]
        and contract["role_name"]
        and contract["schema_name"]
        and contract["database_privileges"]
        and contract["schema_privileges"]
        for contract in contracts
    )
    assert "password" not in repr(contracts).lower()


def test_application_contract_loader_reads_database_and_schemas_without_secrets():
    module = _load_module()
    with _application_contract_repositories() as (enterprise_memory, cognee):
        contracts = module.load_enterprise_memory_application_contract(
            enterprise_memory,
            cognee,
        )

    assert [
        {
            key: contract[key]
            for key in (
                "application",
                "database_name",
                "database_reference",
                "role_reference",
                "schema_names",
            )
        }
        for contract in contracts
    ] == [
        {
            "application": "enterprise-memory",
            "database_name": None,
            "database_reference": "ssm:///${ENVIRONMENT}/riai/aurora/database_name",
            "role_reference": "ssm:///${ENVIRONMENT}/riai/aurora/master_username",
            "schema_names": ("public",),
        },
        {
            "application": "enterprise-memory-cognee",
            "database_name": "cognee",
            "database_reference": None,
            "role_reference": "/riai/aurora/master_username",
            "schema_names": ("em", "policy"),
        },
    ]
    main_tables = contracts[0]["structure_contract"]["tables"]
    assert [(table["schema_name"], table["table_name"]) for table in main_tables] == [
        ("public", "projects")
    ]
    assert {"project_status", "purged_at"}.issubset(main_tables[0]["columns"])
    assert main_tables[0]["columns"]["project_status"] == {
        "data_type": "character varying",
        "nullable": False,
        "default_present": True,
        "primary_key": False,
        "unique": False,
    }
    cognee_structure = contracts[1]["structure_contract"]
    assert {
        (table["schema_name"], table["table_name"])
        for table in cognee_structure["tables"]
    } == {("em", "em_knowledge"), ("policy", "policy_templates")}
    assert cognee_structure["migrations"] == ({
        "schema_name": "em",
        "version_table": "em_alembic_version",
        "heads": ("0002",),
    },)
    assert "password" not in repr(contracts).lower()


def test_application_schema_discovery_does_not_depend_on_ingestion_repository():
    module = _load_module()
    with _application_contract_repositories() as (repository, _cognee):
        assert module._discover_postgres_schema_names(repository) == ("public",)
        assert module._discover_postgres_schema_names(repository / "src") == (
            "public",
        )


def test_schema_discovery_reads_dotenv_and_skips_non_utf8_files():
    module = _load_module()
    repository = Path(__file__).resolve().parent / (
        f".tmp-schema-discovery-{uuid.uuid4().hex}"
    )
    try:
        repository.mkdir()
        (repository / ".env").write_text(
            "POSTGRES_SCHEMA=memory_app\n",
            encoding="utf-8",
        )
        (repository / "unreadable.yaml").write_bytes(b"\xff\xfe")

        assert module._discover_postgres_schema_names(repository) == (
            "memory_app",
        )
    finally:
        shutil.rmtree(repository, ignore_errors=True)


def test_runtime_required_columns_guard_is_extracted_as_structure_contract():
    module = _load_module()
    with _application_contract_repositories() as (repository, _cognee):
        source = (
            repository
            / "src"
            / "reinvention_ai_enterprise_memory"
            / "repositories"
            / "ingestion_repository.py"
        )

        tables = module._extract_required_columns_contract(
            source,
            repository,
            ("public",),
        )

    assert len(tables) == 1
    assert tables[0]["table_name"] == "projects"
    assert tables[0]["columns"]["project_status"]["data_type"] == (
        "character varying"
    )
    assert tables[0]["columns"]["project_status"]["nullable"] is False
    assert tables[0]["columns"]["project_status"]["default_present"] is True
    assert tables[0]["columns"]["purged_at"]["data_type"] == (
        "timestamp with time zone"
    )


def test_application_contract_mismatch_is_reported():
    module = _load_module()
    resolved, mismatches = module._resolve_application_contract(
        _contract(),
        [{
            "application": "memory-app",
            "database_name": "different_db",
            "schema_names": ("app_schema",),
        }],
    )

    assert resolved == []
    assert "application database 'different_db' is not declared" in mismatches[0]
    assert "declared=['memory_db']" in mismatches[0]


def test_application_contract_syntax_error_is_reported(monkeypatch):
    module = _load_module()
    _prepare(module, monkeypatch)

    def raise_syntax_error():
        raise SyntaxError("unsupported application source syntax")

    monkeypatch.setattr(
        module,
        "load_enterprise_memory_application_contract",
        raise_syntax_error,
    )

    module.check_enterprise_memory_database_contract()

    contract_check = next(
        check for check in _checks(module)
        if check["check_name"] == module.ENTERPRISE_MEMORY_DATABASE_CONTRACT_CHECK_NAME
    )
    assert contract_check["status"] == "FAILED"
    assert "SyntaxError" in contract_check["details"]


def test_application_master_and_generic_database_wiring_are_reported():
    module = _load_module()
    terraform_contracts = [
        {
            **_contract()[0],
            "logical_name": "enterprisememory",
            "database_name": "enterprisememory",
            "role_name": "enterprisememory_user",
        },
        {
            **_contract()[0],
            "logical_name": "cognee",
            "database_name": "cognee",
            "role_name": "cognee_user",
        },
    ]
    application_contracts = [
        {
            "application": "enterprise-memory",
            "database_name": None,
            "database_reference": "ssm:///${ENVIRONMENT}/riai/aurora/database_name",
            "role_reference": "ssm:///${ENVIRONMENT}/riai/aurora/master_username",
            "schema_names": ("public",),
        },
        {
            "application": "enterprise-memory-cognee",
            "database_name": "cognee",
            "database_reference": None,
            "role_reference": "/riai/aurora/master_username",
            "schema_names": ("em", "policy"),
        },
    ]

    resolved, mismatches = module._resolve_application_contract(
        terraform_contracts,
        application_contracts,
    )

    assert len(resolved) == 2
    assert len(mismatches) == 3
    assert any("generic reference" in mismatch for mismatch in mismatches)
    assert any("'enterprisememory_user'" in mismatch for mismatch in mismatches)
    assert any("'cognee_user'" in mismatch for mismatch in mismatches)


def test_read_only_contract_validation_reports_expected_and_actual(monkeypatch):
    module = _load_module()
    _prepare(module, monkeypatch)
    responses = {
        "database_exists": True,
        "role_exists": True,
        "schema_owner": "memory_role",
        "database_grants": {"CONNECT": True},
        "schema_grants": {("public", "CREATE"): True, ("public", "USAGE"): True},
    }
    connections: list[_FakeConnection] = []

    def connect(**kwargs):
        connection = _FakeConnection(kwargs["dbname"], responses)
        connections.append(connection)
        return connection

    monkeypatch.setattr(module.psycopg2, "connect", connect)

    module.check_enterprise_memory_database_contract()

    payload = module.results.to_dict()
    assert payload["overall_status"] == "PASSED"
    assert len(connections) == 2
    assert all(
        connection.session_kwargs == {"readonly": True, "autocommit": True}
        for connection in connections
    )
    assert all(
        query.lstrip().upper().startswith("SELECT")
        for connection in connections
        for query, _params in connection.cursor_instance.queries
    )
    grant_check = next(
        check for check in _checks(module)
        if check["check_name"] == "Enterprise Memory Database Grants 'memory_db'"
    )
    assert "expected=['CONNECT']" in grant_check["details"]
    assert "actual=['CONNECT']" in grant_check["details"]


def test_missing_schema_grant_reports_expected_actual_mismatch(monkeypatch):
    module = _load_module()
    _prepare(module, monkeypatch)
    responses = {
        "database_exists": True,
        "role_exists": True,
        "schema_owner": "memory_role",
        "database_grants": {"CONNECT": True},
        "schema_grants": {("public", "CREATE"): False, ("public", "USAGE"): True},
    }
    monkeypatch.setattr(
        module.psycopg2,
        "connect",
        lambda **kwargs: _FakeConnection(kwargs["dbname"], responses),
    )

    module.check_enterprise_memory_database_contract()

    payload = module.results.to_dict()
    assert payload["overall_status"] == "FAILED"
    grant_check = next(
        check for check in _checks(module)
        if check["check_name"] == "Enterprise Memory Schema Grants 'memory_db.public'"
    )
    assert grant_check["status"] == "FAILED"
    assert "expected=['CREATE', 'USAGE']" in grant_check["details"]
    assert "actual=['USAGE']" in grant_check["details"]


def test_missing_expected_schema_does_not_query_schema_grants(monkeypatch):
    module = _load_module()
    _prepare(module, monkeypatch)
    responses = {
        "database_exists": True,
        "role_exists": True,
        "schema_owner": None,
        "database_grants": {"CONNECT": True},
        "schema_grants": {("public", "CREATE"): True, ("public", "USAGE"): True},
    }
    connections: list[_FakeConnection] = []

    def connect(**kwargs):
        connection = _FakeConnection(kwargs["dbname"], responses)
        connections.append(connection)
        return connection

    monkeypatch.setattr(module.psycopg2, "connect", connect)

    module.check_enterprise_memory_database_contract()

    payload = module.results.to_dict()
    assert payload["overall_status"] == "FAILED"
    database_connection = next(
        connection for connection in connections
        if connection.database_name == "memory_db"
    )
    assert not any(
        "has_schema_privilege" in query
        for query, _params in database_connection.cursor_instance.queries
    )
    grant_check = next(
        check for check in _checks(module)
        if check["check_name"] == "Enterprise Memory Schema Grants 'memory_db.public'"
    )
    assert "not evaluated because expected schema is absent" in grant_check["details"]


def test_missing_application_schema_reports_expected_actual_mismatch(monkeypatch):
    module = _load_module()
    _prepare(module, monkeypatch)
    responses = {
        "database_exists": True,
        "role_exists": True,
        "schema_owner": "memory_role",
        "database_grants": {"CONNECT": True},
        "schema_grants": {("public", "CREATE"): True, ("public", "USAGE"): True},
        "application_schemas": {"app_schema": False},
    }
    monkeypatch.setattr(
        module.psycopg2,
        "connect",
        lambda **kwargs: _FakeConnection(kwargs["dbname"], responses),
    )

    module.check_enterprise_memory_database_contract()

    payload = module.results.to_dict()
    assert payload["overall_status"] == "FAILED"
    schema_check = next(
        check for check in _checks(module)
        if "Application Schema 'memory_db.app_schema'" in check["check_name"]
    )
    assert schema_check["status"] == "FAILED"
    assert "'exists': False" in schema_check["details"]


def test_missing_application_column_reports_structure_drift(monkeypatch):
    module = _load_module()
    _prepare(module, monkeypatch)
    responses = {
        **_passing_responses(),
        "structure_columns": [
            ("documents", "id", "uuid", "uuid", "NO", None),
        ],
    }
    monkeypatch.setattr(
        module.psycopg2,
        "connect",
        lambda **kwargs: _FakeConnection(kwargs["dbname"], responses),
    )

    module.check_enterprise_memory_database_contract()

    column_check = next(
        check for check in _checks(module)
        if check["test_case"] == "TC-PRIVATE-AURORA-007K"
    )
    assert column_check["status"] == "FAILED"
    assert "status" in column_check["details"]
    assert "'actual': None" in column_check["details"]


def test_column_type_nullability_and_default_drift_are_reported(monkeypatch):
    module = _load_module()
    _prepare(module, monkeypatch)
    responses = {
        **_passing_responses(),
        "structure_columns": [
            ("documents", "id", "uuid", "uuid", "NO", None),
            ("documents", "status", "integer", "int4", "YES", None),
        ],
    }
    monkeypatch.setattr(
        module.psycopg2,
        "connect",
        lambda **kwargs: _FakeConnection(kwargs["dbname"], responses),
    )

    module.check_enterprise_memory_database_contract()

    column_check = next(
        check for check in _checks(module)
        if check["test_case"] == "TC-PRIVATE-AURORA-007K"
    )
    assert column_check["status"] == "FAILED"
    assert "'data_type': 'integer'" in column_check["details"]
    assert "'nullable': True" in column_check["details"]
    assert "'default_present': False" in column_check["details"]


def test_missing_constraint_and_index_are_reported(monkeypatch):
    module = _load_module()
    _prepare(module, monkeypatch)
    responses = {
        **_passing_responses(),
        "structure_constraints": [],
        "structure_indexes": [],
    }
    monkeypatch.setattr(
        module.psycopg2,
        "connect",
        lambda **kwargs: _FakeConnection(kwargs["dbname"], responses),
    )

    module.check_enterprise_memory_database_contract()

    constraint_check = next(
        check for check in _checks(module)
        if check["test_case"] == "TC-PRIVATE-AURORA-007L"
    )
    index_check = next(
        check for check in _checks(module)
        if check["test_case"] == "TC-PRIVATE-AURORA-007M"
    )
    assert constraint_check["status"] == "FAILED"
    assert "PRIMARY KEY" in constraint_check["details"]
    assert index_check["status"] == "FAILED"
    assert "documents_status_idx" in index_check["details"]


def test_stale_application_migration_head_is_reported(monkeypatch):
    module = _load_module()
    _prepare(module, monkeypatch)
    responses = {
        **_passing_responses(),
        "migration_heads": ("0001",),
    }
    monkeypatch.setattr(
        module.psycopg2,
        "connect",
        lambda **kwargs: _FakeConnection(kwargs["dbname"], responses),
    )

    module.check_enterprise_memory_database_contract()

    migration_check = next(
        check for check in _checks(module)
        if check["test_case"] == "TC-PRIVATE-AURORA-007N"
    )
    assert migration_check["status"] == "FAILED"
    assert "'0002'" in migration_check["details"]
    assert "'0001'" in migration_check["details"]


def test_missing_database_fails_dependent_contract_results(monkeypatch):
    module = _load_module()
    _prepare(module, monkeypatch)
    responses = {
        "database_exists": False,
        "role_exists": True,
        "schema_owner": None,
        "database_grants": {},
        "schema_grants": {},
    }
    connections: list[_FakeConnection] = []

    def connect(**kwargs):
        connection = _FakeConnection(kwargs["dbname"], responses)
        connections.append(connection)
        return connection

    monkeypatch.setattr(module.psycopg2, "connect", connect)

    module.check_enterprise_memory_database_contract()

    payload = module.results.to_dict()
    assert payload["overall_status"] == "FAILED"
    assert [connection.database_name for connection in connections] == [
        module.AURORA_DB_NAME
    ]
    database_check = next(
        check for check in _checks(module)
        if check["check_name"] == "Enterprise Memory Database 'memory_db'"
    )
    assert database_check["status"] == "FAILED"
    assert "'exists': True" in database_check["details"]
    assert "'exists': False" in database_check["details"]
    assert any(
        "not evaluated because expected database is absent"
        in str(check["details"])
        for check in _checks(module)
    )


def test_disabled_contract_uses_the_executed_overall_check_name(monkeypatch):
    module = _load_module()
    monkeypatch.setattr(
        module,
        "results",
        module.results.__class__("aurora", "AURORA"),
    )
    monkeypatch.setattr(module._base, "context_info", lambda: None)
    monkeypatch.setattr(module, "check_db_tcp_reachability", lambda: None)
    monkeypatch.setattr(module, "check_db_ssl_probe", lambda: None)
    monkeypatch.setattr(module, "check_db_connection", lambda **_kwargs: None)
    monkeypatch.setattr(module, "check_select_privileges", lambda **_kwargs: None)
    monkeypatch.setattr(module, "AURORA_CHECK_LITELLM_DB", False)
    monkeypatch.setattr(module, "CAN_RUN_MUTATING_LIFECYCLE_CHECKS", False)
    monkeypatch.setattr(module, "AURORA_CHECK_ENTERPRISE_MEMORY_DB", False)
    monkeypatch.setattr(module.results, "print_results", lambda: None)

    module.aurora_sanity_main()

    contract_check = next(
        check for check in _checks(module)
        if check["test_case"] == "TC-PRIVATE-AURORA-007"
    )
    assert (
        contract_check["check_name"]
        == module.ENTERPRISE_MEMORY_DATABASE_CONTRACT_CHECK_NAME
        == "Enterprise Memory Database Contract - overall"
    )
