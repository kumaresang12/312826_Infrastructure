"""Focused SecGov schema tests."""
from __future__ import annotations

import os
import sys
from pathlib import Path

import pytest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import environment_compare as ec


ROOT = Path(__file__).resolve().parents[3]
SCHEMA = ROOT / ".github/config-schemas/secgov.schema.yaml"


def schema():
    return ec.load_schema(str(SCHEMA))


def snap(environment, *, namespace="secgov-audit"):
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
    target = snap("target", namespace="wrong-namespace")
    result = compare(target)
    assert finding(result, "secgov.namespace")["severity"] == "critical"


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
