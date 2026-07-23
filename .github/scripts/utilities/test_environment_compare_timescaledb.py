"""Focused generic runtime-rule and TimescaleDB environment-comparison tests."""

from __future__ import annotations

import copy
import json
import os
import sys
from pathlib import Path

import pytest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import environment_compare as ec


ROOT = Path(__file__).resolve().parents[3]
SCHEMA_PATH = ROOT / ".github" / "config-schemas" / "timescaledb.schema.yaml"


def _schema() -> dict:
    return ec.load_schema(str(SCHEMA_PATH))


def _safe_configmap(name: str, values: dict[str, str]) -> dict:
    return {
        "name": name,
        "keys": sorted(values),
        "values": {
            key: ec._build_safe_value_entry(
                key, value, resource_type="ConfigMap", resource_name=name,
            )
            for key, value in values.items()
        },
    }


def _statefulset() -> dict:
    command = ["/bin/sh", "-c", 'pg_isready -U "$POSTGRES_USER" -d "$POSTGRES_DB"']
    return {
        "name": "timescaledb",
        "replicas": 1,
        "ready_replicas": 1,
        "service_name": "timescaledb",
        "pod_management_policy": "OrderedReady",
        "update_strategy_type": "RollingUpdate",
        "selector": {"app": "timescaledb"},
        "template_labels": {"app": "timescaledb"},
        "images": ["timescale/timescaledb-ha:pg17"],
        "container_names": ["timescaledb"],
        "container_specs": [{
            "name": "timescaledb",
            "image": "timescale/timescaledb-ha:pg17",
            "image_pull_policy": "IfNotPresent",
            "ports": [{"name": "postgresql", "container_port": 5432, "protocol": "TCP"}],
            "env": [
                {"name": "POSTGRES_USER", "secret_ref_present": True},
                {"name": "POSTGRES_PASSWORD", "secret_ref_present": True},
                {"name": "POSTGRES_DB", "secret_ref_present": True},
                {"name": "PGDATA", "value": "/var/lib/postgresql/data/pgdata"},
                {"name": "POSTGRES_INITDB_ARGS", "value": "--auth-host=scram-sha-256"},
            ],
            "config_map_refs": ["timescaledb-config"],
            "resources": {
                "requests": {"cpu": "250m", "memory": "512Mi"},
                "limits": {"cpu": "1", "memory": "1Gi"},
            },
            "readiness_probe": {
                "exec": {"command": command}, "initialDelaySeconds": 15,
                "periodSeconds": 10, "timeoutSeconds": 5,
                "successThreshold": 1, "failureThreshold": 6,
            },
            "liveness_probe": {
                "exec": {"command": command}, "initialDelaySeconds": 60,
                "periodSeconds": 15, "timeoutSeconds": 5,
                "successThreshold": 1, "failureThreshold": 5,
            },
            "volume_mounts": [{
                "name": "timescaledb-data", "mount_path": "/var/lib/postgresql/data",
                "sub_path": "", "read_only": False,
            }],
            "security_context": {
                "allow_privilege_escalation": False,
                "seccomp_profile_type": "RuntimeDefault",
            },
        }],
        "volume_refs": [{"name": "timescaledb-data", "pvc_claim_name": "timescaledb-data"}],
        "pod_security_context": {
            "fs_group": 1000, "fs_group_change_policy": "OnRootMismatch",
            "run_as_group": 1000, "run_as_user": 1000,
        },
        "automount_service_account_token": False,
        "termination_grace_period_seconds": 30,
        "restart_policy": "Always",
        "volume_claim_templates": [],
        "labels": {"app": "timescaledb"},
    }


def _snapshot(environment: str) -> dict:
    tuning = {
        "POSTGRES_EFFECTIVE_CACHE_SIZE": "512MB",
        "POSTGRES_MAINTENANCE_WORK_MEM": "256MB",
        "POSTGRES_MAX_CONNECTIONS": "50",
        "POSTGRES_SHARED_BUFFERS": "128MB",
        "POSTGRES_WORK_MEM": "8MB",
    }
    return {
        "run": {
            "environment": environment, "component": "timescaledb",
            "namespace": "timescaledb",
        },
        "kubernetes": {
            "namespace": {"name": "timescaledb", "exists": True, "labels": {}},
            "deployments": [],
            "statefulsets": [_statefulset()],
            "pods": [{"name": f"timescaledb-{environment}", "phase": "Running", "containers": []}],
            "services": [{
                "name": "timescaledb", "type": "ClusterIP",
                "ports": [{
                    "name": "postgresql", "port": 5432,
                    "target_port": 5432, "protocol": "TCP",
                }],
                "selector": {"app": "timescaledb"}, "has_cluster_ip": False,
            }],
            "endpoints": [], "ingresses": [], "hpa": [], "serviceaccounts": [],
            "configmaps": [
                _safe_configmap("timescaledb-config", tuning),
                _safe_configmap("kube-root-ca.crt", {"ca.crt": "generated-ca"}),
            ],
            "secrets": [
                {
                    "name": "timescaledb-secret", "type": "Opaque",
                    "keys": ["POSTGRES_DB", "POSTGRES_PASSWORD", "POSTGRES_USER"],
                },
                {"name": "dynatrace-bootstrapper-config", "type": "Opaque", "keys": ["generated"]},
            ],
            "pvc": [{
                "name": "timescaledb-data", "phase": "Bound",
                "storage_class": "ebs-gp3-sc", "requested_storage": "10Gi",
                "access_modes": ["ReadWriteOnce"], "volume_mode": "Filesystem",
                "has_volume": True,
            }],
        },
    }


def _compare(source: dict, target: dict) -> dict:
    return ec.compare_snapshots(source, target, schema=_schema())


def _finding(result: dict, key: str) -> dict:
    matches = [item for item in result["all_differences"] if item.get("key_path") == key]
    assert matches, f"expected finding {key}; found {[item.get('key_path') for item in result['all_differences']]}"
    return matches[0]


def _target_mutation(mutator) -> dict:
    target = _snapshot("target")
    mutator(target["kubernetes"])
    return _compare(_snapshot("source"), target)


def test_timescaledb_schema_is_valid_and_matching_snapshots_pass():
    schema = _schema()
    assert schema
    assert ec.validate_schema(schema) == []
    result = _compare(_snapshot("source"), _snapshot("target"))
    assert result["status"] == "pass"
    assert result["all_differences"] == []


@pytest.mark.parametrize(
    ("collection", "rule_id"),
    [
        ("statefulsets", "timescaledb.statefulset.exists"),
        ("services", "timescaledb.service.exists"),
        ("pvc", "timescaledb.pvc.exists"),
    ],
)
def test_missing_required_resource_is_critical(collection: str, rule_id: str):
    result = _target_mutation(lambda k8s: k8s.__setitem__(collection, []))
    assert _finding(result, rule_id)["severity"] == "critical"


def test_missing_configmap_key_is_critical():
    def mutate(k8s):
        config = k8s["configmaps"][0]
        config["keys"].remove("POSTGRES_WORK_MEM")
        config["values"].pop("POSTGRES_WORK_MEM")

    result = _target_mutation(mutate)
    assert _finding(result, "timescaledb.configmap.work_mem")["severity"] == "critical"


def test_missing_secret_key_is_critical_and_metadata_only():
    result = _target_mutation(
        lambda k8s: k8s["secrets"][0]["keys"].remove("POSTGRES_PASSWORD")
    )
    finding = _finding(result, "timescaledb.secret.postgres_password")
    assert finding["severity"] == "critical"
    assert finding["source_value"] is True and finding["target_value"] is False


def test_secret_backing_regression_is_critical_without_reference_details():
    def mutate(k8s):
        env = k8s["statefulsets"][0]["container_specs"][0]["env"]
        next(item for item in env if item["name"] == "POSTGRES_USER").pop("secret_ref_present")

    result = _target_mutation(mutate)
    assert _finding(result, "timescaledb.statefulset.postgres_user_env")["severity"] == "critical"


def test_wrong_pvc_claim_reference_is_critical():
    result = _target_mutation(
        lambda k8s: k8s["statefulsets"][0]["volume_refs"][0].__setitem__("pvc_claim_name", "wrong")
    )
    assert _finding(result, "timescaledb.statefulset.data_volume")["severity"] == "critical"


def test_wrong_mount_path_is_critical():
    result = _target_mutation(
        lambda k8s: k8s["statefulsets"][0]["container_specs"][0]["volume_mounts"][0].__setitem__("mount_path", "/wrong")
    )
    assert _finding(result, "timescaledb.statefulset.data_mount")["severity"] == "critical"


@pytest.mark.parametrize(
    ("resource", "field", "value", "rule_id"),
    [
        ("statefulsets", "selector", {"app": "wrong"}, "timescaledb.statefulset.selector"),
        ("statefulsets", "service_name", "wrong", "timescaledb.statefulset.service_name"),
    ],
)
def test_statefulset_routing_regression_is_critical(resource, field, value, rule_id):
    result = _target_mutation(lambda k8s: k8s[resource][0].__setitem__(field, value))
    assert _finding(result, rule_id)["severity"] == "critical"


def test_service_selector_mismatch_is_critical():
    result = _target_mutation(
        lambda k8s: k8s["services"][0].__setitem__("selector", {"app": "wrong"})
    )
    assert _finding(result, "timescaledb.service.contract")["severity"] == "critical"


def test_postgresql_container_port_mismatch_is_critical():
    result = _target_mutation(
        lambda k8s: k8s["statefulsets"][0]["container_specs"][0]["ports"][0].__setitem__("container_port", 5433)
    )
    assert _finding(result, "timescaledb.statefulset.postgresql_port")["severity"] == "critical"


def test_image_drift_is_warning():
    def mutate(k8s):
        statefulset = k8s["statefulsets"][0]
        statefulset["images"] = ["timescale/timescaledb-ha:pg18"]
        statefulset["container_specs"][0]["image"] = "timescale/timescaledb-ha:pg18"

    result = _target_mutation(mutate)
    assert _finding(result, "timescaledb.statefulset.image")["severity"] == "warning"


def test_pvc_size_drift_is_warning():
    result = _target_mutation(
        lambda k8s: k8s["pvc"][0].__setitem__("requested_storage", "100Gi")
    )
    finding = _finding(result, "timescaledb.pvc.storage_size_drift")
    assert finding["severity"] == "warning"
    assert finding["source_value"] == "10Gi" and finding["target_value"] == "100Gi"


def test_configmap_tuning_drift_is_warning():
    def mutate(k8s):
        config = k8s["configmaps"][0]
        config["values"]["POSTGRES_MAX_CONNECTIONS"] = ec._build_safe_value_entry(
            "POSTGRES_MAX_CONNECTIONS", "200",
            resource_type="ConfigMap", resource_name="timescaledb-config",
        )

    result = _target_mutation(mutate)
    findings = [item for item in result["all_differences"] if item.get("key_path") == "POSTGRES_MAX_CONNECTIONS"]
    assert findings and findings[0]["severity"] == "warning"


@pytest.mark.parametrize(
    ("field", "value", "rule_id"),
    [
        ("resources.requests.cpu", "500m", "timescaledb.resources.cpu_request.drift"),
        ("resources.limits.memory", "2Gi", "timescaledb.resources.memory_limit.drift"),
    ],
)
def test_resource_sizing_drift_is_warning(field: str, value: str, rule_id: str):
    def mutate(k8s):
        current = k8s["statefulsets"][0]["container_specs"][0]
        parts = field.split(".")
        for part in parts[:-1]:
            current = current[part]
        current[parts[-1]] = value

    result = _target_mutation(mutate)
    assert _finding(result, rule_id)["severity"] == "warning"


def test_readiness_probe_structure_regression_is_critical():
    def mutate(k8s):
        probe = k8s["statefulsets"][0]["container_specs"][0]["readiness_probe"]
        probe["exec"]["command"] = ["/bin/sh", "-c", "true"]

    result = _target_mutation(mutate)
    assert _finding(result, "timescaledb.statefulset.readiness")["severity"] == "critical"


def test_liveness_probe_timing_drift_is_warning():
    result = _target_mutation(
        lambda k8s: k8s["statefulsets"][0]["container_specs"][0]["liveness_probe"].__setitem__("periodSeconds", 30)
    )
    assert _finding(result, "timescaledb.statefulset.liveness.period")["severity"] == "warning"


def test_readiness_probe_timing_drift_is_warning():
    result = _target_mutation(
        lambda k8s: k8s["statefulsets"][0]["container_specs"][0]["readiness_probe"].__setitem__("timeoutSeconds", 9)
    )
    assert _finding(result, "timescaledb.statefulset.readiness.timeout")["severity"] == "warning"


def test_liveness_probe_structure_regression_is_critical():
    def mutate(k8s):
        probe = k8s["statefulsets"][0]["container_specs"][0]["liveness_probe"]
        probe["exec"]["command"] = ["/bin/sh", "-c", "pg_isready"]

    result = _target_mutation(mutate)
    assert _finding(result, "timescaledb.statefulset.liveness")["severity"] == "critical"


@pytest.mark.parametrize(
    ("env_name", "value", "rule_id"),
    [
        ("PGDATA", "/tmp/not-persistent", "timescaledb.statefulset.pgdata"),
        ("POSTGRES_INITDB_ARGS", "--auth-host=trust", "timescaledb.statefulset.scram_initdb"),
    ],
)
def test_required_literal_environment_regression_is_critical(env_name: str, value: str, rule_id: str):
    def mutate(k8s):
        env = k8s["statefulsets"][0]["container_specs"][0]["env"]
        next(item for item in env if item["name"] == env_name)["value"] = value

    assert _finding(_target_mutation(mutate), rule_id)["severity"] == "critical"


def test_missing_configmap_env_from_is_critical():
    result = _target_mutation(
        lambda k8s: k8s["statefulsets"][0]["container_specs"][0].__setitem__("config_map_refs", [])
    )
    assert _finding(result, "timescaledb.statefulset.config_env_from")["severity"] == "critical"


@pytest.mark.parametrize(
    ("field", "value", "rule_id", "severity"),
    [
        ("pod_management_policy", "Parallel", "timescaledb.statefulset.pod_management_policy", "critical"),
        ("update_strategy_type", "OnDelete", "timescaledb.statefulset.update_strategy", "critical"),
        ("restart_policy", "Never", "timescaledb.statefulset.restart_policy", "critical"),
        ("termination_grace_period_seconds", 0, "timescaledb.statefulset.termination_grace_period", "critical"),
        ("replicas", 2, "timescaledb.statefulset.replicas", "warning"),
    ],
)
def test_statefulset_policy_contract(field: str, value, rule_id: str, severity: str):
    result = _target_mutation(lambda k8s: k8s["statefulsets"][0].__setitem__(field, value))
    assert _finding(result, rule_id)["severity"] == severity


@pytest.mark.parametrize(
    ("field", "value", "rule_id"),
    [
        ("fs_group", 0, "timescaledb.security.fs_group"),
        ("fs_group_change_policy", "Always", "timescaledb.security.fs_group_change_policy"),
        ("run_as_group", 0, "timescaledb.security.run_as_group"),
        ("run_as_user", 0, "timescaledb.security.run_as_user"),
    ],
)
def test_pod_security_context_regression_is_critical(field: str, value, rule_id: str):
    result = _target_mutation(
        lambda k8s: k8s["statefulsets"][0]["pod_security_context"].__setitem__(field, value)
    )
    assert _finding(result, rule_id)["severity"] == "critical"


@pytest.mark.parametrize(
    ("field", "value", "rule_id", "severity"),
    [
        ("storage_class", "other-sc", "timescaledb.pvc.storage_class", "warning"),
        ("access_modes", ["ReadOnlyMany"], "timescaledb.pvc.access_mode", "critical"),
        ("volume_mode", "Block", "timescaledb.pvc.volume_mode", "critical"),
    ],
)
def test_pvc_structure_contract(field: str, value, rule_id: str, severity: str):
    result = _target_mutation(lambda k8s: k8s["pvc"][0].__setitem__(field, value))
    assert _finding(result, rule_id)["severity"] == severity


@pytest.mark.parametrize(
    ("field", "value"),
    [
        ("type", "NodePort"),
        ("has_cluster_ip", True),
    ],
)
def test_headless_service_contract_regression_is_critical(field: str, value):
    result = _target_mutation(lambda k8s: k8s["services"][0].__setitem__(field, value))
    assert _finding(result, "timescaledb.service.contract")["severity"] == "critical"


def test_invalid_postgresql_tuning_format_is_warning():
    def mutate(k8s):
        k8s["configmaps"][0]["values"]["POSTGRES_SHARED_BUFFERS"] = ec._build_safe_value_entry(
            "POSTGRES_SHARED_BUFFERS", "0MB", resource_type="ConfigMap",
            resource_name="timescaledb-config",
        )

    result = _target_mutation(mutate)
    assert _finding(result, "timescaledb.configmap.shared_buffers_format")["severity"] == "warning"


def test_secret_type_regression_is_critical():
    result = _target_mutation(
        lambda k8s: k8s["secrets"][0].__setitem__("type", "kubernetes.io/basic-auth")
    )
    assert _finding(result, "timescaledb.secret.postgres_user")["severity"] == "critical"


@pytest.mark.parametrize(
    ("field", "value", "rule_id"),
    [
        ("allow_privilege_escalation", True, "timescaledb.security.allow_privilege_escalation"),
        ("seccomp_profile_type", "Unconfined", "timescaledb.security.seccomp"),
    ],
)
def test_container_security_regression_is_critical(field: str, value, rule_id: str):
    result = _target_mutation(
        lambda k8s: k8s["statefulsets"][0]["container_specs"][0]["security_context"].__setitem__(field, value)
    )
    assert _finding(result, rule_id)["severity"] == "critical"


def test_automount_service_account_token_regression_is_critical():
    result = _target_mutation(
        lambda k8s: k8s["statefulsets"][0].__setitem__("automount_service_account_token", True)
    )
    assert _finding(result, "timescaledb.security.automount_service_account_token")["severity"] == "critical"


def test_generated_platform_resources_and_pods_create_no_findings():
    source = _snapshot("source")
    target = _snapshot("target")
    source["kubernetes"]["configmaps"] = source["kubernetes"]["configmaps"][:1]
    target["kubernetes"]["secrets"] = target["kubernetes"]["secrets"][:1] + [
        {"name": "dynatrace-bootstrapper-certs", "type": "Opaque", "keys": ["cert"]},
    ]
    target["kubernetes"]["pods"].extend([
        {"name": "timescaledb-ephemeral-a", "phase": "Pending", "containers": []},
        {"name": "timescaledb-ephemeral-b", "phase": "Running", "containers": []},
    ])
    assert _compare(source, target)["all_differences"] == []


def test_statefulset_collector_normalizes_contract_and_discards_secret_references(monkeypatch):
    container = {
        "name": "timescaledb", "image": "timescale/timescaledb-ha:pg17",
        "imagePullPolicy": "IfNotPresent",
        "ports": [{"name": "postgresql", "containerPort": 5432}],
        "env": [
            {"name": "POSTGRES_USER", "valueFrom": {"secretKeyRef": {"name": "forbidden-secret-object", "key": "forbidden-secret-key"}}},
            {"name": "PGDATA", "value": "/var/lib/postgresql/data/pgdata"},
            {"name": "UNRELATED", "value": "forbidden-literal-value"},
        ],
        "envFrom": [{"configMapRef": {"name": "timescaledb-config"}}],
        "volumeMounts": [{"name": "timescaledb-data", "mountPath": "/var/lib/postgresql/data"}],
        "securityContext": {"allowPrivilegeEscalation": False, "seccompProfile": {"type": "RuntimeDefault"}},
    }
    item = {
        "metadata": {"name": "timescaledb", "labels": {"app": "timescaledb"}},
        "spec": {
            "serviceName": "timescaledb", "replicas": 1,
            "selector": {"matchLabels": {"app": "timescaledb"}},
            "template": {
                "metadata": {"labels": {"app": "timescaledb"}},
                "spec": {
                    "automountServiceAccountToken": False,
                    "securityContext": {"runAsUser": 1000, "runAsGroup": 1000, "fsGroup": 1000, "fsGroupChangePolicy": "OnRootMismatch"},
                    "containers": [container],
                    "volumes": [{"name": "timescaledb-data", "persistentVolumeClaim": {"claimName": "timescaledb-data"}}],
                },
            },
        },
        "status": {"readyReplicas": 1},
    }
    monkeypatch.setattr(ec, "_kubectl_json", lambda _: {"items": [item]})
    statefulset = ec.collect_statefulsets("timescaledb")[0]
    serialized = json.dumps(statefulset)
    assert statefulset["volume_refs"] == [{"name": "timescaledb-data", "pvc_claim_name": "timescaledb-data"}]
    assert statefulset["container_specs"][0]["config_map_refs"] == ["timescaledb-config"]
    assert "forbidden-secret-object" not in serialized
    assert "forbidden-secret-key" not in serialized
    assert "forbidden-literal-value" not in serialized


def test_secret_collector_and_all_outputs_are_metadata_only(monkeypatch):
    monkeypatch.setattr(ec, "_kubectl_json", lambda _: {"items": [{
        "metadata": {"name": "timescaledb-secret"}, "type": "Opaque",
        "data": {"POSTGRES_PASSWORD": "forbidden-secret-value"},
    }]})
    assert ec.collect_secrets("timescaledb") == [{
        "name": "timescaledb-secret", "type": "Opaque", "keys": ["POSTGRES_PASSWORD"],
    }]

    result = _target_mutation(
        lambda k8s: k8s["statefulsets"][0].__setitem__("automount_service_account_token", True)
    )
    user = ec.build_user_facing_comparison(result)
    artifacts = "\n".join([
        json.dumps(result, default=str),
        json.dumps(user, default=str),
        ec.generate_user_friendly_markdown(user),
        ec.generate_findings_csv(result["all_differences"]),
    ])
    for forbidden in (
        "forbidden-secret-value", "forbidden-secret-object", "forbidden-secret-key",
        "fingerprint", "hmac", "password_length",
    ):
        assert forbidden not in artifacts.lower()


def test_terraform_references_are_metadata_only_and_rendered():
    schema = _schema()
    security_rule = next(
        rule for rule in schema["runtime_rules"]
        if rule["id"] == "timescaledb.security.automount_service_account_token"
    )
    security_rule["source_refs"].append({
        "type": "terraform", "file": "unavailable/optional.tf", "line": "malformed",
        "reason": "Optional malformed metadata must not affect runtime status.",
    })
    target = _snapshot("target")
    target["kubernetes"]["statefulsets"][0]["automount_service_account_token"] = True
    result = ec.compare_snapshots(_snapshot("source"), target, schema=schema)
    finding = _finding(result, "timescaledb.security.automount_service_account_token")
    assert finding["severity"] == "critical"
    assert any(ref.get("file") == "unavailable/optional.tf" for ref in finding["terraform_references"])
    assert all("line" not in ref for ref in finding["terraform_references"] if ref.get("file") == "unavailable/optional.tf")
    user = ec.build_user_facing_comparison(result)
    markdown = ec.generate_user_friendly_markdown(user)
    csv_output = ec.generate_findings_csv(result["all_differences"])
    assert "timescaledb-statefulset.yaml" in markdown
    assert "timescaledb-statefulset.yaml" in csv_output


def test_generic_runtime_rules_resolve_statefulsets_pvcs_and_compare_named_container_fields():
    source = _snapshot("source")["kubernetes"]
    target = copy.deepcopy(source)
    target["statefulsets"][0]["container_specs"][0]["resources"]["limits"]["cpu"] = "2"
    schema = {"runtime_rules": [{
        "id": "generic.resource.drift", "kind": "StatefulSet", "name": "timescaledb",
        "operator": "field_compare", "container": "timescaledb", "field": "resources.limits.cpu",
        "severity": "warning", "required": True, "source_refs": [],
    }, {
        "id": "generic.pvc.exists", "kind": "PVC", "name": "timescaledb-data",
        "operator": "resource_exists", "severity": "critical", "required": True, "source_refs": [],
    }]}
    assert ec.validate_schema(schema) == []
    findings = ec.evaluate_runtime_rules(
        source, target, schema, component="generic", namespace="test",
        src_env="source", tgt_env="target",
    )
    assert [finding["key_path"] for finding in findings] == ["generic.resource.drift"]
    assert findings[0]["source_value"] == "1" and findings[0]["target_value"] == "2"


def test_pvc_status_and_binding_noise_are_not_compared():
    source = _snapshot("source")
    target = _snapshot("target")
    source["kubernetes"]["pvc"][0].update({"phase": "Bound", "has_volume": True})
    target["kubernetes"]["pvc"][0].update({"phase": "Pending", "has_volume": False})
    assert _compare(source, target)["all_differences"] == []
