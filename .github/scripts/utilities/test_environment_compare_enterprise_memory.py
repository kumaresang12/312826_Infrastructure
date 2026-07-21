"""Focused Enterprise Memory schema tests."""
from __future__ import annotations

import os
import sys
from pathlib import Path

import pytest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import environment_compare as ec


ROOT = Path(__file__).resolve().parents[3]
SCHEMA = ROOT / ".github/config-schemas/enterprise-memory.schema.yaml"


def schema():
    return ec.load_schema(str(SCHEMA))


def snap(environment):
    return {
        "run": {"environment": environment, "component": "enterprise-memory", "namespace": "enterprise-memory"},
        "kubernetes": {
            "namespace": {"name": "enterprise-memory", "exists": True, "labels": {}},
            "deployments": [{"name": "enterprise-memory-app", "replicas": 1, "ready_replicas": 1, "images": ["example:1"], "container_names": ["enterprise-memory-app"], "volume_refs": [], "container_specs": [], "labels": {}}],
            "statefulsets": [],
            "services": [{"name": "enterprise-memory-app", "type": "ClusterIP", "selector": {}, "has_cluster_ip": True, "ports": [{"name": "http", "port": 8000, "target_port": 8000, "protocol": "TCP"}]}],
            "configmaps": [], "secrets": [], "pods": [], "endpoints": [], "ingresses": [], "hpa": [], "pvc": [], "serviceaccounts": [],
        },
    }


def compare(mut=None):
    target = snap("target")
    if mut:
        mut(target["kubernetes"])
    return ec.compare_snapshots(snap("source"), target, schema=schema())


def finding(result, key):
    return next(item for item in result["all_differences"] if item.get("key_path") == key)


def test_contract_passes_and_schema_is_valid():
    assert ec.validate_schema(schema()) == []
    assert compare()["status"] == "pass"


@pytest.mark.parametrize(("collection", "rule"), [("deployments", "enterprise_memory.deployment"), ("services", "enterprise_memory.service")])
def test_required_resources_are_critical(collection, rule):
    result = compare(lambda kubernetes: kubernetes.__setitem__(collection, []))
    assert finding(result, rule)["severity"] == "critical"


def test_port_is_critical_and_image_drift_is_warning():
    def mutate(kubernetes):
        kubernetes["services"][0]["ports"] = []
        kubernetes["deployments"][0]["images"] = ["example:2"]

    result = compare(mutate)
    assert finding(result, "enterprise_memory.service_port")["severity"] == "critical"
    assert result["warnings"][0]["severity"] == "warning"


def test_platform_resources_are_ignored():
    def mutate(kubernetes):
        kubernetes["configmaps"].append({"name": "kube-root-ca.crt", "keys": ["ca.crt"]})
        kubernetes["secrets"].append({"name": "dynatrace-bootstrapper-config", "type": "Opaque", "keys": ["x"]})
        kubernetes["pods"].append({"name": "generated", "containers": []})

    assert compare(mutate)["all_differences"] == []
