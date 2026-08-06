"""Focused tests for the Aurora Enterprise Memory Terraform DB contract check.

Run with:
  python -m pytest .github/scripts/aurora/tests/test_aurora_enterprise_memory_contract.py -v
"""

from __future__ import annotations

from functools import lru_cache
import importlib.util
import os
from pathlib import Path
import sys
import types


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

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False

    def execute(self, query, params=None):
        rendered_query = str(query)
        self.queries.append((rendered_query, params))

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
        else:
            raise AssertionError(f"Unexpected query: {rendered_query}")

    def fetchone(self):
        return self._row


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
        }],
    )


def _checks(module):
    return module.results.to_dict()["checks"]


def test_contract_loader_extracts_values_and_grants_without_password():
    module = _load_module()
    fixtures = Path(__file__).resolve().parent / "fixtures"
    tfvars = fixtures / "enterprise-memory.tfvars"
    init_script = fixtures / "enterprise-memory-db-init.yaml"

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
    fixture_root = (
        Path(__file__).resolve().parent / "fixtures" / "application-contract"
    )

    contracts = module.load_enterprise_memory_application_contract(
        fixture_root / "enterprise-memory",
        fixture_root / "enterprise-memory-cognee",
    )

    assert contracts == [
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
    assert "password" not in repr(contracts).lower()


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
