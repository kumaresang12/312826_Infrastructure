"""Environment Comparison — Kubernetes runtime/configuration snapshot and diff.

Collects structured JSON snapshots from two environments and produces
a comparison report highlighting critical, warning, and informational differences.

Supports single-component mode and 'all' mode (multi-namespace aggregation).

Usage:
    # Collect snapshot for one environment (requires kubectl configured):
    python environment_compare.py snapshot --environment devops14 --component milvus --output source_snapshot.json

    # Collect snapshot for ALL namespaces:
    python environment_compare.py snapshot --environment devops14 --component all --output source_snapshot_all.json

    # Compare two snapshot files (single or all):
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
# Default excluded namespaces for 'all' mode (system/noisy namespaces)
# These are excluded by default but can be overridden via --include-namespaces
# ---------------------------------------------------------------------------
DEFAULT_EXCLUDED_NAMESPACES: Final[set[str]] = {
    "kube-system",
    "kube-public",
    "kube-node-lease",
    "cert-manager",
    "amazon-cloudwatch",
    "aws-load-balancer-controller",
    "external-secrets",
    "default",
    "amazon-guardduty",
    "aws-for-fluent-bit",
    "gatekeeper-system",
    "dynatrace",
    "twistlock",
}

# ---------------------------------------------------------------------------
# Noise control: resource name patterns that should be downgraded to info
# These are typically platform-generated and expected to differ between envs.
# ---------------------------------------------------------------------------
NOISE_RESOURCE_PATTERNS: Final[list[str]] = [
    "sh.helm.release.",
    "dynatrace-bootstrapper-",
    "kube-root-ca.crt",
]


def _is_noisy_resource(resource_name: str) -> bool:
    """Check if a resource name matches a known noisy/platform-generated pattern."""
    for pattern in NOISE_RESOURCE_PATTERNS:
        if pattern in resource_name:
            return True
    return False


# ---------------------------------------------------------------------------
# Component input parsing and validation (Priority 2)
# ---------------------------------------------------------------------------


def parse_component_input(raw_input: str) -> list[str]:
    """Parse component input string into a list of normalized component names.

    Supports:
      - "all" → returns ["all"]
      - "minio" → returns ["minio"]
      - "minio,milvus" → returns ["minio", "milvus"]
      - "minio, milvus, kafka" → returns ["minio", "milvus", "kafka"]
      - Extra commas or spaces are handled gracefully.
    """
    raw = raw_input.strip()
    if not raw:
        return []
    if raw.lower() == "all":
        return ["all"]
    return [item.strip().lower() for item in raw.split(",") if item.strip()]


def validate_selected_components(selected: list[str]) -> tuple[bool, str]:
    """Validate selected component names against known components.

    Returns (is_valid, error_message).
    """
    if not selected:
        return False, "No components specified."
    if selected == ["all"]:
        return True, ""

    valid_names = set(COMPONENT_NAMESPACE_MAP.keys())
    invalid = [c for c in selected if c not in valid_names]
    if invalid:
        valid_list = ", ".join(sorted(valid_names))
        return False, (
            f"Unknown component(s): {', '.join(invalid)}. "
            f"Valid components are: {valid_list}"
        )
    return True, ""


# ---------------------------------------------------------------------------
# Inspection metadata helpers (Priority 1)
# ---------------------------------------------------------------------------

# Map from category names used in diffs to kubectl resource type names
_CATEGORY_TO_KUBECTL_RESOURCE: Final[dict[str, str]] = {
    "Deployment": "deployment",
    "StatefulSet": "statefulset",
    "Pod": "pod",
    "Service": "service",
    "Endpoint": "endpoints",
    "Ingress": "ingress",
    "ConfigMap": "configmap",
    "Secret": "secret",
    "HPA": "hpa",
    "PVC": "pvc",
    "Namespace": "namespace",
}


def build_kubectl_inspection_command(
    resource_type: str,
    resource_name: str,
    namespace: str,
    *,
    key_name: str = "",
) -> str:
    """Build a safe kubectl command to inspect the resource.

    For secrets: only show key names, never values.
    When resource_name is empty (count-level diffs), returns a list command.
    """
    kubectl_resource = _CATEGORY_TO_KUBECTL_RESOURCE.get(resource_type, resource_type.lower())

    if not namespace:
        return ""

    # Fallback: list all resources of that type when no specific name is given
    if not resource_name:
        if kubectl_resource == "namespace":
            return "kubectl get namespaces"
        if kubectl_resource == "secret":
            return f"kubectl get secrets -n {namespace}"
        if kubectl_resource == "pod":
            return f"kubectl get pods -n {namespace} -o wide"
        # Generic list command for deployments, statefulsets, services, etc.
        plural = kubectl_resource + "s" if not kubectl_resource.endswith("s") else kubectl_resource
        return f"kubectl get {plural} -n {namespace}"

    if kubectl_resource == "namespace":
        return f"kubectl get namespace {resource_name} -o yaml"

    if kubectl_resource == "secret":
        # NEVER expose secret values — only show key names
        return (
            f"kubectl get secret {resource_name} -n {namespace} "
            f"-o jsonpath='{{.data}}' | jq 'keys'"
        )

    if kubectl_resource == "pod":
        return f"kubectl get pod {resource_name} -n {namespace} -o wide"

    # Default: get resource as YAML
    return f"kubectl get {kubectl_resource} {resource_name} -n {namespace} -o yaml"


def enrich_difference_with_inspection_metadata(
    diff: dict[str, Any],
    source_environment: str,
    target_environment: str,
) -> dict[str, Any]:
    """Enrich a single diff entry with inspection metadata fields.

    Adds: source_type, resource_type, difference_location, how_to_check_source,
    how_to_check_target, and key_name if applicable.
    """
    category = diff.get("category", "")
    namespace = diff.get("namespace", "")
    resource_name = diff.get("resource_name", "")

    # Detect key_name from message (for ConfigMap/Secret key diffs)
    key_name = ""
    message = diff.get("message", "")
    if category in ("ConfigMap", "Secret") and "keys" in message.lower():
        # key_name remains empty for key-list diffs (multiple keys)
        pass

    # Build location string
    if namespace and resource_name:
        location = f"Kubernetes {category} {resource_name} in namespace {namespace}"
    elif namespace:
        location = f"Kubernetes namespace {namespace}"
    elif resource_name:
        location = f"Kubernetes {category} {resource_name}"
    else:
        location = f"Kubernetes {category}"

    # Build kubectl commands
    how_to_check_source = build_kubectl_inspection_command(
        category, resource_name, namespace, key_name=key_name
    )
    how_to_check_target = build_kubectl_inspection_command(
        category, resource_name, namespace, key_name=key_name
    )

    diff["source_type"] = "Kubernetes"
    diff["resource_type"] = _CATEGORY_TO_KUBECTL_RESOURCE.get(category, category.lower())
    diff["difference_location"] = location
    diff["how_to_check_source"] = how_to_check_source
    diff["how_to_check_target"] = how_to_check_target
    diff["source_environment"] = source_environment
    diff["target_environment"] = target_environment
    if key_name:
        diff["key_name"] = key_name

    return diff


def enrich_all_differences(
    diffs: list[dict[str, Any]],
    source_environment: str,
    target_environment: str,
) -> list[dict[str, Any]]:
    """Enrich all diff entries with inspection metadata."""
    for diff in diffs:
        enrich_difference_with_inspection_metadata(diff, source_environment, target_environment)
    return diffs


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


def discover_namespaces() -> list[str]:
    """Discover all namespaces in the cluster."""
    data = _kubectl_json(["get", "namespaces"])
    if not data or "items" not in data:
        return []
    return sorted([
        item.get("metadata", {}).get("name", "")
        for item in data["items"]
        if item.get("metadata", {}).get("name")
    ])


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


def _diff_entry(
    severity: str,
    category: str,
    message: str,
    source_val: Any = None,
    target_val: Any = None,
    *,
    direction: str = "changed",
    component: str = "",
    namespace: str = "",
    resource_name: str = "",
    source_environment: str = "",
    target_environment: str = "",
) -> dict[str, Any]:
    """Create a single diff entry with full context."""
    entry: dict[str, Any] = {
        "severity": severity,
        "category": category,
        "direction": direction,
        "component": component,
        "namespace": namespace,
        "resource_name": resource_name,
        "source_environment": source_environment,
        "target_environment": target_environment,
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
    src_env: str = "",
    tgt_env: str = "",
    component: str = "",
    namespace: str = "",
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
        # Noise control: downgrade known platform resources
        if _is_noisy_resource(name):
            severity = SEVERITY_INFO
        diffs.append(_diff_entry(
            severity, resource_type,
            f"{resource_type} '{name}' exists in source environment '{src_env}' but missing in target environment '{tgt_env}'",
            direction="source-only",
            component=component,
            namespace=namespace,
            resource_name=name,
            source_environment=src_env,
            target_environment=tgt_env,
        ))

    # Extra in target (exists only in target)
    for name in sorted(target_names - source_names):
        severity = SEVERITY_WARNING
        if _is_noisy_resource(name):
            severity = SEVERITY_INFO
        diffs.append(_diff_entry(
            severity, resource_type,
            f"Target-only difference: {resource_type} '{name}' exists only in target environment '{tgt_env}'",
            direction="target-only",
            component=component,
            namespace=namespace,
            resource_name=name,
            source_environment=src_env,
            target_environment=tgt_env,
        ))

    # Compare common resources
    for name in sorted(source_names & target_names):
        src = source_map[name]
        tgt = target_map[name]
        diffs.extend(_compare_single_resource(
            src, tgt, resource_type, name,
            src_env=src_env, tgt_env=tgt_env, component=component, namespace=namespace,
        ))

    return diffs


def _compare_single_resource(
    src: dict[str, Any], tgt: dict[str, Any], resource_type: str, name: str,
    *, src_env: str = "", tgt_env: str = "", component: str = "", namespace: str = "",
) -> list[dict[str, Any]]:
    """Compare two instances of the same named resource."""
    diffs: list[dict[str, Any]] = []
    ctx = dict(component=component, namespace=namespace, resource_name=name,
               source_environment=src_env, target_environment=tgt_env)

    # Image comparison (deployments, statefulsets)
    # Image tag drift alone is WARNING — only readiness/endpoint issues are CRITICAL
    if "images" in src and "images" in tgt:
        src_images = sorted(src.get("images", []))
        tgt_images = sorted(tgt.get("images", []))
        if src_images != tgt_images:
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' image differs between '{src_env}' and '{tgt_env}'",
                source_val=src_images, target_val=tgt_images,
                direction="mismatch", **ctx,
            ))

    # Replica comparison
    if "replicas" in src and "replicas" in tgt:
        if src.get("replicas") != tgt.get("replicas"):
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' replica count differs between '{src_env}' and '{tgt_env}'",
                source_val=src.get("replicas"), target_val=tgt.get("replicas"),
                direction="mismatch", **ctx,
            ))

    if "ready_replicas" in src and "ready_replicas" in tgt:
        if src.get("ready_replicas") != tgt.get("ready_replicas"):
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' ready replica count differs between '{src_env}' and '{tgt_env}'",
                source_val=src.get("ready_replicas"), target_val=tgt.get("ready_replicas"),
                direction="mismatch", **ctx,
            ))

    # Endpoint comparison
    if "ready_addresses_count" in src and "ready_addresses_count" in tgt:
        src_ready = src.get("ready_addresses_count", 0)
        tgt_ready = tgt.get("ready_addresses_count", 0)
        if src_ready > 0 and tgt_ready == 0:
            diffs.append(_diff_entry(
                SEVERITY_CRITICAL, resource_type,
                f"{resource_type} '{name}' has ready addresses in source '{src_env}' but none in target '{tgt_env}'",
                source_val=src_ready, target_val=tgt_ready,
                direction="mismatch", **ctx,
            ))
        elif src_ready != tgt_ready:
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' ready address count differs between '{src_env}' and '{tgt_env}'",
                source_val=src_ready, target_val=tgt_ready,
                direction="mismatch", **ctx,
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
                f"{resource_type} '{name}' has keys in source '{src_env}' missing from target '{tgt_env}': {sorted(missing_keys)}",
                direction="source-only", **ctx,
            ))
        if extra_keys:
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' has extra keys in target '{tgt_env}': {sorted(extra_keys)}",
                direction="target-only", **ctx,
            ))

    # PVC comparison
    if "phase" in src and "phase" in tgt and resource_type.lower() == "pvc":
        if src.get("phase") == "Bound" and tgt.get("phase") != "Bound":
            diffs.append(_diff_entry(
                SEVERITY_CRITICAL, resource_type,
                f"{resource_type} '{name}' is Bound in source '{src_env}' but '{tgt.get('phase')}' in target '{tgt_env}'",
                direction="mismatch", **ctx,
            ))
        elif src.get("phase") != tgt.get("phase"):
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' phase differs between '{src_env}' and '{tgt_env}'",
                source_val=src.get("phase"), target_val=tgt.get("phase"),
                direction="mismatch", **ctx,
            ))

    # HPA comparison
    if "min_replicas" in src and "min_replicas" in tgt:
        for field in ("min_replicas", "max_replicas", "current_replicas", "desired_replicas"):
            if src.get(field) != tgt.get(field):
                diffs.append(_diff_entry(
                    SEVERITY_WARNING, resource_type,
                    f"{resource_type} '{name}' {field} differs between '{src_env}' and '{tgt_env}'",
                    source_val=src.get(field), target_val=tgt.get(field),
                    direction="mismatch", **ctx,
                ))

    # Ingress comparison
    if "hosts" in src and "hosts" in tgt:
        if sorted(src.get("hosts", [])) != sorted(tgt.get("hosts", [])):
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' hosts differ between '{src_env}' and '{tgt_env}'",
                source_val=src.get("hosts"), target_val=tgt.get("hosts"),
                direction="mismatch", **ctx,
            ))
        if sorted(src.get("paths", [])) != sorted(tgt.get("paths", [])):
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' paths differ between '{src_env}' and '{tgt_env}'",
                source_val=src.get("paths"), target_val=tgt.get("paths"),
                direction="mismatch", **ctx,
            ))

    # Service type/ports comparison
    if "type" in src and "type" in tgt and "ports" in src:
        if src.get("type") != tgt.get("type"):
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' type differs between '{src_env}' and '{tgt_env}'",
                source_val=src.get("type"), target_val=tgt.get("type"),
                direction="mismatch", **ctx,
            ))

    return diffs


def _compare_pods(
    source_pods: list[dict[str, Any]], target_pods: list[dict[str, Any]],
    *, src_env: str = "", tgt_env: str = "", component: str = "", namespace: str = "",
) -> list[dict[str, Any]]:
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
        ctx = dict(component=component, namespace=namespace, resource_name=name,
                   source_environment=src_env, target_environment=tgt_env)

        # Phase difference
        if src["phase"] == "Running" and tgt["phase"] != "Running":
            diffs.append(_diff_entry(
                SEVERITY_CRITICAL, "Pod",
                f"Pod '{name}' is Running in source '{src_env}' but '{tgt['phase']}' in target '{tgt_env}'",
                direction="mismatch", **ctx,
            ))

        # Container restart counts
        for src_c in src.get("containers", []):
            tgt_containers = {c["name"]: c for c in tgt.get("containers", [])}
            tgt_c = tgt_containers.get(src_c["name"])
            if tgt_c and tgt_c.get("restart_count", 0) > src_c.get("restart_count", 0) + 5:
                diffs.append(_diff_entry(
                    SEVERITY_WARNING, "Pod",
                    f"Pod '{name}' container '{src_c['name']}' has higher restart count in target '{tgt_env}'",
                    source_val=src_c.get("restart_count"), target_val=tgt_c.get("restart_count"),
                    direction="mismatch", **ctx,
                ))

            # Waiting/terminated reasons in target
            if tgt_c and (tgt_c.get("waiting_reason") or tgt_c.get("terminated_reason")):
                reason = tgt_c.get("waiting_reason") or tgt_c.get("terminated_reason")
                if not (src_c.get("waiting_reason") or src_c.get("terminated_reason")):
                    diffs.append(_diff_entry(
                        SEVERITY_CRITICAL, "Pod",
                        f"Pod '{name}' container '{src_c['name']}' is unhealthy in target '{tgt_env}': {reason}",
                        direction="mismatch", **ctx,
                    ))

    # Info: pod count difference
    if len(source_pods) != len(target_pods):
        diffs.append(_diff_entry(
            SEVERITY_INFO, "Pod",
            f"Pod count differs between '{src_env}' ({len(source_pods)}) and '{tgt_env}' ({len(target_pods)})",
            direction="changed",
            component=component, namespace=namespace, resource_name="",
            source_environment=src_env, target_environment=tgt_env,
        ))

    return diffs


def compare_snapshots(source: dict[str, Any], target: dict[str, Any]) -> dict[str, Any]:
    """Compare two environment snapshots and produce a structured comparison."""
    diffs: list[dict[str, Any]] = []
    src_k8s = source.get("kubernetes", {})
    tgt_k8s = target.get("kubernetes", {})
    src_env = source.get("run", {}).get("environment", "")
    tgt_env = target.get("run", {}).get("environment", "")
    component = source.get("run", {}).get("component", "")
    ns = source.get("run", {}).get("namespace", "")

    ctx = dict(src_env=src_env, tgt_env=tgt_env, component=component, namespace=ns)

    # Namespace comparison
    src_ns = src_k8s.get("namespace", {})
    tgt_ns = tgt_k8s.get("namespace", {})

    if src_ns.get("exists") and not tgt_ns.get("exists"):
        diffs.append(_diff_entry(
            SEVERITY_CRITICAL, "Namespace",
            f"Namespace '{src_ns.get('name')}' exists in source '{src_env}' but missing in target '{tgt_env}'",
            direction="source-only", component=component, namespace=ns,
            resource_name=src_ns.get("name", ""),
            source_environment=src_env, target_environment=tgt_env,
        ))
    elif not src_ns.get("exists") and tgt_ns.get("exists"):
        diffs.append(_diff_entry(
            SEVERITY_INFO, "Namespace",
            f"Namespace '{tgt_ns.get('name')}' exists in target '{tgt_env}' but missing in source '{src_env}'",
            direction="target-only", component=component, namespace=ns,
            resource_name=tgt_ns.get("name", ""),
            source_environment=src_env, target_environment=tgt_env,
        ))

    # Resource-level comparisons
    diffs.extend(_compare_resource_lists(
        src_k8s.get("deployments", []), tgt_k8s.get("deployments", []),
        "Deployment", critical_if_missing=True, **ctx,
    ))
    diffs.extend(_compare_resource_lists(
        src_k8s.get("statefulsets", []), tgt_k8s.get("statefulsets", []),
        "StatefulSet", critical_if_missing=True, **ctx,
    ))
    diffs.extend(_compare_resource_lists(
        src_k8s.get("services", []), tgt_k8s.get("services", []),
        "Service", critical_if_missing=True, **ctx,
    ))
    diffs.extend(_compare_resource_lists(
        src_k8s.get("endpoints", []), tgt_k8s.get("endpoints", []),
        "Endpoint", critical_if_missing=False, **ctx,
    ))
    diffs.extend(_compare_resource_lists(
        src_k8s.get("ingresses", []), tgt_k8s.get("ingresses", []),
        "Ingress", critical_if_missing=False, **ctx,
    ))
    diffs.extend(_compare_resource_lists(
        src_k8s.get("configmaps", []), tgt_k8s.get("configmaps", []),
        "ConfigMap", critical_if_missing=False, **ctx,
    ))
    diffs.extend(_compare_resource_lists(
        src_k8s.get("secrets", []), tgt_k8s.get("secrets", []),
        "Secret", critical_if_missing=False, **ctx,
    ))
    diffs.extend(_compare_resource_lists(
        src_k8s.get("hpa", []), tgt_k8s.get("hpa", []),
        "HPA", critical_if_missing=False, **ctx,
    ))
    diffs.extend(_compare_resource_lists(
        src_k8s.get("pvc", []), tgt_k8s.get("pvc", []),
        "PVC", critical_if_missing=False, **ctx,
    ))

    # Pod comparison (special handling)
    diffs.extend(_compare_pods(
        src_k8s.get("pods", []), tgt_k8s.get("pods", []),
        src_env=src_env, tgt_env=tgt_env, component=component, namespace=ns,
    ))

    # Enrich all diffs with inspection metadata (Priority 1)
    enrich_all_differences(diffs, src_env, tgt_env)

    # Classify
    critical = [d for d in diffs if d["severity"] == SEVERITY_CRITICAL]
    warnings = [d for d in diffs if d["severity"] == SEVERITY_WARNING]
    info = [d for d in diffs if d["severity"] == SEVERITY_INFO]

    overall_status = "pass"
    if critical:
        overall_status = "critical"
    elif warnings:
        overall_status = "warning"
    elif info:
        overall_status = "info"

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
        lines.append("| # | Resource Type | Namespace | Resource | Location | Message | How to check (target) |")
        lines.append("|---|---|---|---|---|---|---|")
        for i, d in enumerate(critical, 1):
            location = d.get("difference_location", "")
            how_to_check = d.get("how_to_check_target", "").replace("\n", " ")
            lines.append(
                f"| {i} | {d['category']} | {d.get('namespace', '')} | {d.get('resource_name', '')} "
                f"| {location} | {d['message'][:120]} | `{how_to_check}` |"
            )
    else:
        lines.append("- None")
    lines.append("")

    # Warnings
    warnings = comparison.get("warnings", [])
    lines.append("## Warnings")
    lines.append("")
    if warnings:
        lines.append("| # | Resource Type | Namespace | Resource | Location | Message | Source Value | Target Value | How to check (target) |")
        lines.append("|---|---|---|---|---|---|---|---|---|")
        for i, d in enumerate(warnings, 1):
            location = d.get("difference_location", "")
            how_to_check = d.get("how_to_check_target", "").replace("\n", " ")
            src_val = str(d.get("source_value", ""))[:60]
            tgt_val = str(d.get("target_value", ""))[:60]
            lines.append(
                f"| {i} | {d['category']} | {d.get('namespace', '')} | {d.get('resource_name', '')} "
                f"| {location} | {d['message'][:120]} | {src_val} | {tgt_val} | `{how_to_check}` |"
            )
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


def generate_step_summary(comparison: dict[str, Any], scope_label: str = "") -> str:
    """Generate a concise GitHub Step Summary (Priority 3).

    Shows high-level overview + top differences table, not a raw dump.
    """
    lines: list[str] = []
    src_env = comparison.get("source_environment", "")
    tgt_env = comparison.get("target_environment", "")
    component = comparison.get("component", "")
    status = comparison.get("status", "pass").upper()
    summary = comparison.get("summary", {})

    scope = scope_label or component

    lines.append("# Environment Comparison")
    lines.append("")
    lines.append("| Field | Value |")
    lines.append("|-------|-------|")
    lines.append(f"| Source environment | **{src_env}** |")
    lines.append(f"| Target environment | **{tgt_env}** |")
    lines.append(f"| Scope | **{scope}** |")
    lines.append(f"| Overall status | **{status}** |")
    lines.append(f"| Critical differences | {summary.get('critical_count', 0)} |")
    lines.append(f"| Warnings | {summary.get('warning_count', 0)} |")
    lines.append(f"| Info | {summary.get('info_count', 0)} |")
    lines.append("")

    # Top differences table (up to 10 critical + 10 warnings)
    critical = comparison.get("critical", [])
    warnings = comparison.get("warnings", [])
    top_diffs = critical[:10] + warnings[:10]

    if top_diffs:
        lines.append("## Top Differences")
        lines.append("")
        lines.append("| Severity | Resource Type | Namespace | Resource | Difference | How to check |")
        lines.append("|---|---|---|---|---|---|")
        for d in top_diffs:
            how_to_check = d.get("how_to_check_target", "").replace("\n", " ")
            # Shorten command for summary display
            if len(how_to_check) > 80:
                how_to_check = how_to_check[:77] + "..."
            lines.append(
                f"| {d['severity'].upper()} | {d.get('category', '')} "
                f"| {d.get('namespace', '')} | {d.get('resource_name', '')} "
                f"| {d.get('message', '')[:80]} | `{how_to_check}` |"
            )
        remaining_critical = len(critical) - 10 if len(critical) > 10 else 0
        remaining_warnings = len(warnings) - 10 if len(warnings) > 10 else 0
        if remaining_critical > 0 or remaining_warnings > 0:
            lines.append("")
            lines.append(f"> **Note:** {remaining_critical} additional critical and {remaining_warnings} additional warnings omitted from summary.")
    else:
        lines.append("## Differences")
        lines.append("")
        lines.append("No critical or warning differences detected.")
    lines.append("")

    lines.append("> Full technical details are available in the artifacts: source snapshot, target snapshot, comparison JSON, and Markdown report.")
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


def resolve_namespaces_for_all(
    include_namespaces: str | None = None,
    exclude_namespaces: str | None = None,
) -> list[str]:
    """Discover and filter namespaces for 'all' mode.

    - If include_namespaces is provided, use only those.
    - Otherwise, discover all namespaces and exclude system/noisy ones.
    - Additional exclusions can be appended via exclude_namespaces.
    """
    if include_namespaces:
        # User-specified allowlist
        return sorted([ns.strip() for ns in include_namespaces.split(",") if ns.strip()])

    # Discover from cluster
    all_ns = discover_namespaces()
    if not all_ns:
        print("WARNING: Could not discover namespaces from cluster.")
        return []

    # Build exclusion set
    exclusions = set(DEFAULT_EXCLUDED_NAMESPACES)
    if exclude_namespaces:
        for ns in exclude_namespaces.split(","):
            ns = ns.strip()
            if ns:
                exclusions.add(ns)

    filtered = sorted([ns for ns in all_ns if ns not in exclusions])
    return filtered


def cmd_snapshot(args: argparse.Namespace) -> int:
    """Handle the 'snapshot' subcommand."""
    # Parse component input (supports comma-separated)
    selected = parse_component_input(args.component)

    if not selected:
        print("❌ No component specified.")
        return 1

    if selected == ["all"]:
        return cmd_snapshot_all(args)

    # Multiple components: use multi-component snapshot (similar to 'all' mode)
    if len(selected) > 1:
        is_valid, error_msg = validate_selected_components(selected)
        if not is_valid:
            print(f"❌ {error_msg}")
            return 1
        return cmd_snapshot_selected(args, selected)

    # Single component
    component = selected[0]
    is_valid, error_msg = validate_selected_components([component])
    if not is_valid:
        print(f"❌ {error_msg}")
        return 1

    namespace = resolve_namespace(component, args.namespace)
    print(f"Collecting snapshot for environment={args.environment}, component={component}, namespace={namespace}")

    snapshot = collect_snapshot(
        environment=args.environment,
        component=component,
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


def cmd_snapshot_all(args: argparse.Namespace) -> int:
    """Handle snapshot for component='all' — collect all relevant namespaces."""
    namespaces = resolve_namespaces_for_all(
        include_namespaces=getattr(args, "include_namespaces", None),
        exclude_namespaces=getattr(args, "exclude_namespaces", None),
    )

    print(f"Collecting ALL snapshots for environment={args.environment}")
    print(f"  Namespaces to collect: {len(namespaces)}")
    if namespaces:
        print(f"  Namespaces: {', '.join(namespaces)}")

    all_snapshots: dict[str, Any] = {
        "run": {
            "environment": args.environment,
            "cloud": "aws",
            "component": "all",
            "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        },
        "namespaces_collected": [],
        "components": [],
    }

    for ns in namespaces:
        print(f"  Collecting: {ns} ...", end=" ", flush=True)
        try:
            snapshot = collect_snapshot(
                environment=args.environment,
                component=ns,
                namespace=ns,
                include_secrets=args.include_secrets_metadata,
                include_configmaps=args.include_configmaps_metadata,
            )
            all_snapshots["components"].append(snapshot)
            all_snapshots["namespaces_collected"].append(ns)
            ns_exists = snapshot["kubernetes"]["namespace"]["exists"]
            if ns_exists:
                pod_count = len(snapshot["kubernetes"]["pods"])
                print(f"OK ({pod_count} pods)")
            else:
                print("namespace not found")
        except Exception as e:
            print(f"ERROR: {e}")
            # Continue with other namespaces
            all_snapshots["components"].append({
                "run": {
                    "environment": args.environment,
                    "cloud": "aws",
                    "component": ns,
                    "namespace": ns,
                    "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                },
                "kubernetes": {"namespace": {"name": ns, "exists": False, "labels": {}},
                               "deployments": [], "statefulsets": [], "pods": [],
                               "services": [], "endpoints": [], "ingresses": [],
                               "configmaps": [], "secrets": [], "hpa": [], "pvc": []},
                "summary": {"status": "error", "critical_count": 0, "warning_count": 0, "info_count": 0},
                "error": str(e),
            })

    with open(args.output, "w", encoding="utf-8") as f:
        json.dump(all_snapshots, f, indent=2, default=str)

    print(f"\nAll snapshots saved to {args.output}")
    print(f"  Total namespaces collected: {len(all_snapshots['namespaces_collected'])}")
    return 0


def cmd_snapshot_selected(args: argparse.Namespace, selected_components: list[str]) -> int:
    """Handle snapshot for comma-separated selected components (Priority 2).

    Produces the same aggregate format as 'all' mode but limited to selected components.
    """
    scope_label = ", ".join(selected_components)
    print(f"Collecting selected components for environment={args.environment}")
    print(f"  Components: {scope_label}")

    all_snapshots: dict[str, Any] = {
        "run": {
            "environment": args.environment,
            "cloud": "aws",
            "component": scope_label,
            "selected_components": selected_components,
            "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        },
        "namespaces_collected": [],
        "components": [],
    }

    for component in selected_components:
        namespace = resolve_namespace(component)
        print(f"  Collecting: {component} (namespace: {namespace}) ...", end=" ", flush=True)
        try:
            snapshot = collect_snapshot(
                environment=args.environment,
                component=component,
                namespace=namespace,
                include_secrets=args.include_secrets_metadata,
                include_configmaps=args.include_configmaps_metadata,
            )
            all_snapshots["components"].append(snapshot)
            all_snapshots["namespaces_collected"].append(namespace)
            ns_exists = snapshot["kubernetes"]["namespace"]["exists"]
            if ns_exists:
                pod_count = len(snapshot["kubernetes"]["pods"])
                print(f"OK ({pod_count} pods)")
            else:
                print("namespace not found")
        except Exception as e:
            print(f"ERROR: {e}")
            all_snapshots["components"].append({
                "run": {
                    "environment": args.environment,
                    "cloud": "aws",
                    "component": component,
                    "namespace": namespace,
                    "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                },
                "kubernetes": {"namespace": {"name": namespace, "exists": False, "labels": {}},
                               "deployments": [], "statefulsets": [], "pods": [],
                               "services": [], "endpoints": [], "ingresses": [],
                               "configmaps": [], "secrets": [], "hpa": [], "pvc": []},
                "summary": {"status": "error", "critical_count": 0, "warning_count": 0, "info_count": 0},
                "error": str(e),
            })

    with open(args.output, "w", encoding="utf-8") as f:
        json.dump(all_snapshots, f, indent=2, default=str)

    print(f"\nSelected component snapshots saved to {args.output}")
    print(f"  Total namespaces collected: {len(all_snapshots['namespaces_collected'])}")
    return 0


def cmd_compare(args: argparse.Namespace) -> int:
    """Handle the 'compare' subcommand."""
    with open(args.source, "r", encoding="utf-8") as f:
        source = json.load(f)
    with open(args.target, "r", encoding="utf-8") as f:
        target = json.load(f)

    # Detect 'all' mode: if source has 'components' key, it's an aggregate snapshot
    is_all_mode = "components" in source and "components" in target

    if is_all_mode:
        return cmd_compare_all(args, source, target)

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


# ---------------------------------------------------------------------------
# Summary helpers
# ---------------------------------------------------------------------------


def _summarize_main_issue(comparison: dict[str, Any]) -> str:
    """Return a short human-readable label for the most significant issue.

    Scans all critical and warning items to find the highest-priority label.
    Priority order (highest first):
      1. Target endpoints empty (critical)
      2. Target pods not ready / unhealthy (critical)
      3. Missing target resources (critical)
      4. PVC not bound in target (critical)
      5. Image tag differs (warning)
      6. Replica count differs (warning)
      7. Target-only resources (warning)
      8. ConfigMap/Secret differs (warning)
    """
    critical_items = comparison.get("critical", [])
    warning_items = comparison.get("warnings", [])
    info_items = comparison.get("info", [])

    if not critical_items and not warning_items:
        if info_items:
            return "Informational metadata differences only"
        return "No meaningful differences"

    # Scan critical items for highest priority match
    for item in critical_items:
        msg = item.get("message", "").lower()
        if ("ready addresses" in msg and "none in target" in msg) or \
           ("endpoint" in msg and ("empty" in msg or "none" in msg or "0" in msg)):
            return "Target endpoints empty"

    for item in critical_items:
        msg = item.get("message", "").lower()
        if "running in source" in msg or "pending" in msg or \
           "unhealthy" in msg or "waiting" in msg or "failed" in msg:
            return "Target pods not ready"

    for item in critical_items:
        msg = item.get("message", "").lower()
        if "missing in target" in msg or "but missing" in msg:
            return "Missing target resources"

    for item in critical_items:
        msg = item.get("message", "").lower()
        if "bound" in msg and "pvc" in msg.lower():
            return "PVC not bound in target"

    # If there are critical items that didn't match known patterns
    if critical_items:
        return "Critical differences detected"

    # Scan warning items
    for item in warning_items:
        msg = item.get("message", "").lower()
        if "image differs" in msg:
            return "Image tag differs"

    for item in warning_items:
        msg = item.get("message", "").lower()
        if "replica" in msg:
            return "Replica count differs"

    for item in warning_items:
        msg = item.get("message", "").lower()
        if "target-only" in msg or "only in target" in msg:
            return "Target-only resources"

    for item in warning_items:
        msg = item.get("message", "").lower()
        if "configmap" in msg or "secret" in msg or "keys" in msg:
            return "ConfigMap/Secret differs"

    # Fallback for unrecognized warnings
    return "Differences detected"


def cmd_compare_all(args: argparse.Namespace, source: dict[str, Any], target: dict[str, Any]) -> int:
    """Handle comparison for 'all' mode — compare each namespace independently."""
    src_env = source.get("run", {}).get("environment", "")
    tgt_env = target.get("run", {}).get("environment", "")

    print(f"Comparing ALL: {src_env} vs {tgt_env}")

    src_components = {c["run"]["namespace"]: c for c in source.get("components", [])}
    tgt_components = {c["run"]["namespace"]: c for c in target.get("components", [])}

    # Merge namespace lists
    all_namespaces = sorted(set(list(src_components.keys()) + list(tgt_components.keys())))
    print(f"  Total namespaces to compare: {len(all_namespaces)}")

    component_results: list[dict[str, Any]] = []
    total_critical = 0
    total_warnings = 0
    total_info = 0

    for ns in all_namespaces:
        src_snap = src_components.get(ns)
        tgt_snap = tgt_components.get(ns)

        if src_snap and tgt_snap:
            # Both exist: compare
            comparison = compare_snapshots(src_snap, tgt_snap)
        elif src_snap and not tgt_snap:
            # Source-only namespace
            critical_diffs = [_diff_entry(
                SEVERITY_CRITICAL, "Namespace",
                f"Namespace '{ns}' collected in source '{src_env}' but not collected in target '{tgt_env}'",
                direction="source-only", component=ns, namespace=ns, resource_name=ns,
                source_environment=src_env, target_environment=tgt_env,
            )] if src_snap.get("kubernetes", {}).get("namespace", {}).get("exists") else []
            enrich_all_differences(critical_diffs, src_env, tgt_env)
            comparison = {
                "source_environment": src_env,
                "target_environment": tgt_env,
                "component": ns,
                "namespace": ns,
                "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                "status": "critical" if critical_diffs else "info",
                "critical": critical_diffs,
                "warnings": [],
                "info": [],
                "summary": {"critical_count": len(critical_diffs),
                            "warning_count": 0, "info_count": 0},
            }
        else:
            # Target-only namespace
            info_diffs = [_diff_entry(
                SEVERITY_INFO, "Namespace",
                f"Namespace '{ns}' collected in target '{tgt_env}' but not collected in source '{src_env}'",
                direction="target-only", component=ns, namespace=ns, resource_name=ns,
                source_environment=src_env, target_environment=tgt_env,
            )]
            enrich_all_differences(info_diffs, src_env, tgt_env)
            comparison = {
                "source_environment": src_env,
                "target_environment": tgt_env,
                "component": ns,
                "namespace": ns,
                "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                "status": "info",
                "critical": [],
                "warnings": [],
                "info": info_diffs,
                "summary": {"critical_count": 0, "warning_count": 0, "info_count": len(info_diffs)},
            }

        crit_count = comparison["summary"]["critical_count"]
        warn_count = comparison["summary"]["warning_count"]
        info_count = comparison["summary"]["info_count"]
        total_critical += crit_count
        total_warnings += warn_count
        total_info += info_count

        # Determine main issue for the component (short human-readable label)
        main_issue = _summarize_main_issue(comparison)

        component_results.append({
            "name": ns,
            "namespace": ns,
            "status": comparison["status"],
            "critical_count": crit_count,
            "warning_count": warn_count,
            "info_count": info_count,
            "critical": comparison.get("critical", []),
            "warnings": comparison.get("warnings", []),
            "info": comparison.get("info", []),
            "main_issue": main_issue,
        })

    # Sort: critical first, then warning, then info, then pass
    status_order = {"critical": 0, "warning": 1, "info": 2, "pass": 3}
    component_results.sort(key=lambda c: (status_order.get(c["status"], 9), c["name"]))

    # Compute aggregate status
    components_with_critical = sum(1 for c in component_results if c["critical_count"] > 0)
    components_with_warnings = sum(1 for c in component_results if c["warning_count"] > 0 and c["critical_count"] == 0)
    components_info_only = sum(1 for c in component_results if c["critical_count"] == 0 and c["warning_count"] == 0 and c["info_count"] > 0)
    components_passed = sum(1 for c in component_results if c["critical_count"] == 0 and c["warning_count"] == 0 and c["info_count"] == 0)

    overall_status = "pass"
    if total_critical > 0:
        overall_status = "critical"
    elif total_warnings > 0:
        overall_status = "warning"

    aggregate = {
        "source_environment": src_env,
        "target_environment": tgt_env,
        "scope": "all",
        "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "status": overall_status,
        "summary": {
            "components_compared": len(component_results),
            "components_passed": components_passed,
            "components_info_only": components_info_only,
            "components_with_critical": components_with_critical,
            "components_with_warnings": components_with_warnings,
            "critical_count": total_critical,
            "warning_count": total_warnings,
            "info_count": total_info,
        },
        "components": component_results,
    }

    # Determine scope label from source snapshot metadata
    selected_components = source.get("run", {}).get("selected_components", [])
    if selected_components:
        scope_label = ", ".join(selected_components)
        aggregate["scope"] = scope_label
    else:
        scope_label = "all components"

    # Write comparison JSON
    with open(args.output_json, "w", encoding="utf-8") as f:
        json.dump(aggregate, f, indent=2, default=str)
    print(f"Aggregate comparison JSON saved to {args.output_json}")

    # Write comparison markdown
    md_report = generate_all_markdown_report(aggregate, scope_label=scope_label)
    with open(args.output_md, "w", encoding="utf-8") as f:
        f.write(md_report)
    print(f"Aggregate comparison markdown saved to {args.output_md}")

    # Write step summary
    if args.step_summary:
        summary = generate_all_step_summary(aggregate, scope_label=scope_label)
        with open(args.step_summary, "a", encoding="utf-8") as f:
            f.write(summary)
        print(f"Step summary appended to {args.step_summary}")

    # Print summary
    print(f"\nResult: {overall_status.upper()}")
    print(f"  Components compared: {len(component_results)}")
    print(f"  Components with critical: {components_with_critical}")
    print(f"  Components with warnings: {components_with_warnings}")
    print(f"  Components with info-only differences: {components_info_only}")
    print(f"  Components with no differences: {components_passed}")
    print(f"  Total critical: {total_critical}")
    print(f"  Total warnings: {total_warnings}")
    print(f"  Total info: {total_info}")

    if args.fail_on_critical and total_critical > 0:
        print("\n❌ Critical differences found and --fail-on-critical is set. Exiting with error.")
        return 1

    return 0


# ---------------------------------------------------------------------------
# Aggregate report generation (all mode)
# ---------------------------------------------------------------------------


def generate_all_markdown_report(aggregate: dict[str, Any], scope_label: str = "") -> str:
    """Generate aggregate markdown report for 'all' / multi-component mode."""
    lines: list[str] = []
    src_env = aggregate["source_environment"]
    tgt_env = aggregate["target_environment"]
    status = aggregate["status"].upper()
    summary = aggregate["summary"]
    components = aggregate["components"]

    scope = scope_label or aggregate.get("scope", "all components")

    lines.append("# Environment Comparison Report (All Components)")
    lines.append("")
    lines.append("## Overview")
    lines.append("")
    lines.append("| Field | Value |")
    lines.append("|-------|-------|")
    lines.append(f"| Source | **{src_env}** |")
    lines.append(f"| Target | **{tgt_env}** |")
    lines.append(f"| Scope | {scope} |")
    lines.append(f"| Status | **{status}** |")
    lines.append(f"| Components compared | {summary['components_compared']} |")
    lines.append(f"| Components with critical differences | {summary['components_with_critical']} |")
    lines.append(f"| Components with warnings | {summary['components_with_warnings']} |")
    lines.append(f"| Components with info-only differences | {summary.get('components_info_only', 0)} |")
    lines.append(f"| Components with no differences | {summary['components_passed']} |")
    lines.append("")

    # Component summary table
    lines.append("## Component Summary")
    lines.append("")
    lines.append("| Component / Namespace | Status | Critical | Warnings | Info | Main issue |")
    lines.append("|---|---:|---:|---:|---:|---|")
    for comp in components:
        comp_status = comp["status"].upper()
        lines.append(
            f"| {comp['name']} | {comp_status} | {comp['critical_count']} "
            f"| {comp['warning_count']} | {comp['info_count']} | {comp.get('main_issue', '')} |"
        )
    lines.append("")

    # Top critical differences
    all_critical = []
    for comp in components:
        for d in comp.get("critical", []):
            all_critical.append({**d, "_component": comp["name"]})

    lines.append("## Top Critical Differences")
    lines.append("")
    if all_critical:
        lines.append("| Component | Category | Namespace | Resource | Details | How to check (target) |")
        lines.append("|---|---|---|---|---|---|")
        for d in all_critical[:20]:
            how_to_check = d.get("how_to_check_target", "").replace("\n", " ")
            lines.append(
                f"| {d.get('_component', '')} | {d.get('category', '')} "
                f"| {d.get('namespace', '')} | {d.get('resource_name', '')} "
                f"| {d.get('message', '')[:100]} | `{how_to_check}` |"
            )
        if len(all_critical) > 20:
            lines.append(f"| ... | | | | {len(all_critical) - 20} more critical differences | |")
    else:
        lines.append("- None")
    lines.append("")

    # Top warnings
    all_warnings = []
    for comp in components:
        for d in comp.get("warnings", []):
            all_warnings.append({**d, "_component": comp["name"]})

    lines.append("## Top Warnings")
    lines.append("")
    if all_warnings:
        lines.append("| Component | Category | Namespace | Resource | Details | How to check (target) |")
        lines.append("|---|---|---|---|---|---|")
        for d in all_warnings[:20]:
            how_to_check = d.get("how_to_check_target", "").replace("\n", " ")
            lines.append(
                f"| {d.get('_component', '')} | {d.get('category', '')} "
                f"| {d.get('namespace', '')} | {d.get('resource_name', '')} "
                f"| {d.get('message', '')[:100]} | `{how_to_check}` |"
            )
        if len(all_warnings) > 20:
            lines.append(f"| ... | | | | {len(all_warnings) - 20} more warnings | |")
    else:
        lines.append("- None")
    lines.append("")

    # Informational summary
    total_info = sum(comp["info_count"] for comp in components)
    lines.append("## Informational Differences")
    lines.append("")
    if total_info > 0:
        lines.append(f"Total informational differences: {total_info}")
        lines.append("")
        for comp in components:
            if comp["info_count"] > 0:
                lines.append(f"- **{comp['name']}**: {comp['info_count']} info differences")
    else:
        lines.append("- None")
    lines.append("")

    # Suggested next checks
    lines.append("## Suggested Next Checks")
    lines.append("")
    if all_critical:
        lines.append("- Investigate critical differences immediately")
        lines.append("- Focus on components with missing endpoints or failing pods")
        lines.append("- Verify Helm/ArgoCD sync status in the target environment")
    if all_warnings:
        lines.append("- Review image tag differences — may indicate pending deployments")
        lines.append("- Check replica count differences for scaling issues")
    if not all_critical and not all_warnings:
        lines.append("- Environments appear consistent across all components")
        lines.append("- If issues persist, check application-level logs")
    lines.append("")

    # Artifacts
    lines.append("## Artifacts")
    lines.append("")
    lines.append("- source_snapshot_all.json")
    lines.append("- target_snapshot_all.json")
    lines.append("- comparison_all.json")
    lines.append("- comparison_all.md")
    lines.append("")

    return "\n".join(lines)


def generate_all_step_summary(aggregate: dict[str, Any], scope_label: str = "") -> str:
    """Generate GitHub Step Summary for 'all' / multi-component mode (Priority 3).

    High-level overview with component table and top differences only.
    """
    lines: list[str] = []
    src_env = aggregate["source_environment"]
    tgt_env = aggregate["target_environment"]
    status = aggregate["status"].upper()
    summary = aggregate["summary"]
    components = aggregate["components"]

    scope = scope_label or "all components"

    # Header
    lines.append("# Environment Comparison")
    lines.append("")
    lines.append("| Field | Value |")
    lines.append("|-------|-------|")
    lines.append(f"| Source environment | **{src_env}** |")
    lines.append(f"| Target environment | **{tgt_env}** |")
    lines.append(f"| Scope | **{scope}** |")
    lines.append(f"| Overall status | **{status}** |")
    lines.append(f"| Components compared | {summary['components_compared']} |")
    lines.append(f"| Critical differences | {summary['critical_count']} |")
    lines.append(f"| Warnings | {summary['warning_count']} |")
    lines.append(f"| Info | {summary['info_count']} |")
    lines.append(f"| Components with no differences | {summary['components_passed']} |")
    lines.append("")

    # Component overview table
    lines.append("## Component Overview")
    lines.append("")
    lines.append("| Component | Status | Critical | Warnings | Info | Main issue |")
    lines.append("|---|---|---:|---:|---:|---|")
    for comp in components:
        comp_status = comp["status"].upper()
        lines.append(
            f"| {comp['name']} | {comp_status} | {comp['critical_count']} "
            f"| {comp['warning_count']} | {comp['info_count']} | {comp.get('main_issue', '')} |"
        )
    lines.append("")

    # Top differences table (10 critical + 10 warnings max)
    all_critical = []
    for comp in components:
        for d in comp.get("critical", []):
            all_critical.append({**d, "_component": comp["name"]})
    all_warnings = []
    for comp in components:
        for d in comp.get("warnings", []):
            all_warnings.append({**d, "_component": comp["name"]})

    top_diffs = all_critical[:10] + all_warnings[:10]

    if top_diffs:
        lines.append("## Top Differences")
        lines.append("")
        lines.append("| Severity | Component | Resource Type | Namespace | Resource | Difference | How to check |")
        lines.append("|---|---|---|---|---|---|---|")
        for d in top_diffs:
            how_to_check = d.get("how_to_check_target", "").replace("\n", " ")
            if len(how_to_check) > 80:
                how_to_check = how_to_check[:77] + "..."
            lines.append(
                f"| {d['severity'].upper()} | {d.get('_component', '')} | {d.get('category', '')} "
                f"| {d.get('namespace', '')} | {d.get('resource_name', '')} "
                f"| {d.get('message', '')[:80]} | `{how_to_check}` |"
            )
        remaining_critical = max(0, len(all_critical) - 10)
        remaining_warnings = max(0, len(all_warnings) - 10)
        if remaining_critical > 0 or remaining_warnings > 0:
            lines.append("")
            lines.append(f"> **Note:** {remaining_critical} additional critical and {remaining_warnings} additional warnings omitted from summary.")
    else:
        lines.append("## Differences")
        lines.append("")
        lines.append("No critical or warning differences detected.")
    lines.append("")

    lines.append("> Full technical details are available in the artifacts: source snapshot, target snapshot, comparison JSON, and Markdown report.")
    lines.append("")

    return "\n".join(lines)


def main() -> int:
    """Main entry point."""
    parser = argparse.ArgumentParser(
        description="Environment Comparison — Kubernetes snapshot and diff tool"
    )
    subparsers = parser.add_subparsers(dest="command", required=True)

    # Snapshot subcommand
    snap_parser = subparsers.add_parser("snapshot", help="Collect a Kubernetes snapshot for one environment")
    snap_parser.add_argument("--environment", required=True, help="Environment name (e.g., devops14)")
    snap_parser.add_argument("--component", required=True, help="Component name (e.g., milvus) or 'all'")
    snap_parser.add_argument("--namespace", default=None, help="Override namespace (default: derived from component)")
    snap_parser.add_argument("--output", required=True, help="Output JSON file path")
    snap_parser.add_argument("--include-secrets-metadata", action="store_true", default=True, dest="include_secrets_metadata")
    snap_parser.add_argument("--no-secrets-metadata", action="store_false", dest="include_secrets_metadata")
    snap_parser.add_argument("--include-configmaps-metadata", action="store_true", default=True, dest="include_configmaps_metadata")
    snap_parser.add_argument("--no-configmaps-metadata", action="store_false", dest="include_configmaps_metadata")
    snap_parser.add_argument("--include-namespaces", default=None, help="Comma-separated allowlist of namespaces (for component=all)")
    snap_parser.add_argument("--exclude-namespaces", default=None, help="Comma-separated additional exclusions (for component=all)")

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
