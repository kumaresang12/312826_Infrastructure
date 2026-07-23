"""Focused schema-contract tests for Milvus environment comparison."""

from __future__ import annotations

import json
import os
import sys
from pathlib import Path

import pytest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import environment_compare as ec


ROOT = Path(__file__).resolve().parents[3]
SCHEMA_PATH = ROOT / ".github" / "config-schemas" / "milvus.schema.yaml"


def _schema() -> dict:
    schema = ec.load_schema(str(SCHEMA_PATH))
    assert schema
    return schema


def _service(name: str, *ports: tuple[int, str, str]) -> dict:
    return {
        "name": name, "type": "ClusterIP", "selector": {}, "has_cluster_ip": True,
        "ports": [
            {"port": port, "name": port_name, "target_port": target_port, "protocol": "TCP"}
            for port, port_name, target_port in ports
        ],
    }


def _deployment(name: str, replicas: int = 1) -> dict:
    return {
        "name": name, "replicas": replicas, "ready_replicas": replicas,
        "available_replicas": replicas, "images": ["milvusdb/milvus:v2.6.20"],
        "container_names": ["milvus"], "volume_refs": [],
        "container_specs": [{
            "name": "milvus", "image": "milvusdb/milvus:v2.6.20",
            "resources": {
                "limits": {"cpu": "2", "memory": "8Gi"},
                "requests": {"cpu": "1", "memory": "4Gi"},
            },
        }],
        "labels": {"app.kubernetes.io/name": "milvus"},
    }


def _snapshot(environment: str) -> dict:
    services = [
        _service("milvus", (19530, "milvus", "milvus"), (9091, "metrics", "metrics")),
        _service("milvus-streamingnode", (9091, "metrics", "metrics")),
        _service("milvus-querynode", (9091, "metrics", "metrics")),
        _service("milvus-mixcoord", (9091, "metrics", "metrics")),
        _service("milvus-datanode", (9091, "metrics", "metrics")),
        _service("milvus-etcd", (2379, "client", "client")),
        _service("milvus-pulsar-zookeeper", (8000, "http", "http")),
        _service("milvus-pulsar-bookie", (8000, "http", "http")),
        _service("milvus-pulsar-broker", (8080, "http", "http")),
        _service("milvus-pulsar-proxy", (8080, "http", "http")),
    ]
    return {
        "run": {"environment": environment, "cloud": "aws", "component": "milvus", "namespace": "milvus"},
        "kubernetes": {
            "namespace": {"name": "milvus", "exists": True, "labels": {}},
            "deployments": [_deployment(name) for name in (
                "milvus-proxy", "milvus-mixcoord", "milvus-querynode", "milvus-datanode", "milvus-streamingnode",
            )],
            "statefulsets": [{"name": "milvus-etcd", "replicas": 3, "ready_replicas": 3, "container_specs": [], "volume_refs": [], "labels": {}}],
            "services": services, "pods": [], "endpoints": [], "ingresses": [], "hpa": [], "serviceaccounts": [], "configmaps": [],
            "secrets": [{"name": "sh.helm.release.v1.milvus.v1", "type": "helm.sh/release.v1", "keys": ["release"]}],
            "pvc": [],
        },
        "summary": {"status": "pass", "critical_count": 0, "warning_count": 0, "info_count": 0},
    }


def _compare(source: dict, target: dict) -> dict:
    return ec.compare_snapshots(source, target, schema=_schema())


def _finding(result: dict, rule_id: str) -> dict:
    matches = [item for item in result["all_differences"] if item.get("key_path") == rule_id]
    assert matches, f"expected {rule_id}; found {[item.get('key_path') for item in result['all_differences']]}"
    return matches[0]


def _mutated_target(mutator) -> dict:
    target = _snapshot("target")
    mutator(target["kubernetes"])
    return _compare(_snapshot("source"), target)


def test_milvus_schema_is_valid_and_matching_snapshots_pass():
    assert ec.validate_schema(_schema()) == []
    result = _compare(_snapshot("source"), _snapshot("target"))
    assert result["status"] == "pass"
    assert result["all_differences"] == []


@pytest.mark.parametrize(
    ("collection", "name", "rule_id"),
    [
        ("deployments", "milvus-proxy", "milvus.proxy.exists"),
        ("statefulsets", "milvus-etcd", "milvus.etcd.exists"),
        ("services", "milvus", "milvus.service.exists"),
        ("services", "milvus-pulsar-broker", "milvus.pulsar.broker.service"),
    ],
)
def test_missing_required_milvus_resources_are_critical(collection: str, name: str, rule_id: str):
    result = _mutated_target(lambda k8s: k8s.__setitem__(collection, [item for item in k8s[collection] if item["name"] != name]))
    assert _finding(result, rule_id)["severity"] == "critical"


@pytest.mark.parametrize(
    ("service_name", "port", "rule_id"),
    [
        ("milvus", 19530, "milvus.service.grpc_port"),
        ("milvus", 9091, "milvus.service.health_port"),
        ("milvus-etcd", 2379, "milvus.etcd.client_port"),
        ("milvus-pulsar-bookie", 8000, "milvus.pulsar.bookie.port"),
    ],
)
def test_required_service_ports_are_critical(service_name: str, port: int, rule_id: str):
    def mutate(k8s):
        service = next(item for item in k8s["services"] if item["name"] == service_name)
        next(item for item in service["ports"] if item["port"] == port)["port"] = port + 1

    assert _finding(_mutated_target(mutate), rule_id)["severity"] == "critical"


def test_named_helm_target_port_is_validated():
    def mutate(k8s):
        service = next(item for item in k8s["services"] if item["name"] == "milvus")
        next(item for item in service["ports"] if item["port"] == 19530)["target_port"] = "wrong"

    assert _finding(_mutated_target(mutate), "milvus.service.grpc_port")["severity"] == "critical"


@pytest.mark.parametrize(
    ("mutator", "rule_id"),
    [
        (lambda k8s: next(item for item in k8s["deployments"] if item["name"] == "milvus-querynode")["container_specs"][0]["resources"]["limits"].__setitem__("memory", "16Gi"), "milvus.querynode.memory_limit_drift"),
        (lambda k8s: next(item for item in k8s["deployments"] if item["name"] == "milvus-proxy")["container_specs"][0]["resources"]["limits"].__setitem__("cpu", "4"), "milvus.proxy.cpu_limit_drift"),
    ],
)
def test_schema_sizing_drift_is_warning(mutator, rule_id: str):
    assert _finding(_mutated_target(mutator), rule_id)["severity"] == "warning"


@pytest.mark.parametrize(
    "mutator",
    [
        lambda k8s: next(item for item in k8s["deployments"] if item["name"] == "milvus-proxy").__setitem__("replicas", 2),
        lambda k8s: next(item for item in k8s["statefulsets"] if item["name"] == "milvus-etcd").__setitem__("replicas", 1),
        lambda k8s: next(item for item in k8s["deployments"] if item["name"] == "milvus-proxy").update(
            images=["milvusdb/milvus:v2.6.21"],
            container_specs=[{**next(item for item in k8s["deployments"] if item["name"] == "milvus-proxy")["container_specs"][0], "image": "milvusdb/milvus:v2.6.21"}],
        ),
    ],
)
def test_shared_workload_comparator_reports_image_and_replica_drift_once(mutator):
    result = _mutated_target(mutator)
    findings = [item for item in result["all_differences"] if item["resource_name"] in {"milvus-proxy", "milvus-etcd"}]
    assert len(findings) == 1
    assert findings[0]["severity"] == "warning"


def test_platform_resources_and_helm_state_do_not_create_noise():
    source = _snapshot("source")
    target = _snapshot("target")
    target["kubernetes"]["configmaps"].append({"name": "kube-root-ca.crt", "keys": ["ca.crt"]})
    target["kubernetes"]["secrets"].append({"name": "dynatrace-bootstrapper-config", "type": "Opaque", "keys": ["generated"]})
    target["kubernetes"]["pods"].append({"name": "milvus-proxy-generated", "phase": "Running", "containers": []})
    assert _compare(source, target)["all_differences"] == []


def test_secret_snapshots_and_outputs_remain_metadata_only(monkeypatch):
    monkeypatch.setattr(ec, "_kubectl_json", lambda _: {"items": [{
        "metadata": {"name": "milvus-secret"}, "type": "Opaque",
        "data": {"accessKey": "forbidden-secret-value", "secretKey": "also-forbidden"},
    }]})
    assert ec.collect_secrets("milvus") == [{"name": "milvus-secret", "type": "Opaque", "keys": ["accessKey", "secretKey"]}]

    result = _mutated_target(lambda k8s: k8s["services"].clear())
    artifacts = "\n".join((
        json.dumps(result, default=str),
        json.dumps(ec.build_user_facing_comparison(result), default=str),
        ec.generate_user_friendly_markdown(ec.build_user_facing_comparison(result)),
        ec.generate_findings_csv(result["all_differences"]),
    ))
    assert "forbidden-secret-value" not in artifacts
    assert "also-forbidden" not in artifacts


def test_terraform_references_are_metadata_only_and_rendered():
    target = _snapshot("target")
    target["kubernetes"]["services"] = [service for service in target["kubernetes"]["services"] if service["name"] != "milvus"]
    result = _compare(_snapshot("source"), target)
    finding = _finding(result, "milvus.service.exists")
    assert any(ref.get("file") == "aws/milvus/milvus-core.tf" for ref in finding["terraform_references"])
    assert "milvus-core.tf" in ec.generate_user_friendly_markdown(ec.build_user_facing_comparison(result))
