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
