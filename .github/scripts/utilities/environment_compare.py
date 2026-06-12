"""Environment Comparison MVP — Kubernetes runtime/configuration snapshot and diff.

Collects structured JSON snapshots from two environments and produces
a comparison report highlighting critical, warning, and informational differences.

Usage:
    # Collect snapshot for one environment (requires kubectl configured):
    python environment_compare.py snapshot --environment devops14 --component milvus --output source_snapshot.json

    # Compare two snapshot files:
    python environment_compare.py compare --source source_snapshot.json --target target_snapshot.json \
        --output-json comparison.json --output-md comparison.md

Security:
    - Secret values are NEVER printed or decoded.
    - Only secret/configmap key names are collected.
    - Pod environment variable values are not collected.
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from datetime import datetime, timezone
from typing import Any, Final

# ---------------------------------------------------------------------------
# Component-to-namespace mapping (safe defaults, overridable via --namespace)
# ---------------------------------------------------------------------------
COMPONENT_NAMESPACE_MAP: Final[dict[str, str]] = {
    "milvus": "milvus",
    "kafka": "kafka",
    "temporal": "temporal",
    "integration-hub": "integration-hub",
    "enterprise-memory": "enterprise-memory",
    "keycloak": "keycloak",
    "litellm": "litellm",
    "minio": "minio",
    "opa": "opa",
    "redis": "redis",
    "timescaledb": "timescaledb",
    "secgov": "secgov-audit",
}


# ---------------------------------------------------------------------------
# kubectl helpers
# ---------------------------------------------------------------------------
KUBECTL_TIMEOUT: Final[int] = 60


def _kubectl_json(args: list[str], timeout: int = KUBECTL_TIMEOUT) -> Any:
    """Run kubectl with -o json and return parsed JSON, or None on failure."""
    cmd = ["kubectl"] + args + ["-o", "json"]
    try:
        result = subprocess.run(
            cmd, capture_output=True, text=True, timeout=timeout, check=False
        )
        if result.returncode != 0:
            return None
        return json.loads(result.stdout)
    except (subprocess.TimeoutExpired, json.JSONDecodeError):
        return None


def _kubectl_exists(resource: str, name: str, namespace: str | None = None) -> bool:
    """Check if a resource exists."""
    cmd = ["kubectl", "get", resource, name]
    if namespace:
        cmd += ["-n", namespace]
    try:
        result = subprocess.run(
            cmd, capture_output=True, text=True, timeout=30, check=False
        )
        return result.returncode == 0
    except subprocess.TimeoutExpired:
        return False


# ---------------------------------------------------------------------------
# Snapshot collection
# ---------------------------------------------------------------------------


def collect_namespace_info(namespace: str) -> dict[str, Any]:
    """Collect namespace existence and labels."""
    exists = _kubectl_exists("namespace", namespace)
    labels: dict[str, str] = {}
    if exists:
        data = _kubectl_json(["get", "namespace", namespace])
        if data and "metadata" in data:
            labels = data["metadata"].get("labels", {})
    return {"name": namespace, "exists": exists, "labels": labels}


def collect_deployments(namespace: str) -> list[dict[str, Any]]:
    """Collect deployment metadata."""
    data = _kubectl_json(["get", "deployments", "-n", namespace])
    if not data or "items" not in data:
        return []

    result = []
    for item in data["items"]:
        spec = item.get("spec", {})
        status = item.get("status", {})
        metadata = item.get("metadata", {})
        template_spec = spec.get("template", {}).get("spec", {})
        containers = template_spec.get("containers", [])

        result.append({
            "name": metadata.get("name", ""),
            "replicas": spec.get("replicas", 0),
            "ready_replicas": status.get("readyReplicas", 0),
            "available_replicas": status.get("availableReplicas", 0),
            "images": [c.get("image", "") for c in containers],
            "container_names": [c.get("name", "") for c in containers],
            "labels": metadata.get("labels", {}),
        })
    return result


def collect_statefulsets(namespace: str) -> list[dict[str, Any]]:
    """Collect statefulset metadata."""
    data = _kubectl_json(["get", "statefulsets", "-n", namespace])
    if not data or "items" not in data:
        return []

    result = []
    for item in data["items"]:
        spec = item.get("spec", {})
        status = item.get("status", {})
        metadata = item.get("metadata", {})
        template_spec = spec.get("template", {}).get("spec", {})
        containers = template_spec.get("containers", [])
        vcts = spec.get("volumeClaimTemplates", [])

        result.append({
            "name": metadata.get("name", ""),
            "replicas": spec.get("replicas", 0),
            "ready_replicas": status.get("readyReplicas", 0),
            "images": [c.get("image", "") for c in containers],
            "container_names": [c.get("name", "") for c in containers],
            "volume_claim_templates": [
                {
                    "name": v.get("metadata", {}).get("name", ""),
                    "storage_class": v.get("spec", {}).get("storageClassName", ""),
                    "storage": v.get("spec", {}).get("resources", {}).get("requests", {}).get("storage", ""),
                    "access_modes": v.get("spec", {}).get("accessModes", []),
                }
                for v in vcts
            ],
            "labels": metadata.get("labels", {}),
        })
    return result


def collect_pods(namespace: str) -> list[dict[str, Any]]:
    """Collect pod metadata (safe fields only)."""
    data = _kubectl_json(["get", "pods", "-n", namespace])
    if not data or "items" not in data:
        return []

    result = []
    for item in data["items"]:
        metadata = item.get("metadata", {})
        spec = item.get("spec", {})
        status = item.get("status", {})
        container_statuses = status.get("containerStatuses", [])

        pod_info: dict[str, Any] = {
            "name": metadata.get("name", ""),
            "phase": status.get("phase", "Unknown"),
            "node_name": spec.get("nodeName", ""),
            "labels": metadata.get("labels", {}),
            "containers": [],
        }

        for cs in container_statuses:
            state = cs.get("state", {})
            waiting_reason = ""
            terminated_reason = ""
            if "waiting" in state:
                waiting_reason = state["waiting"].get("reason", "")
            if "terminated" in state:
                terminated_reason = state["terminated"].get("reason", "")

            pod_info["containers"].append({
                "name": cs.get("name", ""),
                "ready": cs.get("ready", False),
                "restart_count": cs.get("restartCount", 0),
                "image": cs.get("image", ""),
                "waiting_reason": waiting_reason,
                "terminated_reason": terminated_reason,
            })

        result.append(pod_info)
    return result


def collect_services(namespace: str) -> list[dict[str, Any]]:
    """Collect service metadata."""
    data = _kubectl_json(["get", "services", "-n", namespace])
    if not data or "items" not in data:
        return []

    result = []
    for item in data["items"]:
        spec = item.get("spec", {})
        metadata = item.get("metadata", {})
        result.append({
            "name": metadata.get("name", ""),
            "type": spec.get("type", ""),
            "ports": [
                {"port": p.get("port"), "protocol": p.get("protocol", "TCP"), "target_port": p.get("targetPort")}
                for p in spec.get("ports", [])
            ],
            "selector": spec.get("selector", {}),
            "has_cluster_ip": bool(spec.get("clusterIP") and spec.get("clusterIP") != "None"),
        })
    return result


def collect_endpoints(namespace: str) -> list[dict[str, Any]]:
    """Collect endpoint metadata (no raw IPs exposed)."""
    data = _kubectl_json(["get", "endpoints", "-n", namespace])
    if not data or "items" not in data:
        return []

    result = []
    for item in data["items"]:
        metadata = item.get("metadata", {})
        subsets = item.get("subsets", [])
        ready_count = 0
        not_ready_count = 0
        ports: list[dict[str, Any]] = []

        for subset in subsets:
            ready_count += len(subset.get("addresses", []))
            not_ready_count += len(subset.get("notReadyAddresses", []))
            for p in subset.get("ports", []):
                ports.append({"port": p.get("port"), "protocol": p.get("protocol", "TCP"), "name": p.get("name", "")})

        result.append({
            "name": metadata.get("name", ""),
            "ready_addresses_count": ready_count,
            "not_ready_addresses_count": not_ready_count,
            "ports": ports,
        })
    return result


def collect_ingresses(namespace: str) -> list[dict[str, Any]]:
    """Collect ingress metadata."""
    data = _kubectl_json(["get", "ingresses", "-n", namespace])
    if not data or "items" not in data:
        return []

    result = []
    for item in data["items"]:
        metadata = item.get("metadata", {})
        spec = item.get("spec", {})
        tls = spec.get("tls", [])
        rules = spec.get("rules", [])

        hosts: list[str] = []
        paths: list[str] = []
        for rule in rules:
            if rule.get("host"):
                hosts.append(rule["host"])
            for path_entry in rule.get("http", {}).get("paths", []):
                paths.append(path_entry.get("path", "/"))

        result.append({
            "name": metadata.get("name", ""),
            "hosts": hosts,
            "paths": paths,
            "tls_enabled": len(tls) > 0,
            "ingress_class": spec.get("ingressClassName", metadata.get("annotations", {}).get("kubernetes.io/ingress.class", "")),
        })
    return result


def collect_configmaps(namespace: str) -> list[dict[str, Any]]:
    """Collect configmap names and key names only (never values)."""
    data = _kubectl_json(["get", "configmaps", "-n", namespace])
    if not data or "items" not in data:
        return []

    result = []
    for item in data["items"]:
        metadata = item.get("metadata", {})
        # Only key names, never values
        keys = list((item.get("data") or {}).keys()) + list((item.get("binaryData") or {}).keys())
        result.append({
            "name": metadata.get("name", ""),
            "keys": sorted(keys),
        })
    return result


def collect_secrets(namespace: str) -> list[dict[str, Any]]:
    """Collect secret names and key names only (NEVER values or decoded data)."""
    data = _kubectl_json(["get", "secrets", "-n", namespace])
    if not data or "items" not in data:
        return []

    result = []
    for item in data["items"]:
        metadata = item.get("metadata", {})
        secret_type = item.get("type", "")
        # Only key names — values are never collected
        keys = list((item.get("data") or {}).keys())
        result.append({
            "name": metadata.get("name", ""),
            "type": secret_type,
            "keys": sorted(keys),
        })
    return result


def collect_hpa(namespace: str) -> list[dict[str, Any]]:
    """Collect HPA metadata."""
    data = _kubectl_json(["get", "hpa", "-n", namespace])
    if not data or "items" not in data:
        return []

    result = []
    for item in data["items"]:
        metadata = item.get("metadata", {})
        spec = item.get("spec", {})
        status = item.get("status", {})
        conditions = status.get("conditions", [])

        result.append({
            "name": metadata.get("name", ""),
            "min_replicas": spec.get("minReplicas", 0),
            "max_replicas": spec.get("maxReplicas", 0),
            "current_replicas": status.get("currentReplicas", 0),
            "desired_replicas": status.get("desiredReplicas", 0),
            "conditions": [
                {"type": c.get("type", ""), "status": c.get("status", ""), "reason": c.get("reason", "")}
                for c in conditions
            ],
        })
    return result


def collect_pvcs(namespace: str) -> list[dict[str, Any]]:
    """Collect PVC metadata (especially useful for Milvus)."""
    data = _kubectl_json(["get", "pvc", "-n", namespace])
    if not data or "items" not in data:
        return []

    result = []
    for item in data["items"]:
        metadata = item.get("metadata", {})
        spec = item.get("spec", {})
        status = item.get("status", {})
        result.append({
            "name": metadata.get("name", ""),
            "phase": status.get("phase", ""),
            "storage_class": spec.get("storageClassName", ""),
            "requested_storage": spec.get("resources", {}).get("requests", {}).get("storage", ""),
            "access_modes": spec.get("accessModes", []),
            "has_volume": bool(spec.get("volumeName")),
        })
    return result


def collect_snapshot(
    environment: str,
    component: str,
    namespace: str,
    *,
    include_secrets: bool = True,
    include_configmaps: bool = True,
) -> dict[str, Any]:
    """Collect a full Kubernetes snapshot for one environment/component."""
    ns_info = collect_namespace_info(namespace)

    kubernetes: dict[str, Any] = {"namespace": ns_info}

    if not ns_info["exists"]:
        # Namespace doesn't exist — return minimal snapshot
        kubernetes.update({
            "deployments": [],
            "statefulsets": [],
            "pods": [],
            "services": [],
            "endpoints": [],
            "ingresses": [],
            "configmaps": [],
            "secrets": [],
            "hpa": [],
            "pvc": [],
        })
        return _build_snapshot(environment, component, namespace, kubernetes)

    kubernetes["deployments"] = collect_deployments(namespace)
    kubernetes["statefulsets"] = collect_statefulsets(namespace)
    kubernetes["pods"] = collect_pods(namespace)
    kubernetes["services"] = collect_services(namespace)
    kubernetes["endpoints"] = collect_endpoints(namespace)
    kubernetes["ingresses"] = collect_ingresses(namespace)
    kubernetes["configmaps"] = collect_configmaps(namespace) if include_configmaps else []
    kubernetes["secrets"] = collect_secrets(namespace) if include_secrets else []
    kubernetes["hpa"] = collect_hpa(namespace)
    kubernetes["pvc"] = collect_pvcs(namespace)

    return _build_snapshot(environment, component, namespace, kubernetes)


def _build_snapshot(
    environment: str, component: str, namespace: str, kubernetes: dict[str, Any]
) -> dict[str, Any]:
    """Wrap kubernetes data in the standard snapshot envelope."""
    # Compute summary
    critical_count = 0
    warning_count = 0

    if not kubernetes["namespace"]["exists"]:
        critical_count += 1

    for pod in kubernetes.get("pods", []):
        for container in pod.get("containers", []):
            if container.get("waiting_reason") or container.get("terminated_reason"):
                warning_count += 1
            if container.get("restart_count", 0) > 10:
                warning_count += 1

    status = "pass"
    if critical_count > 0:
        status = "critical"
    elif warning_count > 0:
        status = "warning"

    return {
        "run": {
            "environment": environment,
            "cloud": "aws",
            "component": component,
            "namespace": namespace,
            "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        },
        "kubernetes": kubernetes,
        "summary": {
            "status": status,
            "critical_count": critical_count,
            "warning_count": warning_count,
            "info_count": 0,
        },
    }


# ---------------------------------------------------------------------------
# Comparison logic
# ---------------------------------------------------------------------------

SEVERITY_CRITICAL = "critical"
SEVERITY_WARNING = "warning"
SEVERITY_INFO = "info"


def _diff_entry(severity: str, category: str, message: str, source_val: Any = None, target_val: Any = None) -> dict[str, Any]:
    """Create a single diff entry."""
    entry: dict[str, Any] = {
        "severity": severity,
        "category": category,
        "message": message,
    }
    if source_val is not None:
        entry["source_value"] = source_val
    if target_val is not None:
        entry["target_value"] = target_val
    return entry


def _compare_resource_lists(
    source_list: list[dict[str, Any]],
    target_list: list[dict[str, Any]],
    resource_type: str,
    *,
    critical_if_missing: bool = True,
) -> list[dict[str, Any]]:
    """Compare two lists of named resources and detect missing/extra/differing items."""
    diffs: list[dict[str, Any]] = []

    source_map = {item["name"]: item for item in source_list}
    target_map = {item["name"]: item for item in target_list}

    source_names = set(source_map.keys())
    target_names = set(target_map.keys())

    # Missing in target (exists in source)
    for name in sorted(source_names - target_names):
        severity = SEVERITY_CRITICAL if critical_if_missing else SEVERITY_WARNING
        diffs.append(_diff_entry(
            severity, resource_type,
            f"{resource_type} '{name}' exists in source but missing in target"
        ))

    # Extra in target (exists only in target)
    for name in sorted(target_names - source_names):
        diffs.append(_diff_entry(
            SEVERITY_WARNING, resource_type,
            f"{resource_type} '{name}' exists only in target"
        ))

    # Compare common resources
    for name in sorted(source_names & target_names):
        src = source_map[name]
        tgt = target_map[name]
        diffs.extend(_compare_single_resource(src, tgt, resource_type, name))

    return diffs


def _compare_single_resource(
    src: dict[str, Any], tgt: dict[str, Any], resource_type: str, name: str
) -> list[dict[str, Any]]:
    """Compare two instances of the same named resource."""
    diffs: list[dict[str, Any]] = []

    # Image comparison (deployments, statefulsets)
    if "images" in src and "images" in tgt:
        src_images = sorted(src.get("images", []))
        tgt_images = sorted(tgt.get("images", []))
        if src_images != tgt_images:
            diffs.append(_diff_entry(
                SEVERITY_CRITICAL, resource_type,
                f"{resource_type} '{name}' image differs",
                source_val=src_images, target_val=tgt_images,
            ))

    # Replica comparison
    if "replicas" in src and "replicas" in tgt:
        if src.get("replicas") != tgt.get("replicas"):
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' replica count differs",
                source_val=src.get("replicas"), target_val=tgt.get("replicas"),
            ))

    if "ready_replicas" in src and "ready_replicas" in tgt:
        if src.get("ready_replicas") != tgt.get("ready_replicas"):
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' ready replica count differs",
                source_val=src.get("ready_replicas"), target_val=tgt.get("ready_replicas"),
            ))

    # Endpoint comparison
    if "ready_addresses_count" in src and "ready_addresses_count" in tgt:
        src_ready = src.get("ready_addresses_count", 0)
        tgt_ready = tgt.get("ready_addresses_count", 0)
        if src_ready > 0 and tgt_ready == 0:
            diffs.append(_diff_entry(
                SEVERITY_CRITICAL, resource_type,
                f"{resource_type} '{name}' has ready addresses in source but none in target",
                source_val=src_ready, target_val=tgt_ready,
            ))
        elif src_ready != tgt_ready:
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' ready address count differs",
                source_val=src_ready, target_val=tgt_ready,
            ))

    # ConfigMap/Secret key comparison
    if "keys" in src and "keys" in tgt:
        src_keys = set(src.get("keys", []))
        tgt_keys = set(tgt.get("keys", []))
        missing_keys = src_keys - tgt_keys
        extra_keys = tgt_keys - src_keys
        if missing_keys:
            diffs.append(_diff_entry(
                SEVERITY_CRITICAL, resource_type,
                f"{resource_type} '{name}' has keys in source missing from target: {sorted(missing_keys)}",
            ))
        if extra_keys:
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' has extra keys in target: {sorted(extra_keys)}",
            ))

    # PVC comparison
    if "phase" in src and "phase" in tgt and resource_type.lower() == "pvc":
        if src.get("phase") == "Bound" and tgt.get("phase") != "Bound":
            diffs.append(_diff_entry(
                SEVERITY_CRITICAL, resource_type,
                f"{resource_type} '{name}' is Bound in source but '{tgt.get('phase')}' in target",
            ))
        elif src.get("phase") != tgt.get("phase"):
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' phase differs",
                source_val=src.get("phase"), target_val=tgt.get("phase"),
            ))

    # HPA comparison
    if "min_replicas" in src and "min_replicas" in tgt:
        for field in ("min_replicas", "max_replicas", "current_replicas", "desired_replicas"):
            if src.get(field) != tgt.get(field):
                diffs.append(_diff_entry(
                    SEVERITY_WARNING, resource_type,
                    f"{resource_type} '{name}' {field} differs",
                    source_val=src.get(field), target_val=tgt.get(field),
                ))

    # Ingress comparison
    if "hosts" in src and "hosts" in tgt:
        if sorted(src.get("hosts", [])) != sorted(tgt.get("hosts", [])):
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' hosts differ",
                source_val=src.get("hosts"), target_val=tgt.get("hosts"),
            ))
        if sorted(src.get("paths", [])) != sorted(tgt.get("paths", [])):
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' paths differ",
                source_val=src.get("paths"), target_val=tgt.get("paths"),
            ))

    # Service type/ports comparison
    if "type" in src and "type" in tgt and "ports" in src:
        if src.get("type") != tgt.get("type"):
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' type differs",
                source_val=src.get("type"), target_val=tgt.get("type"),
            ))

    return diffs


def _compare_pods(source_pods: list[dict[str, Any]], target_pods: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Compare pods with awareness of running/failing states and restart counts."""
    diffs: list[dict[str, Any]] = []

    source_map = {p["name"]: p for p in source_pods}
    target_map = {p["name"]: p for p in target_pods}

    # Pod-level: check phase differences for pods that exist in both
    # Note: pod names may differ due to random suffixes; compare by deployment prefix
    # For MVP, do direct name matching (works for statefulsets; deployments may not match exactly)
    source_names = set(source_map.keys())
    target_names = set(target_map.keys())

    # Compare pods that exist in both
    for name in sorted(source_names & target_names):
        src = source_map[name]
        tgt = target_map[name]

        # Phase difference
        if src["phase"] == "Running" and tgt["phase"] != "Running":
            diffs.append(_diff_entry(
                SEVERITY_CRITICAL, "Pod",
                f"Pod '{name}' is Running in source but '{tgt['phase']}' in target",
            ))

        # Container restart counts
        for src_c in src.get("containers", []):
            tgt_containers = {c["name"]: c for c in tgt.get("containers", [])}
            tgt_c = tgt_containers.get(src_c["name"])
            if tgt_c and tgt_c.get("restart_count", 0) > src_c.get("restart_count", 0) + 5:
                diffs.append(_diff_entry(
                    SEVERITY_WARNING, "Pod",
                    f"Pod '{name}' container '{src_c['name']}' has higher restart count in target",
                    source_val=src_c.get("restart_count"), target_val=tgt_c.get("restart_count"),
                ))

            # Waiting/terminated reasons in target
            if tgt_c and (tgt_c.get("waiting_reason") or tgt_c.get("terminated_reason")):
                reason = tgt_c.get("waiting_reason") or tgt_c.get("terminated_reason")
                if not (src_c.get("waiting_reason") or src_c.get("terminated_reason")):
                    diffs.append(_diff_entry(
                        SEVERITY_CRITICAL, "Pod",
                        f"Pod '{name}' container '{src_c['name']}' is unhealthy in target: {reason}",
                    ))

    # Info: pod count difference
    if len(source_pods) != len(target_pods):
        diffs.append(_diff_entry(
            SEVERITY_INFO, "Pod",
            f"Pod count differs (source: {len(source_pods)}, target: {len(target_pods)})",
        ))

    return diffs


def compare_snapshots(source: dict[str, Any], target: dict[str, Any]) -> dict[str, Any]:
    """Compare two environment snapshots and produce a structured comparison."""
    diffs: list[dict[str, Any]] = []
    src_k8s = source.get("kubernetes", {})
    tgt_k8s = target.get("kubernetes", {})

    # Namespace comparison
    src_ns = src_k8s.get("namespace", {})
    tgt_ns = tgt_k8s.get("namespace", {})

    if src_ns.get("exists") and not tgt_ns.get("exists"):
        diffs.append(_diff_entry(
            SEVERITY_CRITICAL, "Namespace",
            f"Namespace '{src_ns.get('name')}' exists in source but missing in target",
        ))
    elif not src_ns.get("exists") and tgt_ns.get("exists"):
        diffs.append(_diff_entry(
            SEVERITY_INFO, "Namespace",
            f"Namespace '{tgt_ns.get('name')}' exists in target but missing in source",
        ))

    # Resource-level comparisons
    diffs.extend(_compare_resource_lists(
        src_k8s.get("deployments", []), tgt_k8s.get("deployments", []),
        "Deployment", critical_if_missing=True,
    ))
    diffs.extend(_compare_resource_lists(
        src_k8s.get("statefulsets", []), tgt_k8s.get("statefulsets", []),
        "StatefulSet", critical_if_missing=True,
    ))
    diffs.extend(_compare_resource_lists(
        src_k8s.get("services", []), tgt_k8s.get("services", []),
        "Service", critical_if_missing=True,
    ))
    diffs.extend(_compare_resource_lists(
        src_k8s.get("endpoints", []), tgt_k8s.get("endpoints", []),
        "Endpoint", critical_if_missing=False,
    ))
    diffs.extend(_compare_resource_lists(
        src_k8s.get("ingresses", []), tgt_k8s.get("ingresses", []),
        "Ingress", critical_if_missing=False,
    ))
    diffs.extend(_compare_resource_lists(
        src_k8s.get("configmaps", []), tgt_k8s.get("configmaps", []),
        "ConfigMap", critical_if_missing=False,
    ))
    diffs.extend(_compare_resource_lists(
        src_k8s.get("secrets", []), tgt_k8s.get("secrets", []),
        "Secret", critical_if_missing=False,
    ))
    diffs.extend(_compare_resource_lists(
        src_k8s.get("hpa", []), tgt_k8s.get("hpa", []),
        "HPA", critical_if_missing=False,
    ))
    diffs.extend(_compare_resource_lists(
        src_k8s.get("pvc", []), tgt_k8s.get("pvc", []),
        "PVC", critical_if_missing=False,
    ))

    # Pod comparison (special handling)
    diffs.extend(_compare_pods(
        src_k8s.get("pods", []), tgt_k8s.get("pods", []),
    ))

    # Classify
    critical = [d for d in diffs if d["severity"] == SEVERITY_CRITICAL]
    warnings = [d for d in diffs if d["severity"] == SEVERITY_WARNING]
    info = [d for d in diffs if d["severity"] == SEVERITY_INFO]

    overall_status = "pass"
    if critical:
        overall_status = "critical"
    elif warnings:
        overall_status = "warning"

    return {
        "source_environment": source.get("run", {}).get("environment", ""),
        "target_environment": target.get("run", {}).get("environment", ""),
        "component": source.get("run", {}).get("component", ""),
        "namespace": source.get("run", {}).get("namespace", ""),
        "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "status": overall_status,
        "critical": critical,
        "warnings": warnings,
        "info": info,
        "summary": {
            "critical_count": len(critical),
            "warning_count": len(warnings),
            "info_count": len(info),
        },
    }


# ---------------------------------------------------------------------------
# Report generation
# ---------------------------------------------------------------------------


def generate_markdown_report(comparison: dict[str, Any], source: dict[str, Any], target: dict[str, Any]) -> str:
    """Generate a human-readable markdown comparison report."""
    lines: list[str] = []

    src_env = comparison.get("source_environment", "")
    tgt_env = comparison.get("target_environment", "")
    component = comparison.get("component", "")
    namespace = comparison.get("namespace", "")
    status = comparison.get("status", "pass").upper()

    lines.append("# Environment Comparison Report")
    lines.append("")
    lines.append("## Overview")
    lines.append("")
    lines.append(f"| Field | Value |")
    lines.append(f"|-------|-------|")
    lines.append(f"| Source | **{src_env}** |")
    lines.append(f"| Target | **{tgt_env}** |")
    lines.append(f"| Component | {component} |")
    lines.append(f"| Namespace | {namespace} |")
    lines.append(f"| Status | **{status}** |")
    lines.append(f"| Timestamp | {comparison.get('timestamp_utc', '')} |")
    lines.append("")

    # Source summary
    lines.append("## Source Environment")
    lines.append("")
    src_k8s = source.get("kubernetes", {})
    lines.append(f"- Namespace exists: {src_k8s.get('namespace', {}).get('exists', False)}")
    lines.append(f"- Deployments: {len(src_k8s.get('deployments', []))}")
    lines.append(f"- StatefulSets: {len(src_k8s.get('statefulsets', []))}")
    lines.append(f"- Pods: {len(src_k8s.get('pods', []))}")
    lines.append(f"- Services: {len(src_k8s.get('services', []))}")
    lines.append(f"- PVCs: {len(src_k8s.get('pvc', []))}")
    lines.append("")

    # Target summary
    lines.append("## Target Environment")
    lines.append("")
    tgt_k8s = target.get("kubernetes", {})
    lines.append(f"- Namespace exists: {tgt_k8s.get('namespace', {}).get('exists', False)}")
    lines.append(f"- Deployments: {len(tgt_k8s.get('deployments', []))}")
    lines.append(f"- StatefulSets: {len(tgt_k8s.get('statefulsets', []))}")
    lines.append(f"- Pods: {len(tgt_k8s.get('pods', []))}")
    lines.append(f"- Services: {len(tgt_k8s.get('services', []))}")
    lines.append(f"- PVCs: {len(tgt_k8s.get('pvc', []))}")
    lines.append("")

    # Critical differences
    critical = comparison.get("critical", [])
    lines.append("## Critical Differences")
    lines.append("")
    if critical:
        for d in critical:
            msg = f"- **[{d['category']}]** {d['message']}"
            if "source_value" in d or "target_value" in d:
                msg += f" (source: `{d.get('source_value', 'N/A')}`, target: `{d.get('target_value', 'N/A')}`)"
            lines.append(msg)
    else:
        lines.append("- None")
    lines.append("")

    # Warnings
    warnings = comparison.get("warnings", [])
    lines.append("## Warnings")
    lines.append("")
    if warnings:
        for d in warnings:
            msg = f"- **[{d['category']}]** {d['message']}"
            if "source_value" in d or "target_value" in d:
                msg += f" (source: `{d.get('source_value', 'N/A')}`, target: `{d.get('target_value', 'N/A')}`)"
            lines.append(msg)
    else:
        lines.append("- None")
    lines.append("")

    # Info
    info = comparison.get("info", [])
    lines.append("## Informational Differences")
    lines.append("")
    if info:
        for d in info:
            lines.append(f"- **[{d['category']}]** {d['message']}")
    else:
        lines.append("- None")
    lines.append("")

    # Resource summary table
    lines.append("## Resource Summary")
    lines.append("")
    lines.append("| Resource | Source Count | Target Count |")
    lines.append("|----------|-------------|--------------|")
    for resource_type in ("deployments", "statefulsets", "pods", "services", "endpoints", "ingresses", "configmaps", "secrets", "hpa", "pvc"):
        src_count = len(src_k8s.get(resource_type, []))
        tgt_count = len(tgt_k8s.get(resource_type, []))
        marker = " ⚠️" if src_count != tgt_count else ""
        lines.append(f"| {resource_type.capitalize()} | {src_count} | {tgt_count}{marker} |")
    lines.append("")

    # Suggested next checks
    lines.append("## Suggested Next Checks")
    lines.append("")
    if critical:
        lines.append("- Investigate critical differences immediately")
        lines.append("- Check if the target environment has been deployed recently")
        lines.append("- Verify that required Helm releases/ArgoCD apps are synced in target")
    if warnings:
        lines.append("- Review warning differences for potential issues")
        lines.append("- Compare Helm values between environments if image tags differ")
    if not critical and not warnings:
        lines.append("- Environments appear consistent for this component")
        lines.append("- If issues persist, check application-level logs")
    lines.append("")

    return "\n".join(lines)


def generate_step_summary(comparison: dict[str, Any]) -> str:
    """Generate a concise GitHub Step Summary."""
    lines: list[str] = []
    src_env = comparison.get("source_environment", "")
    tgt_env = comparison.get("target_environment", "")
    component = comparison.get("component", "")
    status = comparison.get("status", "pass").upper()

    lines.append("# Environment Comparison")
    lines.append("")
    lines.append(f"Source: **{src_env}**  ")
    lines.append(f"Target: **{tgt_env}**  ")
    lines.append(f"Component: **{component}**  ")
    lines.append("")
    lines.append(f"Status: **{status}**")
    lines.append("")

    critical = comparison.get("critical", [])
    lines.append("## Critical differences")
    if critical:
        for d in critical:
            lines.append(f"- {d['message']}")
    else:
        lines.append("- None")
    lines.append("")

    warnings = comparison.get("warnings", [])
    lines.append("## Warnings")
    if warnings:
        for d in warnings[:10]:  # Limit to 10 in summary
            lines.append(f"- {d['message']}")
        if len(warnings) > 10:
            lines.append(f"- ... and {len(warnings) - 10} more warnings")
    else:
        lines.append("- None")
    lines.append("")

    lines.append("## Artifacts")
    lines.append("- source_snapshot.json")
    lines.append("- target_snapshot.json")
    lines.append("- comparison.json")
    lines.append("- comparison.md")
    lines.append("")

    return "\n".join(lines)


# ---------------------------------------------------------------------------
# CLI entry point
# ---------------------------------------------------------------------------


def resolve_namespace(component: str, namespace_override: str | None = None) -> str:
    """Resolve the Kubernetes namespace for a component."""
    if namespace_override:
        return namespace_override
    return COMPONENT_NAMESPACE_MAP.get(component, component)


def cmd_snapshot(args: argparse.Namespace) -> int:
    """Handle the 'snapshot' subcommand."""
    namespace = resolve_namespace(args.component, args.namespace)
    print(f"Collecting snapshot for environment={args.environment}, component={args.component}, namespace={namespace}")

    snapshot = collect_snapshot(
        environment=args.environment,
        component=args.component,
        namespace=namespace,
        include_secrets=args.include_secrets_metadata,
        include_configmaps=args.include_configmaps_metadata,
    )

    with open(args.output, "w", encoding="utf-8") as f:
        json.dump(snapshot, f, indent=2, default=str)

    print(f"Snapshot saved to {args.output}")
    ns_exists = snapshot["kubernetes"]["namespace"]["exists"]
    print(f"  Namespace '{namespace}' exists: {ns_exists}")
    if ns_exists:
        print(f"  Deployments: {len(snapshot['kubernetes']['deployments'])}")
        print(f"  StatefulSets: {len(snapshot['kubernetes']['statefulsets'])}")
        print(f"  Pods: {len(snapshot['kubernetes']['pods'])}")
        print(f"  Services: {len(snapshot['kubernetes']['services'])}")
    return 0


def cmd_compare(args: argparse.Namespace) -> int:
    """Handle the 'compare' subcommand."""
    with open(args.source, "r", encoding="utf-8") as f:
        source = json.load(f)
    with open(args.target, "r", encoding="utf-8") as f:
        target = json.load(f)

    print(f"Comparing: {source['run']['environment']} vs {target['run']['environment']}")
    print(f"Component: {source['run']['component']}")

    comparison = compare_snapshots(source, target)

    # Write comparison JSON
    with open(args.output_json, "w", encoding="utf-8") as f:
        json.dump(comparison, f, indent=2, default=str)
    print(f"Comparison JSON saved to {args.output_json}")

    # Write comparison markdown
    md_report = generate_markdown_report(comparison, source, target)
    with open(args.output_md, "w", encoding="utf-8") as f:
        f.write(md_report)
    print(f"Comparison markdown saved to {args.output_md}")

    # Write step summary if requested
    if args.step_summary:
        summary = generate_step_summary(comparison)
        with open(args.step_summary, "a", encoding="utf-8") as f:
            f.write(summary)
        print(f"Step summary appended to {args.step_summary}")

    # Print summary
    print(f"\nResult: {comparison['status'].upper()}")
    print(f"  Critical: {comparison['summary']['critical_count']}")
    print(f"  Warnings: {comparison['summary']['warning_count']}")
    print(f"  Info: {comparison['summary']['info_count']}")

    # Exit code based on fail_on_critical
    if args.fail_on_critical and comparison["summary"]["critical_count"] > 0:
        print("\n❌ Critical differences found and --fail-on-critical is set. Exiting with error.")
        return 1

    return 0


def main() -> int:
    """Main entry point."""
    parser = argparse.ArgumentParser(
        description="Environment Comparison MVP — Kubernetes snapshot and diff tool"
    )
    subparsers = parser.add_subparsers(dest="command", required=True)

    # Snapshot subcommand
    snap_parser = subparsers.add_parser("snapshot", help="Collect a Kubernetes snapshot for one environment")
    snap_parser.add_argument("--environment", required=True, help="Environment name (e.g., devops14)")
    snap_parser.add_argument("--component", required=True, help="Component name (e.g., milvus)")
    snap_parser.add_argument("--namespace", default=None, help="Override namespace (default: derived from component)")
    snap_parser.add_argument("--output", required=True, help="Output JSON file path")
    snap_parser.add_argument("--include-secrets-metadata", action="store_true", default=True, dest="include_secrets_metadata")
    snap_parser.add_argument("--no-secrets-metadata", action="store_false", dest="include_secrets_metadata")
    snap_parser.add_argument("--include-configmaps-metadata", action="store_true", default=True, dest="include_configmaps_metadata")
    snap_parser.add_argument("--no-configmaps-metadata", action="store_false", dest="include_configmaps_metadata")

    # Compare subcommand
    cmp_parser = subparsers.add_parser("compare", help="Compare two snapshot JSON files")
    cmp_parser.add_argument("--source", required=True, help="Source snapshot JSON file")
    cmp_parser.add_argument("--target", required=True, help="Target snapshot JSON file")
    cmp_parser.add_argument("--output-json", required=True, help="Output comparison JSON file")
    cmp_parser.add_argument("--output-md", required=True, help="Output comparison markdown file")
    cmp_parser.add_argument("--step-summary", default=None, help="Path to GITHUB_STEP_SUMMARY file (append)")
    cmp_parser.add_argument("--fail-on-critical", action="store_true", default=False, help="Exit with error if critical differences found")

    args = parser.parse_args()

    if args.command == "snapshot":
        return cmd_snapshot(args)
    elif args.command == "compare":
        return cmd_compare(args)
    else:
        parser.print_help()
        return 1


if __name__ == "__main__":
    sys.exit(main())
