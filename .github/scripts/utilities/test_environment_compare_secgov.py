"""Focused SecGov schema tests."""
from __future__ import annotations

import os
import sys
import json
import tempfile
from argparse import Namespace
from pathlib import Path

import pytest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import environment_compare as ec


ROOT = Path(__file__).resolve().parents[3]
SCHEMA = ROOT / ".github/config-schemas/secgov.schema.yaml"


def schema() -> dict:
    loaded = ec.load_schema(str(SCHEMA))
    assert loaded, f"Failed to load schema: {SCHEMA}"
    return loaded


def snap(environment, *, namespace="audit"):
    return {
        "run": {"environment": environment, "component": "secgov", "namespace": namespace},
        "kubernetes": {
            "namespace": {"name": namespace, "exists": True, "labels": {}},
            "deployments": [], "statefulsets": [], "services": [], "configmaps": [], "secrets": [],
            "pods": [], "endpoints": [], "ingresses": [], "hpa": [], "pvc": [], "serviceaccounts": [],
        },
    }


def compare(target=None):
    return ec.compare_snapshots(snap("source"), target or snap("target"), schema=schema())


def finding(result, key):
    return next(item for item in result["all_differences"] if item.get("key_path") == key)


def test_namespace_contract_passes_and_schema_is_valid():
    assert ec.validate_schema(schema()) == []
    assert compare()["status"] == "pass"


def test_missing_registered_namespace_is_critical():
    target = snap("target")
    target["kubernetes"]["namespace"]["exists"] = False
    result = compare(target)
    assert result["critical"][0]["severity"] == "critical"
    assert result["critical"][0]["resource_name"] == "audit"


def test_phase_one_consumer_namespace_absence_is_warning():
    source = snap("source", namespace="audit-events")
    source["kubernetes"]["deployments"].append({"name": "audit-consumer-to-audit-events", "replicas": 1, "ready_replicas": 1, "images": ["example:1"], "container_names": [], "container_specs": [], "volume_refs": [], "labels": {}})
    target = snap("target", namespace="audit-events")
    target["kubernetes"]["namespace"]["exists"] = False
    result = ec.compare_snapshots(source, target, schema=schema())
    assert not result["critical"]
    assert result["warnings"][0]["severity"] == "warning"
    assert result["warnings"][0]["resource_name"] == "audit-events"


def test_secgov_resolves_all_audit_consumer_namespaces():
    assert ec.resolve_component_namespaces("secgov") == [
        "audit", "audit-events", "audit-domain-event-router", "decision-audit-events",
    ]


def test_snapshot_command_collects_each_secgov_namespace(monkeypatch):
    calls = []

    def collect(**kwargs):
        calls.append(kwargs["namespace"])
        return snap(kwargs["environment"], namespace=kwargs["namespace"])

    monkeypatch.setattr(ec, "collect_snapshot", collect)
    with tempfile.NamedTemporaryFile(mode="w", suffix=".json", delete=False) as file:
        output = file.name
    try:
        args = Namespace(environment="dev01", component="secgov", namespace=None, output=output, include_secrets_metadata=True, include_configmaps_metadata=True, include_safe_value_metadata=False, enable_value_validation=False, rules_file=None)
        assert ec.cmd_snapshot(args) == 0
        snapshot = json.loads(Path(output).read_text(encoding="utf-8"))
        assert calls == ec.resolve_component_namespaces("secgov")
        assert snapshot["namespaces_collected"] == calls
        assert [item["run"]["component"] for item in snapshot["components"]] == ["secgov"] * 4
    finally:
        os.unlink(output)


def test_platform_resources_are_ignored():
    target = snap("target")
    target["kubernetes"]["configmaps"].append({"name": "kube-root-ca.crt", "keys": ["ca.crt"]})
    target["kubernetes"]["secrets"].append({"name": "dynatrace-bootstrapper-config", "type": "Opaque", "keys": ["x"]})
    target["kubernetes"]["pods"].append({"name": "generated", "containers": []})
    assert compare(target)["all_differences"] == []


def test_secret_fixture_is_metadata_only():
    target = snap("target")
    target["kubernetes"]["secrets"].append({"name": "application-secret", "type": "Opaque", "keys": ["password"]})
    result = compare(target)
    snapshot_secret = target["kubernetes"]["secrets"][0]
    assert set(snapshot_secret) == {"name", "type", "keys"}
    assert result["warnings"][0]["resource_name"] == "application-secret"
