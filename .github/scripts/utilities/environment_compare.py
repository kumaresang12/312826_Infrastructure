"""Environment Comparison â€” Kubernetes runtime/configuration snapshot and diff.

Collects structured JSON snapshots from two environments and produces
a comparison report highlighting critical, warning, and informational differences.

Supports single-component mode and 'all' mode (multi-namespace aggregation).

Architecture:
    1. Extract configuration snapshots with metadata-only Secret handling.
    2. Load schema registry (.github/config-schemas/*.schema.yaml).
    3. Run the comparison engine (schema-driven compare modes).
    4. Produce structured findings.
    5. Generate reports and artifacts.

Scope:
    Kubernetes runtime comparison only â€” NOT Terraform/infrastructure output
    comparison. This tool compares live Kubernetes resources (Deployments,
    StatefulSets, ConfigMaps, Secrets, Services, Ingresses, Pods, HPAs, PVCs).

Statuses (finding output):
    - critical: Required resource/key missing or value differs in a critical way.
    - warning: Supplementary difference that may be intentional per environment.
    - info: Informational difference (e.g. pod names, image tags).
    - pass: A comparison check where source and target match (no difference).

Schema Registry:
    Per-component schema files under .github/config-schemas/<component>.schema.yaml
    define severity, compare_mode, and validation rules for each setting key.

    Schema severity â†’ finding status mapping:
      - schema severity: critical â†’ finding status: critical
      - schema severity: warning â†’ finding status: warning
      - schema severity: info â†’ finding status: info
      - schema severity: ignore -> finding skipped by schema

    Compare modes: exact, template, pattern, policy, ignore.

    Fallback for keys not in schema:
      severity: warning, compare_mode: exact, required: false, review_needed: true

Secret Handling:
    - Secret values are NEVER decoded, printed, stored, or exported.
    - Secrets are compared only by resource presence, name, type, and key names.
    - Sensitive ConfigMap keys are redacted without hashes or derived metadata.
    - Policy compare_mode is reserved for safe, non-secret structural values.

Usage:
    # Collect snapshot:
    python environment_compare.py snapshot --environment devops14 --component keycloak --output source.json

    # Compare with schema:
    python environment_compare.py compare --source source.json --target target.json \\
        --output-json comparison.json --output-md comparison.md --schema-dir .github/config-schemas

    # Generate schema template:
    python environment_compare.py generate-schema-template --component keycloak \\
        --snapshots source.json target.json --output .github/config-schemas/keycloak.schema.generated.yaml

    # Generate schema bootstrap:
    python environment_compare.py generate-schema-bootstrap --component keycloak \\
        --snapshots source.json target.json --output artifacts/keycloak_schema_bootstrap.json

Backward Compatibility:
    - --rules-file still works (loaded as flat comparison rules, applied after schema).
    - All existing CLI commands and workflow inputs are preserved.
    - Existing snapshot format is consumed without modification.
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import io
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from datetime import datetime, timezone
from enum import IntEnum
from typing import Any, Final

# ---------------------------------------------------------------------------
# Constants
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
}

# A logical component may span multiple application namespaces while still
# using the generic per-namespace collector and aggregate comparator.
COMPONENT_MULTI_NAMESPACE_MAP: Final[dict[str, list[str]]] = {
    "secgov": [
        "audit",
        "audit-events",
        "audit-domain-event-router",
        "decision-audit-events",
    ],
}

ENVIRONMENT_COMPONENT_PROFILES_PATH: Final[Path] = (
    Path(__file__).resolve().parents[2] / "config-schemas" / "environment-component-profiles.yaml"
)

DEFAULT_EXCLUDED_NAMESPACES: Final[set[str]] = {
    "kube-system", "kube-public", "kube-node-lease", "cert-manager",
    "amazon-cloudwatch", "aws-load-balancer-controller", "external-secrets",
    "default", "amazon-guardduty", "aws-for-fluent-bit",
    "gatekeeper-system", "dynatrace", "twistlock",
}

NOISE_RESOURCE_PATTERNS: Final[list[str]] = [
    "sh.helm.release.", "dynatrace-bootstrapper-", "kube-root-ca.crt",
]

# Severity/status constants
SEVERITY_CRITICAL = "critical"
SEVERITY_WARNING = "warning"
SEVERITY_INFO = "info"
SEVERITY_IGNORE = "ignore"
STATUS_PASS = "pass"


class SeverityRank(IntEnum):
    """Internal severity order used for comparisons; reports still use labels."""

    IGNORE = 0
    INFO = 1
    WARNING = 2
    CRITICAL = 3


_SEVERITY_TO_RANK: Final[dict[str, SeverityRank]] = {
    SEVERITY_IGNORE: SeverityRank.IGNORE,
    SEVERITY_INFO: SeverityRank.INFO,
    SEVERITY_WARNING: SeverityRank.WARNING,
    SEVERITY_CRITICAL: SeverityRank.CRITICAL,
}

_RANK_TO_SEVERITY: Final[dict[SeverityRank, str]] = {
    SeverityRank.IGNORE: SEVERITY_IGNORE,
    SeverityRank.INFO: SEVERITY_INFO,
    SeverityRank.WARNING: SEVERITY_WARNING,
    SeverityRank.CRITICAL: SEVERITY_CRITICAL,
}


def _severity_rank(severity: Any) -> SeverityRank:
    return _SEVERITY_TO_RANK.get(str(severity or "").strip().lower(), SeverityRank.WARNING)


def _severity_label(rank: SeverityRank) -> str:
    return _RANK_TO_SEVERITY.get(rank, SEVERITY_WARNING)


def _missing_required_severity(schema_severity: Any) -> str:
    """Missing required items are at least warning, or higher by schema severity."""
    return _severity_label(max(SeverityRank.WARNING, _severity_rank(schema_severity)))

USER_STATUS_ORDER: Final[list[str]] = [
    SEVERITY_CRITICAL,
    SEVERITY_WARNING,
    SEVERITY_INFO,
    "ignored",
    STATUS_PASS,
]

USER_DIFF_TYPE_ORDER: Final[list[str]] = [
    "environment_mismatch",
    "schema_mismatch",
    "missing_required",
    "source_only",
    "target_only",
]

# Difference area constants
AREA_KUBERNETES_WORKLOAD = "kubernetes_workload"
AREA_CONFIGMAP_KEYS = "configmap_keys"
AREA_CONFIGMAP_VALUES = "configmap_values"
AREA_SECRET_KEYS = "secret_keys"
AREA_SERVICE = "service"
AREA_ENDPOINT = "endpoint"
AREA_INGRESS = "ingress"
AREA_METADATA = "metadata"

_CATEGORY_TO_AREA: Final[dict[str, str]] = {
    "Deployment": AREA_KUBERNETES_WORKLOAD,
    "StatefulSet": AREA_KUBERNETES_WORKLOAD,
    "Pod": AREA_KUBERNETES_WORKLOAD,
    "Service": AREA_SERVICE,
    "Endpoint": AREA_ENDPOINT,
    "Ingress": AREA_INGRESS,
    "ConfigMap": AREA_CONFIGMAP_KEYS,
    "Secret": AREA_SECRET_KEYS,
    "HPA": AREA_KUBERNETES_WORKLOAD,
    "PVC": AREA_KUBERNETES_WORKLOAD,
    "ServiceAccount": AREA_METADATA,
    "Namespace": AREA_METADATA,
}

_CATEGORY_TO_KUBECTL_RESOURCE: Final[dict[str, str]] = {
    "Deployment": "deployment", "StatefulSet": "statefulset", "Pod": "pod",
    "Service": "service", "Endpoint": "endpoints", "Ingress": "ingress",
    "ConfigMap": "configmap", "Secret": "secret", "HPA": "hpa",
    "PVC": "pvc", "Namespace": "namespace", "ServiceAccount": "serviceaccount",
}

# Sensitive key patterns (case-insensitive substrings)
SENSITIVE_KEY_PATTERNS: Final[list[str]] = [
    "PASSWORD", "PASSWD", "SECRET", "TOKEN", "API_KEY", "PRIVATE_KEY",
    "CREDENTIAL", "CLIENT_SECRET", "ACCESS_KEY", "APIKEY", "PASSPHRASE",
    "AUTH_KEY",
]

LITELLM_RUNTIME_NAME_RE: Final[re.Pattern[str]] = re.compile(r"^litellm(?:-v\d+)?$", re.IGNORECASE)
OPA_SAFE_ENV_NAMES: Final[set[str]] = {
    "BUNDLE_S3_URI", "AWS_REGION", "SYNC_INTERVAL_SECONDS",
}
STATEFULSET_SAFE_LITERAL_ENV_NAMES: Final[set[str]] = {
    "PGDATA", "POSTGRES_INITDB_ARGS",
}
OPA_SERVICE_ACCOUNT_ANNOTATIONS: Final[set[str]] = {"eks.amazonaws.com/role-arn"}
_OPA_IRSA_ROLE_RE: Final[re.Pattern[str]] = re.compile(
    r"^arn:aws:iam::\d{12}:role/.+-opa-bundle-reader$",
)
_OPA_RUNTIME_CONTAINER_NAMES: Final[set[str]] = {"opa", "bundle-sync"}

# Direction-to-difference_type mapping
_DIRECTION_TO_DIFF_TYPE: Final[dict[str, str]] = {
    "source-only": "missing_in_target",
    "target-only": "missing_in_source",
    "mismatch": "value_mismatch",
    "changed": "metadata_difference",
}


def _ordered_unique(items: list[str], order: list[str]) -> list[str]:
    """Return unique values in deterministic order."""
    seen = set(items)
    ordered = [x for x in order if x in seen]
    extras = sorted([x for x in seen if x not in set(order)])
    return ordered + extras


def _normalize_schema_status(status: Any) -> str:
    """Normalize schema validation statuses used in matrix logic."""
    normalized = str(status or "").strip().lower()
    return "pass" if normalized == "pass" else "fail"


def _derive_schema_mode_diff_types(source_status: str, target_status: str) -> list[str]:
    """Translate per-environment schema statuses into difference types."""
    source = _normalize_schema_status(source_status)
    target = _normalize_schema_status(target_status)
    if source == "pass" and target == "pass":
        return []

    diff_types = ["schema_mismatch"]
    if source != target:
        diff_types.append("environment_mismatch")
    return diff_types


def _map_internal_difference_types(finding: dict[str, Any]) -> list[str]:
    """Map internal difference_type values to user-facing difference_types."""
    mapped: list[str] = []
    internal = str(finding.get("difference_type", "")).strip().lower()
    direction = str(finding.get("direction", "")).strip().lower()
    required = finding.get("schema_required", True)

    if internal in {"value_mismatch", "exact_mismatch", "template_mismatch", "metadata_difference"}:
        mapped.append("environment_mismatch")

    if internal == "contract_mismatch":
        mapped.append("schema_mismatch")

    if internal in {"pattern_mismatch", "policy_mismatch"}:
        source_status = (
            finding.get("source_policy_status", finding.get("source_pattern_status"))
            if (finding.get("source_policy_status") is not None or finding.get("source_pattern_status") is not None)
            else "fail"
        )
        target_status = (
            finding.get("target_policy_status", finding.get("target_pattern_status"))
            if (finding.get("target_policy_status") is not None or finding.get("target_pattern_status") is not None)
            else "fail"
        )
        mapped.extend(_derive_schema_mode_diff_types(source_status, target_status))

    if internal in {"missing_in_target", "missing_in_source", "resource_missing", "resource_extra"}:
        if direction == "source-only":
            mapped.append("source_only")
        elif direction == "target-only":
            mapped.append("target_only")
        if required is not False:
            mapped.append("missing_required")

    return _ordered_unique(mapped, USER_DIFF_TYPE_ORDER)


def _finding_compare_value(finding: dict[str, Any], side: str, *, compare_mode: str = "") -> Any:
    """Return the best available value for schema compare-mode validation."""
    return finding.get(f"{side}_val", finding.get(f"{side}_value"))


def _is_noisy_resource(resource_name: str) -> bool:
    """Check if a resource name matches a known noisy/platform-generated pattern."""
    for pattern in NOISE_RESOURCE_PATTERNS:
        if pattern in resource_name:
            return True
    return False




def _should_ignore_resource(
    resource_kind: str,
    resource_name: str,
    resource_rules: list[dict[str, Any]],
) -> tuple[bool, str]:
    """Check if a resource should be ignored based on schema resource_rules.

    Returns (should_ignore, reason).
    Only ignores resources where compare_mode == 'ignore' and the kind/name match.
    """
    import re as _re
    for rule in resource_rules:
        rule_kind = rule.get("kind", "")
        name_pattern = rule.get("name_pattern", "")
        compare_mode = rule.get("compare_mode", "")
        if compare_mode != "ignore":
            continue
        if rule_kind and rule_kind != resource_kind:
            continue
        if name_pattern:
            try:
                if _re.match(name_pattern, resource_name):
                    return True, rule.get("reason", "Matched resource_rule ignore pattern")
            except _re.error:
                continue
    return False, ""


def get_resource_rules(schema: dict[str, Any]) -> list[dict[str, Any]]:
    """Extract resource_rules from a component schema.

    Returns a list of resource rule dicts, each with:
      kind, name_pattern, compare_mode, severity, reason
    """
    return schema.get("resource_rules", [])


def _empty_schema_coverage() -> dict[str, int]:
    """Return an empty schema coverage counter dict."""
    return {
        "by_schema_rule": 0,
        "by_fallback": 0,
        "ignored_by_schema": 0,
        "pass_by_schema": 0,
        "review_needed": 0,
    }


def _classify_finding_schema_coverage(
    diff: dict[str, Any],
    schema: dict[str, Any],
    resource_rules: list[dict[str, Any]],
    coverage: dict[str, int],
) -> None:
    """Classify a single finding for schema coverage tracking.

    Mutates the coverage dict in place.
    """
    resource_name = diff.get("resource_name", "")
    category = diff.get("category", "")

    # Check if ignored by resource_rules
    ignored, _ = _should_ignore_resource(category, resource_name, resource_rules)
    if ignored:
        coverage["ignored_by_schema"] += 1
        return

    settings = schema.get("settings", {})
    runtime_rule_ids = {
        str(rule.get("id", ""))
        for rule in schema.get("runtime_rules", []) or []
        if isinstance(rule, dict) and rule.get("id")
    }
    # Check key-level schema rule
    key = diff.get("key", "") or resource_name
    if key and key in settings:
        rule = settings[key]
        sev = rule.get("severity", "")
        mode = rule.get("compare_mode", "")
        if sev == "ignore" or mode == "ignore":
            coverage["ignored_by_schema"] += 1
        else:
            coverage["by_schema_rule"] += 1
            if rule.get("review_needed", False):
                coverage["review_needed"] += 1
    elif key and key in runtime_rule_ids:
        coverage["by_schema_rule"] += 1
    else:
        # No explicit schema rule -- fallback behavior
        coverage["by_fallback"] += 1
        # Fallback always implies review_needed
        coverage["review_needed"] += 1


def _normalize_schema_references(entry: dict[str, Any]) -> list[dict[str, Any]]:
    """Return safe metadata-only Terraform/OpenTofu references from a schema rule.

    Supported input keys:
      - source_refs: existing schema style
      - terraform_references: explicit Terraform/OpenTofu style

    Malformed metadata is ignored instead of failing comparison. These refs are
    never used for runtime validation.
    """
    refs: list[dict[str, Any]] = []
    raw_items: list[Any] = []
    for key in ("source_refs", "terraform_references"):
        value = entry.get(key, [])
        if isinstance(value, list):
            raw_items.extend(value)

    allowed = {"type", "file", "line", "line_end", "reason", "expression", "name"}
    for item in raw_items:
        if not isinstance(item, dict):
            continue
        safe: dict[str, Any] = {}
        for key in allowed:
            val = item.get(key)
            if val in (None, ""):
                continue
            if key in {"line", "line_end"}:
                try:
                    safe[key] = int(val)
                except (TypeError, ValueError):
                    continue
            else:
                safe[key] = str(val)
        if "file" not in safe and "reason" not in safe:
            continue
        safe.setdefault("type", "terraform")
        refs.append(safe)
    return refs


def _is_sensitive_key(key_name: str) -> bool:
    """Check if a key name matches sensitive patterns (case-insensitive)."""
    upper = key_name.upper()
    return any(p in upper for p in SENSITIVE_KEY_PATTERNS)


# Keep old name as alias for backward compatibility in tests
_is_sensitive_key_inline = _is_sensitive_key


def _safe_value_preview(value: str, max_len: int = 200) -> str:
    """Return a safe preview of a ConfigMap value with SHA-256 hash for comparison."""
    if not value:
        return "<empty>"
    h = hashlib.sha256(value.encode("utf-8", errors="replace")).hexdigest()[:12]
    if len(value) <= max_len:
        return f"{value} [sha256:{h}]"
    return f"{value[:max_len]}... ({len(value)} chars) [sha256:{h}]"


_MAX_SAFE_VALUE_LEN: Final[int] = 500
_REDACTED_CONFIG_BODY_PLACEHOLDER: Final[str] = "<REDACTED_CONFIG_BODY>"
_CONFIGMAP_BODY_REDACTION_RULES: Final[tuple[tuple[re.Pattern[str], re.Pattern[str], str], ...]] = (
    (
        re.compile(r"^kube-root-ca\.crt$"),
        re.compile(r".*"),
        "Kubernetes-generated ConfigMap body",
    ),
    (
        re.compile(r"^litellm-config$"),
        re.compile(r"^config\.ya?ml$"),
        "LiteLLM config body may contain sensitive provider/model configuration",
    ),
)


_REDIS_CONF_REQUIREPASS_RE: Final[re.Pattern[str]] = re.compile(
    r"(?im)^(\s*requirepass\s+)(\S+)(\s*(?:#.*)?)$",
)


def _sanitize_redis_conf_value(value: str) -> str:
    """Redact only `requirepass` value from redis.conf content."""
    if not value:
        return value
    return _REDIS_CONF_REQUIREPASS_RE.sub(r"\1<REDACTED>\3", value)


def _should_redact_configmap_body(resource_name: str, key: str) -> tuple[bool, str]:
    """Return whether a ConfigMap key body should be omitted from user artifacts."""
    for name_re, key_re, reason in _CONFIGMAP_BODY_REDACTION_RULES:
        if name_re.match(resource_name or "") and key_re.match(key or ""):
            return True, reason
    return False, ""


def _redacted_config_body_entry(
    key: str,
    value: str,
    *,
    resource_type: str = "ConfigMap",
    resource_name: str = "",
    reason: str = "ConfigMap body redacted",
) -> dict[str, Any]:
    """Build metadata for a ConfigMap value without carrying the body text."""
    h = hashlib.sha256(value.encode("utf-8", errors="replace")).hexdigest()
    return {
        "key": key,
        "resource_type": resource_type,
        "resource_name": resource_name,
        "_type": "redacted_config_body",
        "value_type": "redacted",
        "value": _REDACTED_CONFIG_BODY_PLACEHOLDER,
        "value_hash": f"sha256:{h}",
        "value_truncated": False,
        "original_value_truncated": len(value) > _MAX_SAFE_VALUE_LEN,
        "value_redacted": True,
        "redaction_reason": reason,
        "line_count": len(value.splitlines()) if value else 0,
        "byte_length": len(value.encode("utf-8", errors="replace")),
    }


def _is_redacted_config_body(value: Any) -> bool:
    return isinstance(value, dict) and value.get("_type") == "redacted_config_body"


def _redacted_config_body_metadata(
    value_entry: Any,
    *,
    reason: str = "ignored config body may contain sensitive data",
) -> dict[str, Any]:
    """Return metadata for an ignored config body without carrying the body text."""
    if isinstance(value_entry, dict):
        raw_value = str(value_entry.get("value", ""))
        value_hash = value_entry.get("value_hash", "")
        value_truncated = bool(value_entry.get("value_truncated", False))
    else:
        raw_value = str(value_entry or "")
        value_hash = f"sha256:{hashlib.sha256(raw_value.encode('utf-8', errors='replace')).hexdigest()}" if raw_value else ""
        value_truncated = False

    metadata: dict[str, Any] = {
        "_type": "redacted_config_body",
        "value": _REDACTED_CONFIG_BODY_PLACEHOLDER,
        "value_redacted": True,
        "redaction_reason": reason,
        "line_count": len(raw_value.splitlines()) if raw_value else 0,
        "byte_length": len(raw_value.encode("utf-8", errors="replace")) if raw_value else 0,
        "value_truncated": value_truncated,
    }
    if value_hash:
        metadata["value_hash"] = value_hash
    return metadata


def _sanitize_ignored_sensitive_configmap_finding(finding: dict[str, Any]) -> None:
    """Remove body text from ignored sensitive ConfigMap findings while keeping evidence metadata."""
    if finding.get("category") != "ConfigMap":
        return
    if finding.get("key") != "redis.conf" and finding.get("key_path") != "redis.conf":
        return
    if finding.get("component") != "redis":
        return

    for side in ("source", "target"):
        val_key = f"{side}_val"
        value_key = f"{side}_value"
        hash_key = f"{side}_value_hash"
        metadata = _redacted_config_body_metadata(
            finding.get(val_key, finding.get(value_key)),
            reason="ignored config body may contain sensitive Redis requirepass",
        )
        finding[val_key] = metadata
        finding[value_key] = _REDACTED_CONFIG_BODY_PLACEHOLDER
        if metadata.get("value_hash"):
            finding[hash_key] = metadata["value_hash"]

    finding["value_redacted"] = True
    finding["redaction_reason"] = "ignored config body may contain sensitive Redis requirepass"


def _to_int_port(raw: Any) -> int | None:
    """Convert a port-like value to integer when possible."""
    if raw is None:
        return None
    if isinstance(raw, bool):
        return None
    if isinstance(raw, int):
        return raw
    if isinstance(raw, str):
        if raw.strip().isdigit():
            try:
                return int(raw.strip())
            except ValueError:
                return None
        return None
    return None


def _redis_container_has_port(
    container: dict[str, Any], *, expected_port: int = 6379, expected_protocol: str = "TCP",
) -> bool:
    """Return True when container has a matching exposed Redis port/protocol."""
    if not container:
        return False
    for p in container.get("ports", []):
        p_port = _to_int_port(p.get("container_port", p.get("containerPort")))
        p_proto = str(p.get("protocol", "TCP")).upper()
        if p_port == expected_port and p_proto == expected_protocol.upper():
            return True
    return False


def _redis_probe_uses_ping_semantics(probe: Any) -> bool:
    """Detect common Redis ping probe patterns for readiness/liveness checks."""
    if not isinstance(probe, dict):
        return False
    exec_probe = probe.get("exec")
    if isinstance(exec_probe, dict):
        raw_cmd = exec_probe.get("command")
        cmd = ""
        if isinstance(raw_cmd, list):
            cmd = " ".join(str(token) for token in raw_cmd)
        elif isinstance(raw_cmd, str):
            cmd = raw_cmd
        else:
            cmd = ""
        cmd_lower = cmd.lower()
        return "redis-cli" in cmd_lower and "ping" in cmd_lower
    tcp_probe = probe.get("tcp_socket") or probe.get("tcpSocket")
    if isinstance(tcp_probe, dict):
        return _to_int_port(tcp_probe.get("port")) == 6379
    return False


def _find_redis_container(containers: list[dict[str, Any]]) -> dict[str, Any] | None:
    if not containers:
        return None
    for c in containers:
        if c.get("name") == "redis":
            return c
    return None


def _find_named_container(containers: list[dict[str, Any]], name: str) -> dict[str, Any] | None:
    for container in containers or []:
        if container.get("name") == name:
            return container
    return None


def _find_litellm_container(containers: list[dict[str, Any]]) -> dict[str, Any] | None:
    """Find the LiteLLM container by name, supporting V2 ('litellm') and V3 ('litellm-v3') patterns."""
    for container in containers or []:
        if _is_litellm_runtime_name(container.get("name")):
            return container
    return None


def _container_port_map(container: dict[str, Any] | None) -> dict[str, int]:
    port_map: dict[str, int] = {}
    if not container:
        return port_map
    for port in container.get("ports", []) or []:
        port_num = _to_int_port(port.get("container_port", port.get("containerPort")))
        port_name = str(port.get("name", "") or "")
        if port_name and port_num is not None:
            port_map[port_name] = port_num
    return port_map


def _container_has_port(
    container: dict[str, Any] | None, *, expected_port: int, expected_name: str = "",
    expected_protocol: str = "TCP",
) -> bool:
    if not container:
        return False
    for port in container.get("ports", []) or []:
        port_num = _to_int_port(port.get("container_port", port.get("containerPort")))
        port_name = str(port.get("name", "") or "")
        protocol = str(port.get("protocol", "TCP") or "TCP").upper()
        if protocol != expected_protocol.upper():
            continue
        if port_num == expected_port:
            return True
        if expected_name and port_name == expected_name and port_num == expected_port:
            return True
    return False


def _is_litellm_runtime_name(name: Any) -> bool:
    return LITELLM_RUNTIME_NAME_RE.fullmatch(str(name or "")) is not None


def _litellm_label_value(value: Any) -> bool:
    return _is_litellm_runtime_name(value) or str(value or "").lower() == "litellm"


def _litellm_resource_names(names: set[str]) -> set[str]:
    return {name for name in names if _is_litellm_runtime_name(name)}


def _litellm_labels_match(labels: dict[str, Any]) -> bool:
    return any(_litellm_label_value(labels.get(key)) for key in ("app.kubernetes.io/name", "app", "app.kubernetes.io/instance"))


def _find_litellm_named_resource(items: list[dict[str, Any]]) -> dict[str, Any] | None:
    exact = next((item for item in items if str(item.get("name", "")).lower() == "litellm"), None)
    if exact:
        return exact
    return next((item for item in items if _is_litellm_runtime_name(item.get("name"))), None)


def _find_litellm_labeled_resource(items: list[dict[str, Any]]) -> dict[str, Any] | None:
    named = _find_litellm_named_resource(items)
    if named:
        return named
    return next((item for item in items if _litellm_labels_match(item.get("labels", {}) or {})), None)


def _litellm_allowed_image(image: str) -> bool:
    normalized = str(image or "").lower()
    return (
        normalized.startswith("ghcr.io/berriai/litellm:")
        or "/reinvention-ai/litellm-custom:" in normalized
    )


def _litellm_has_config_mount(container: dict[str, Any] | None) -> bool | None:
    if not container or "volume_mounts" not in container:
        return None
    for mount in container.get("volume_mounts", []) or []:
        mount_path = str(mount.get("mount_path", "") or "")
        sub_path = str(mount.get("sub_path", "") or "")
        if mount_path == "/etc/litellm/config.yaml":
            return True
        if mount_path == "/etc/litellm" and sub_path == "config.yaml":
            return True
    return False


def _litellm_has_resources(container: dict[str, Any] | None) -> bool | None:
    if not container or "resources" not in container:
        return None
    resources = container.get("resources", {})
    return isinstance(resources, dict) and bool(resources.get("requests")) and bool(resources.get("limits"))


def _litellm_service_port_ok(service: dict[str, Any] | None, port_map: dict[str, int]) -> bool:
    if not service:
        return False
    for entry in service.get("ports", []) or []:
        service_port = _to_int_port(entry.get("port"))
        protocol = str(entry.get("protocol", "TCP") or "TCP").upper()
        target = entry.get("target_port")
        target_port = _to_int_port(target)
        named_target_ok = isinstance(target, str) and port_map.get(target) == 4000
        if service_port == 4000 and protocol == "TCP" and (target_port == 4000 or named_target_ok):
            return True
    return False


def _litellm_endpoint_port_ok(endpoint: dict[str, Any] | None) -> bool:
    if not endpoint:
        return False
    for entry in endpoint.get("ports", []) or []:
        if _to_int_port(entry.get("port")) == 4000 and str(entry.get("protocol", "TCP")).upper() == "TCP":
            return True
    return False


def _litellm_ingress_backend_ok(ingress: dict[str, Any] | None) -> bool | None:
    if not ingress:
        return False
    if "backends" not in ingress:
        return None
    for backend in ingress.get("backends", []) or []:
        if not _is_litellm_runtime_name(backend.get("service_name")):
            continue
        service_port = backend.get("service_port")
        if _to_int_port(service_port) == 4000 or str(service_port) == "http":
            return True
    return False


def _litellm_hpa_broken_reasons(hpa: dict[str, Any]) -> list[str]:
    reasons: list[str] = []
    min_replicas = _to_int_port(hpa.get("min_replicas"))
    max_replicas = _to_int_port(hpa.get("max_replicas"))
    if min_replicas is not None and min_replicas < 1:
        reasons.append("minReplicas is less than 1")
    if min_replicas is not None and max_replicas is not None and max_replicas < min_replicas:
        reasons.append("maxReplicas is less than minReplicas")
    for condition in hpa.get("conditions", []) or []:
        ctype = str(condition.get("type", ""))
        status = str(condition.get("status", ""))
        if ctype in {"AbleToScale", "ScalingActive"} and status == "False":
            reason = str(condition.get("reason", "") or ctype)
            reasons.append(f"{ctype}=False ({reason})")
    return reasons


def _build_safe_value_entry(key: str, value: str, *, resource_type: str = "ConfigMap",
                            resource_name: str = "") -> dict[str, Any]:
    """Build a structured safe-value metadata entry for a single key.

    For sensitive keys: redact without storing derived metadata.
    For non-sensitive keys: value + hash + truncation metadata.
    """
    entry: dict[str, Any] = {
        "key": key,
        "resource_type": resource_type,
        "resource_name": resource_name,
    }

    should_redact, redaction_reason = _should_redact_configmap_body(resource_name, key)
    if should_redact:
        return _redacted_config_body_entry(
            key,
            value,
            resource_type=resource_type,
            resource_name=resource_name,
            reason=redaction_reason,
        )

    safe_value = _sanitize_redis_conf_value(value) if key == "redis.conf" else value

    if _is_sensitive_key(key):
        entry["_type"] = "redacted_value"
        entry["value_type"] = "redacted"
        entry["value"] = _REDACTED_CONFIG_BODY_PLACEHOLDER
        entry["value_redacted"] = True
        entry["redaction_reason"] = "sensitive key name"
    else:
        entry["_type"] = "safe_value"
        h = hashlib.sha256(safe_value.encode("utf-8", errors="replace")).hexdigest()
        truncated = len(safe_value) > _MAX_SAFE_VALUE_LEN
        entry["value_type"] = "plain"
        entry["value"] = safe_value[:_MAX_SAFE_VALUE_LEN] if truncated else safe_value
        entry["value_hash"] = f"sha256:{h}"
        entry["value_truncated"] = truncated
        entry["value_redacted"] = False
        entry["redaction_reason"] = None

    return entry


# ---------------------------------------------------------------------------
# Component Input Parsing
# ---------------------------------------------------------------------------


def parse_component_input(raw_input: str) -> list[str]:
    """Parse component input string into a list of normalized component names."""
    raw = raw_input.strip()
    if not raw:
        return []
    if raw.lower() == "all":
        return ["all"]
    return [item.strip().lower() for item in raw.split(",") if item.strip()]


def validate_selected_components(selected: list[str]) -> tuple[bool, str]:
    """Validate selected component names against known components."""
    if not selected:
        return False, "No components specified."
    if selected == ["all"]:
        return True, ""
    valid_names = set(COMPONENT_NAMESPACE_MAP) | set(COMPONENT_MULTI_NAMESPACE_MAP)
    invalid = [c for c in selected if c not in valid_names]
    if invalid:
        valid_list = ", ".join(sorted(valid_names))
        return False, (
            f"Unknown component(s): {', '.join(invalid)}. "
            f"Valid components are: {valid_list}"
        )
    return True, ""


# ---------------------------------------------------------------------------
# Inspection Metadata
# ---------------------------------------------------------------------------


def build_kubectl_inspection_command(
    resource_type: str, resource_name: str, namespace: str, *, key_name: str = "",
) -> str:
    """Build a safe kubectl command to inspect the resource.

    For secrets: only show key names, never values.
    """
    kubectl_resource = _CATEGORY_TO_KUBECTL_RESOURCE.get(resource_type, resource_type.lower())
    if not namespace:
        return ""
    if not resource_name:
        if kubectl_resource == "namespace":
            return "kubectl get namespaces"
        if kubectl_resource == "secret":
            return f"kubectl get secrets -n {namespace}"
        if kubectl_resource == "pod":
            return f"kubectl get pods -n {namespace} -o wide"
        plural = kubectl_resource + "s" if not kubectl_resource.endswith("s") else kubectl_resource
        return f"kubectl get {plural} -n {namespace}"
    if kubectl_resource == "namespace":
        return f"kubectl get namespace {resource_name} -o yaml"
    if kubectl_resource == "secret":
        return (
            f"kubectl get secret {resource_name} -n {namespace} "
            f"-o jsonpath='{{.data}}' | jq 'keys'"
        )
    if kubectl_resource == "pod":
        return f"kubectl get pod {resource_name} -n {namespace} -o wide"
    return f"kubectl get {kubectl_resource} {resource_name} -n {namespace} -o yaml"


def enrich_difference_with_inspection_metadata(
    diff: dict[str, Any], source_environment: str, target_environment: str,
) -> dict[str, Any]:
    """Enrich a single diff entry with inspection metadata fields."""
    category = diff.get("category", "")
    namespace = diff.get("namespace", "")
    resource_name = diff.get("resource_name", "")

    if namespace and resource_name:
        location = f"Kubernetes {category} {resource_name} in namespace {namespace}"
    elif namespace:
        location = f"Kubernetes namespace {namespace}"
    elif resource_name:
        location = f"Kubernetes {category} {resource_name}"
    else:
        location = f"Kubernetes {category}"

    how_to_check = build_kubectl_inspection_command(category, resource_name, namespace)

    diff["source_type"] = "Kubernetes"
    diff["resource_type"] = _CATEGORY_TO_KUBECTL_RESOURCE.get(category, category.lower())
    diff["difference_location"] = location
    diff["how_to_check_source"] = how_to_check
    diff["how_to_check_target"] = how_to_check
    diff["source_environment"] = source_environment
    diff["target_environment"] = target_environment
    return diff


def enrich_all_differences(
    diffs: list[dict[str, Any]], source_environment: str, target_environment: str,
) -> list[dict[str, Any]]:
    """Enrich all diff entries with inspection metadata."""
    for diff in diffs:
        enrich_difference_with_inspection_metadata(diff, source_environment, target_environment)
    return diffs


# ---------------------------------------------------------------------------
# kubectl Helpers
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
# Snapshot Collection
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


def _safe_probe_metadata(probe: Any) -> dict[str, Any]:
    """Return probe metadata without command bodies or env values."""
    if not isinstance(probe, dict) or not probe:
        return {}
    result: dict[str, Any] = {}
    http_get = probe.get("httpGet")
    if isinstance(http_get, dict):
        result["http_get"] = {
            "path": http_get.get("path", ""),
            "port": http_get.get("port", ""),
            "scheme": http_get.get("scheme", ""),
        }
    tcp_socket = probe.get("tcpSocket")
    if isinstance(tcp_socket, dict):
        result["tcp_socket"] = {"port": tcp_socket.get("port", "")}
    if isinstance(probe.get("exec"), dict):
        result["exec_present"] = True
    for field in (
        "initialDelaySeconds", "periodSeconds", "timeoutSeconds",
        "successThreshold", "failureThreshold",
    ):
        if field in probe:
            result[field] = probe.get(field)
    return result


def _collect_safe_container_specs(
    containers: list[dict[str, Any]], *, include_opa_runtime: bool = False,
) -> list[dict[str, Any]]:
    """Collect safe pod-template container metadata.

    Commands, arguments, and environment values are only collected for the OPA
    runtime contract. The collected representation is structural: arbitrary
    command text, arguments, Secret reference names, and Secret keys are never
    retained.
    """
    container_specs: list[dict[str, Any]] = []
    for c in containers:
        port_entries = []
        for p in c.get("ports", []):
            port_entries.append({
                "name": p.get("name", ""),
                "container_port": p.get("containerPort"),
                "protocol": (p.get("protocol") or "TCP"),
            })
        volume_mounts = []
        for mount in c.get("volumeMounts", []) or []:
            volume_mounts.append({
                "name": mount.get("name", ""),
                "mount_path": mount.get("mountPath", ""),
                "sub_path": mount.get("subPath", ""),
                "read_only": bool(mount.get("readOnly", False)),
            })
        entry: dict[str, Any] = {
            "name": c.get("name", ""),
            "ports": port_entries,
            "resources": c.get("resources", {}),
            "readiness_probe": _safe_probe_metadata(c.get("readinessProbe")),
            "liveness_probe": _safe_probe_metadata(c.get("livenessProbe")),
            "volume_mounts": volume_mounts,
        }
        if include_opa_runtime and c.get("name") in _OPA_RUNTIME_CONTAINER_NAMES:
            command = list(c.get("command", []) or [])
            args_text = "\n".join(str(arg) for arg in (c.get("args", []) or []))
            entry["command_tokens"] = ["sh", "-c"] if command == ["sh", "-c"] else []
            arg_tokens: list[str] = []
            if c.get("name") == "opa":
                for token in ("run", "--server", "--addr=0.0.0.0:8181", "--config-file=/config/opa.yaml"):
                    if token in args_text:
                        arg_tokens.append(token)
            else:
                for token, marker in (
                    ("aws_s3_cp", "aws s3 cp"),
                    ("bundle_tar_gz", "/bundle/bundle.tar.gz"),
                    ("http_server_8080", "python3 -m http.server 8080"),
                ):
                    if marker in args_text:
                        arg_tokens.append(token)
            entry["arg_tokens"] = arg_tokens
            env_entries: list[dict[str, Any]] = []
            for env in c.get("env", []) or []:
                env_name = str(env.get("name", ""))
                secret_ref = (env.get("valueFrom") or {}).get("secretKeyRef")
                if isinstance(secret_ref, dict):
                    env_entries.append({"name": env_name, "secret_ref_present": True})
                elif c.get("name") == "bundle-sync" and env_name in OPA_SAFE_ENV_NAMES:
                    env_entries.append({"name": env_name, "value": str(env.get("value", ""))})
            entry["env"] = env_entries
        container_specs.append(entry)
    return container_specs


def _collect_safe_volume_refs(volumes: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Collect safe volume reference metadata by name and referenced resource only."""
    refs: list[dict[str, Any]] = []
    for volume in volumes or []:
        entry: dict[str, Any] = {"name": volume.get("name", "")}
        config_map = volume.get("configMap")
        if isinstance(config_map, dict):
            entry["config_map_name"] = config_map.get("name", "")
        elif isinstance(volume.get("secret"), dict):
            secret = volume["secret"]
            entry["secret_name"] = secret.get("secretName", "")
            entry["secret_items"] = [i.get("key", "") for i in secret.get("items", []) or []]
        elif "emptyDir" in volume:
            entry["empty_dir"] = True
        elif isinstance(volume.get("persistentVolumeClaim"), dict):
            entry["pvc_claim_name"] = volume["persistentVolumeClaim"].get("claimName", "")
        if len(entry) > 1:
            refs.append(entry)
    return refs


def _collect_statefulset_container_specs(
    containers: list[dict[str, Any]],
) -> list[dict[str, Any]]:
    """Collect reusable StatefulSet container contract metadata safely.

    Literal environment values are retained only for an explicit structural
    allow-list. Secret-backed variables retain only the variable name and a
    presence boolean; Secret names and keys are intentionally discarded.
    """
    result: list[dict[str, Any]] = []
    for container in containers:
        env_entries: list[dict[str, Any]] = []
        for env in container.get("env", []) or []:
            env_name = str(env.get("name", ""))
            secret_ref = (env.get("valueFrom") or {}).get("secretKeyRef")
            if isinstance(secret_ref, dict):
                env_entries.append({"name": env_name, "secret_ref_present": True})
            elif env_name in STATEFULSET_SAFE_LITERAL_ENV_NAMES and "value" in env:
                env_entries.append({"name": env_name, "value": str(env.get("value", ""))})

        config_map_refs: list[str] = []
        for env_from in container.get("envFrom", []) or []:
            config_map_ref = env_from.get("configMapRef")
            if isinstance(config_map_ref, dict) and config_map_ref.get("name"):
                config_map_refs.append(str(config_map_ref["name"]))

        security_context = container.get("securityContext", {}) or {}
        result.append({
            "name": container.get("name", ""),
            "image": container.get("image", ""),
            "image_pull_policy": container.get("imagePullPolicy", ""),
            "ports": [
                {
                    "name": port.get("name", ""),
                    "container_port": port.get("containerPort"),
                    "protocol": port.get("protocol", "TCP"),
                }
                for port in container.get("ports", []) or []
            ],
            "env": env_entries,
            "config_map_refs": sorted(config_map_refs),
            "resources": container.get("resources", {}),
            # StatefulSet probe shape was already public snapshot data. Keep it
            # intact for backward compatibility; comparison findings expose
            # only booleans or timing scalars.
            "readiness_probe": container.get("readinessProbe", {}),
            "liveness_probe": container.get("livenessProbe", {}),
            "volume_mounts": [
                {
                    "name": mount.get("name", ""),
                    "mount_path": mount.get("mountPath", ""),
                    "sub_path": mount.get("subPath", ""),
                    "read_only": bool(mount.get("readOnly", False)),
                }
                for mount in container.get("volumeMounts", []) or []
            ],
            "security_context": {
                "allow_privilege_escalation": security_context.get("allowPrivilegeEscalation"),
                "seccomp_profile_type": (security_context.get("seccompProfile") or {}).get("type", ""),
            },
        })
    return result


def collect_deployments(namespace: str, *, component: str = "") -> list[dict[str, Any]]:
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
            "service_account_name": template_spec.get("serviceAccountName", ""),
            "container_specs": _collect_safe_container_specs(
                containers, include_opa_runtime=component == "opa" and metadata.get("name") == "opa",
            ),
            "volume_refs": _collect_safe_volume_refs(template_spec.get("volumes", [])),
            "labels": metadata.get("labels", {}),
        })
    return result


def collect_serviceaccounts(namespace: str, *, service_account_name: str = "") -> list[dict[str, Any]]:
    """Collect only the OPA ServiceAccount and structural IRSA annotation data."""
    data = _kubectl_json(["get", "serviceaccounts", "-n", namespace])
    if not data or "items" not in data:
        return []
    result = []
    for item in data["items"]:
        metadata = item.get("metadata", {})
        name = str(metadata.get("name", ""))
        if service_account_name:
            if name != service_account_name:
                continue
        elif not name.endswith("-opa-sa"):
            continue
        annotations = metadata.get("annotations", {}) or {}
        role_arn = str(annotations.get("eks.amazonaws.com/role-arn", ""))
        result.append({
            "name": name,
            "annotations": {
                annotation_name: {
                    "present": True,
                    "shape": "aws_iam_role_opa_bundle_reader" if _OPA_IRSA_ROLE_RE.fullmatch(role_arn) else "invalid",
                }
                for annotation_name in OPA_SERVICE_ACCOUNT_ANNOTATIONS
                if annotation_name in annotations
            },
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
        template = spec.get("template", {})
        template_metadata = template.get("metadata", {})
        pod_security_context = template_spec.get("securityContext", {}) or {}
        vcts = spec.get("volumeClaimTemplates", [])
        result.append({
            "name": metadata.get("name", ""),
            "replicas": spec.get("replicas", 0),
            "ready_replicas": status.get("readyReplicas", 0),
            "service_name": spec.get("serviceName", ""),
            "pod_management_policy": spec.get("podManagementPolicy", "OrderedReady"),
            "update_strategy_type": (spec.get("updateStrategy") or {}).get("type", "RollingUpdate"),
            "selector": (spec.get("selector") or {}).get("matchLabels", {}),
            "template_labels": template_metadata.get("labels", {}),
            "images": [c.get("image", "") for c in containers],
            "container_names": [c.get("name", "") for c in containers],
            "container_specs": _collect_statefulset_container_specs(containers),
            "volume_refs": _collect_safe_volume_refs(template_spec.get("volumes", [])),
            "pod_security_context": {
                "fs_group": pod_security_context.get("fsGroup"),
                "fs_group_change_policy": pod_security_context.get("fsGroupChangePolicy", ""),
                "run_as_group": pod_security_context.get("runAsGroup"),
                "run_as_user": pod_security_context.get("runAsUser"),
            },
            "automount_service_account_token": template_spec.get("automountServiceAccountToken"),
            "termination_grace_period_seconds": template_spec.get("terminationGracePeriodSeconds", 30),
            "restart_policy": template_spec.get("restartPolicy", "Always"),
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
    """Collect pod metadata (safe fields only â€” no env var values)."""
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
            waiting_reason = state.get("waiting", {}).get("reason", "") if "waiting" in state else ""
            terminated_reason = state.get("terminated", {}).get("reason", "") if "terminated" in state else ""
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
                {
                    "name": p.get("name", ""), "port": p.get("port"),
                    "protocol": p.get("protocol", "TCP"), "target_port": p.get("targetPort"),
                }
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
        backends: list[dict[str, Any]] = []
        for rule in rules:
            if rule.get("host"):
                hosts.append(rule["host"])
            for path_entry in rule.get("http", {}).get("paths", []):
                paths.append(path_entry.get("path", "/"))
                backend = path_entry.get("backend", {}).get("service", {})
                service_port = backend.get("port", {}) if isinstance(backend, dict) else {}
                backend_entry = {
                    "path": path_entry.get("path", "/"),
                    "path_type": path_entry.get("pathType", ""),
                    "service_name": backend.get("name", "") if isinstance(backend, dict) else "",
                    "service_port": service_port.get("number", service_port.get("name", "")) if isinstance(service_port, dict) else "",
                }
                if backend_entry["service_name"] or backend_entry["service_port"]:
                    backends.append(backend_entry)
        result.append({
            "name": metadata.get("name", ""),
            "hosts": hosts,
            "paths": paths,
            "backends": backends,
            "tls_enabled": len(tls) > 0,
            "ingress_class": spec.get("ingressClassName", metadata.get("annotations", {}).get("kubernetes.io/ingress.class", "")),
        })
    return result


def collect_configmaps(namespace: str) -> list[dict[str, Any]]:
    """Collect configmap names and key names only (never values by default)."""
    data = _kubectl_json(["get", "configmaps", "-n", namespace])
    if not data or "items" not in data:
        return []
    result = []
    for item in data["items"]:
        metadata = item.get("metadata", {})
        keys = list((item.get("data") or {}).keys()) + list((item.get("binaryData") or {}).keys())
        result.append({"name": metadata.get("name", ""), "keys": sorted(keys)})
    return result


def collect_configmaps_with_values(
    namespace: str, component: str = "", rules: dict[str, Any] | None = None,
) -> list[dict[str, Any]]:
    """Collect configmap names, key names, AND values for value validation.

    Security: Only collects values for keys with explicit rules.
    Sensitive key values are omitted at collection time.
    """
    try:
        from environment_compare_validation import (
            is_sensitive_key as _val_is_sensitive, get_key_rule,
        )
    except ImportError:
        try:
            sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
            from environment_compare_validation import (
                is_sensitive_key as _val_is_sensitive, get_key_rule,
            )
        except ImportError:
            return []

    if rules is None:
        rules = {}

    data = _kubectl_json(["get", "configmaps", "-n", namespace])
    if not data or "items" not in data:
        return []

    result = []
    for item in data["items"]:
        metadata = item.get("metadata", {})
        cm_name = metadata.get("name", "")
        raw_data = item.get("data") or {}
        binary_keys = list((item.get("binaryData") or {}).keys())
        keys = sorted(list(raw_data.keys()) + binary_keys)

        values: dict[str, Any] = {}
        for k, v in raw_data.items():
            rule = get_key_rule(rules, component, cm_name, k)
            if rule is None:
                continue
            if not (_val_is_sensitive(k) or _is_sensitive_key(k)):
                values[k] = _sanitize_redis_conf_value(v) if k == "redis.conf" else v

        entry: dict[str, Any] = {"name": cm_name, "keys": keys}
        if values:
            entry["values"] = values
        result.append(entry)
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
        keys = list((item.get("data") or {}).keys())
        result.append({"name": metadata.get("name", ""), "type": secret_type, "keys": sorted(keys)})
    return result


def collect_configmaps_safe(namespace: str) -> list[dict[str, Any]]:
    """Collect ConfigMaps with safe value metadata for ALL keys.

    Non-sensitive keys: value + sha256 hash + truncation flag.
    Sensitive keys: redacted with no value-derived metadata.
    No external rules/validation module required.
    """
    data = _kubectl_json(["get", "configmaps", "-n", namespace])
    if not data or "items" not in data:
        return []
    result = []
    for item in data["items"]:
        metadata = item.get("metadata", {})
        cm_name = metadata.get("name", "")
        raw_data = item.get("data") or {}
        binary_keys = list((item.get("binaryData") or {}).keys())
        keys = sorted(list(raw_data.keys()) + binary_keys)
        values: dict[str, Any] = {}
        for k, v in raw_data.items():
            values[k] = _build_safe_value_entry(k, v, resource_type="ConfigMap", resource_name=cm_name)
        entry: dict[str, Any] = {"name": cm_name, "keys": keys}
        if values:
            entry["values"] = values
        result.append(entry)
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
        target_metrics: list[dict[str, Any]] = []
        for metric in spec.get("metrics", []) or []:
            resource = metric.get("resource", {})
            target = resource.get("target", {}) if isinstance(resource, dict) else {}
            if resource:
                target_metrics.append({
                    "type": metric.get("type", ""),
                    "resource_name": resource.get("name", ""),
                    "target_type": target.get("type", ""),
                    "average_utilization": target.get("averageUtilization"),
                    "average_value": target.get("averageValue"),
                })
        result.append({
            "name": metadata.get("name", ""),
            "min_replicas": spec.get("minReplicas", 0),
            "max_replicas": spec.get("maxReplicas", 0),
            "current_replicas": status.get("currentReplicas", 0),
            "desired_replicas": status.get("desiredReplicas", 0),
            "target_metrics": target_metrics,
            "conditions": [
                {"type": c.get("type", ""), "status": c.get("status", ""), "reason": c.get("reason", "")}
                for c in status.get("conditions", [])
            ],
        })
    return result


def collect_pvcs(namespace: str) -> list[dict[str, Any]]:
    """Collect PVC metadata."""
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
            "volume_mode": spec.get("volumeMode", ""),
            "has_volume": bool(spec.get("volumeName")),
        })
    return result


def _build_snapshot(
    environment: str, component: str, namespace: str, kubernetes: dict[str, Any],
) -> dict[str, Any]:
    """Wrap kubernetes data in the standard snapshot envelope."""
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
    status = STATUS_PASS
    if critical_count > 0:
        status = SEVERITY_CRITICAL
    elif warning_count > 0:
        status = SEVERITY_WARNING
    return {
        "run": {
            "environment": environment, "cloud": "aws",
            "component": component, "namespace": namespace,
            "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        },
        "kubernetes": kubernetes,
        "summary": {"status": status, "critical_count": critical_count, "warning_count": warning_count, "info_count": 0},
    }


def collect_snapshot(
    environment: str, component: str, namespace: str, *,
    include_secrets: bool = True, include_configmaps: bool = True,
    include_configmap_values: bool = False, validation_rules: dict[str, Any] | None = None,
    include_safe_value_metadata: bool = False,
) -> dict[str, Any]:
    """Collect a full Kubernetes snapshot for one environment/component."""
    ns_info = collect_namespace_info(namespace)
    kubernetes: dict[str, Any] = {"namespace": ns_info}
    if not ns_info["exists"]:
        kubernetes.update({
            "deployments": [], "statefulsets": [], "pods": [], "services": [],
            "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
            "hpa": [], "pvc": [], "serviceaccounts": [],
        })
        return _build_snapshot(environment, component, namespace, kubernetes)

    kubernetes["deployments"] = collect_deployments(namespace, component=component)
    kubernetes["statefulsets"] = collect_statefulsets(namespace)
    kubernetes["pods"] = collect_pods(namespace)
    kubernetes["services"] = collect_services(namespace)
    kubernetes["endpoints"] = collect_endpoints(namespace)
    kubernetes["ingresses"] = collect_ingresses(namespace)
    if include_configmaps:
        if include_safe_value_metadata:
            kubernetes["configmaps"] = collect_configmaps_safe(namespace)
        elif include_configmap_values:
            kubernetes["configmaps"] = collect_configmaps_with_values(
                namespace, component=component, rules=validation_rules,
            )
        else:
            kubernetes["configmaps"] = collect_configmaps(namespace)
    else:
        kubernetes["configmaps"] = []
    kubernetes["secrets"] = collect_secrets(namespace) if include_secrets else []
    opa_service_account = ""
    if component == "opa":
        deployment = next((item for item in kubernetes["deployments"] if item.get("name") == "opa"), {})
        opa_service_account = str(deployment.get("service_account_name", ""))
    kubernetes["serviceaccounts"] = collect_serviceaccounts(
        namespace, service_account_name=opa_service_account,
    ) if component == "opa" else []
    kubernetes["hpa"] = collect_hpa(namespace)
    kubernetes["pvc"] = collect_pvcs(namespace)
    return _build_snapshot(environment, component, namespace, kubernetes)


# ---------------------------------------------------------------------------
# Schema Registry
# ---------------------------------------------------------------------------

# Default schema entry for keys not found in schema
_SCHEMA_FALLBACK: Final[dict[str, Any]] = {
    "severity": "warning",
    "compare_mode": "exact",
    "required": False,
    "review_needed": True,
    "notes": "No schema entry found; default fallback applied",
}

_SCHEMA_ROOT_FIELDS: Final[set[str]] = {
    "terraform_source_refs", "settings", "resource_rules", "runtime_rules",
}
_SCHEMA_SETTING_FIELDS: Final[set[str]] = {
    "severity", "compare_mode", "required", "review_needed", "need_review", "notes",
    "source_refs", "terraform_references", "env_tokens", "pattern", "policy", "id", "rule_id", "name",
}
_SAFE_POLICY_FIELDS: Final[set[str]] = {"allowed_values", "pattern"}
_RUNTIME_RULE_FIELDS: Final[set[str]] = {
    "id", "kind", "name", "name_pattern", "namespace", "operator", "field", "pattern", "expected", "annotation",
    "key", "containers", "container", "command_tokens", "arg_tokens", "env", "port", "port_name",
    "probe", "path", "volume", "volume_name", "mount_path", "read_only", "service_type", "selector", "target_port",
    "secret_type", "severity", "required", "message", "source_refs", "terraform_references",
    "protocol", "headless", "tokens", "config_map", "secret_ref_present",
}
_RUNTIME_OPERATORS: Final[set[str]] = {
    "resource_exists", "field_matches", "annotation_shape", "key_present",
    "containers_present", "container_tokens", "env_matches", "container_port",
    "http_probe", "container_mount", "volume", "service_contract", "secret_metadata",
    "field_contains", "container_field_matches", "field_compare", "env_present",
    "env_from_configmap", "exec_probe", "configmap_value_pattern", "service_port",
}


def validate_schema(schema: dict[str, Any]) -> list[str]:
    """Return deterministic validation errors for unsupported schema fields."""
    errors: list[str] = []
    unknown_root = set(schema) - _SCHEMA_ROOT_FIELDS
    for field in sorted(unknown_root):
        errors.append(f"unsupported schema root field: {field}")
    settings = schema.get("settings", {})
    if not isinstance(settings, dict):
        errors.append("settings must be a mapping")
    else:
        for key, entry in settings.items():
            if not isinstance(entry, dict):
                errors.append(f"settings.{key} must be a mapping")
                continue
            for field in sorted(set(entry) - _SCHEMA_SETTING_FIELDS):
                errors.append(f"unsupported settings.{key} field: {field}")
            mode = entry.get("compare_mode", "exact")
            if mode not in {"exact", "template", "pattern", "policy", "ignore"}:
                errors.append(f"unsupported compare_mode for settings.{key}: {mode}")
            policy = entry.get("policy", {})
            if policy:
                if not isinstance(policy, dict):
                    errors.append(f"settings.{key}.policy must be a mapping")
                else:
                    for field in sorted(set(policy) - _SAFE_POLICY_FIELDS):
                        errors.append(f"unsupported value-derived policy field for settings.{key}: {field}")
    for index, rule in enumerate(schema.get("runtime_rules", []) or []):
        if not isinstance(rule, dict):
            errors.append(f"runtime_rules[{index}] must be a mapping")
            continue
        for field in sorted(set(rule) - _RUNTIME_RULE_FIELDS):
            errors.append(f"unsupported runtime_rules[{index}] field: {field}")
        for required in ("id", "kind", "operator", "severity", "required", "source_refs"):
            if required not in rule:
                errors.append(f"runtime_rules[{index}] missing required field: {required}")
        operator = rule.get("operator")
        if operator not in _RUNTIME_OPERATORS:
            errors.append(f"unsupported runtime_rules[{index}] operator: {operator}")
        if not isinstance(rule.get("required", True), bool):
            errors.append(f"runtime_rules[{index}].required must be a boolean")
        if not isinstance(rule.get("source_refs", []), list):
            errors.append(f"runtime_rules[{index}].source_refs must be a list")
    return errors


def load_schema(schema_path: str) -> dict[str, Any]:
    """Load a single component schema file.

    Returns the parsed schema dict with a 'settings' key, or empty dict on failure.
    """
    if not os.path.isfile(schema_path):
        return {}
    try:
        import yaml  # type: ignore[import-untyped]
        with open(schema_path, "r", encoding="utf-8") as f:
            data = yaml.safe_load(f)
        if not isinstance(data, dict):
            return {}
        return data
    except ImportError:
        # JSON fallback
        try:
            with open(schema_path, "r", encoding="utf-8") as f:
                return json.load(f)
        except Exception:
            return {}
    except Exception:
        return {}


def load_schema_registry(
    schema_dir: str | None = None,
    schema_file: str | None = None,
    component: str | None = None,
) -> dict[str, dict[str, Any]]:
    """Load schema registry â€” returns {component_name: schema_dict}.

    Priority:
    1. If schema_file is specified, load it for the given component.
    2. If schema_dir is specified, load <component>.schema.yaml from it.
    3. Return empty registry if nothing found.
    """
    registry: dict[str, dict[str, Any]] = {}

    if schema_file:
        schema = load_schema(schema_file)
        if schema:
            comp = component or os.path.basename(schema_file).split(".")[0]
            registry[comp] = schema
        return registry

    if schema_dir and os.path.isdir(schema_dir):
        if component:
            # Load specific component schema
            for ext in (".schema.yaml", ".schema.yml", ".schema.json"):
                path = os.path.join(schema_dir, f"{component}{ext}")
                if os.path.isfile(path):
                    schema = load_schema(path)
                    if schema:
                        registry[component] = schema
                    break
        else:
            # Load all schema files
            for fname in sorted(os.listdir(schema_dir)):
                if fname.endswith((".schema.yaml", ".schema.yml", ".schema.json")):
                    comp_name = fname.split(".schema.")[0]
                    schema = load_schema(os.path.join(schema_dir, fname))
                    if schema:
                        registry[comp_name] = schema

    return registry


def get_schema_entry(
    schema: dict[str, Any], key: str,
) -> dict[str, Any]:
    """Get schema entry for a key, falling back to defaults if not found."""
    settings = schema.get("settings", {})
    if key in settings:
        entry = settings[key]
        # Ensure required fields have defaults
        entry.setdefault("severity", "warning")
        entry.setdefault("compare_mode", "exact")
        entry.setdefault("required", True)
        if "review_needed" not in entry and "need_review" in entry:
            entry["review_needed"] = bool(entry.get("need_review"))
        entry.setdefault("review_needed", False)
        return entry
    return dict(_SCHEMA_FALLBACK)


# ---------------------------------------------------------------------------
# Compare Modes
# ---------------------------------------------------------------------------


def _apply_env_tokens(value: str, env_tokens: list[dict[str, str]]) -> str:
    """Apply environment token substitutions to a value for template comparison."""
    result = value
    for token in env_tokens:
        pattern = token.get("pattern", "")
        placeholder = token.get("placeholder", "{ENV}")
        if pattern:
            try:
                result = re.sub(pattern, placeholder, result)
            except re.error:
                pass
    return result


def _unwrap_safe_value(val: Any) -> tuple[Any, str | None]:
    """Unwrap a hash-backed value dict to (display_value, value_hash).

    Returns the original val and None hash if not a supported wrapper.
    """
    if isinstance(val, dict) and val.get("_type") in {"safe_value", "redacted_config_body"}:
        return val.get("value", ""), val.get("value_hash")
    return val, None


def _value_redaction_reason(*values: Any) -> str:
    for value in values:
        if _is_redacted_config_body(value):
            return str(value.get("redaction_reason") or "ConfigMap body redacted")
    return ""


def _configmap_value_preview(value: Any) -> str:
    """Return a safe display string for a ConfigMap value wrapper."""
    if _is_redacted_config_body(value):
        h = str(value.get("value_hash", ""))
        suffix = f" [{h[:19]}]" if h.startswith("sha256:") else ""
        return f"{_REDACTED_CONFIG_BODY_PLACEHOLDER}{suffix}"
    if isinstance(value, dict) and value.get("_type") == "safe_value":
        return _safe_value_preview(str(value.get("value", "")))
    return _safe_value_preview(str(value))


def compare_exact(
    source_val: Any, target_val: Any, schema_entry: dict[str, Any],
    *, src_env: str = "", tgt_env: str = "", key: str = "",
) -> dict[str, Any]:
    """Compare two values in 'exact' mode.

    Returns finding metadata (difference_type, message, etc.) or None if pass.
    """
    # Unwrap safe_value entries
    s_raw, s_hash = _unwrap_safe_value(source_val)
    t_raw, t_hash = _unwrap_safe_value(target_val)

    # If both have hashes, use hash comparison (handles truncated values correctly)
    if s_hash and t_hash:
        if s_hash == t_hash:
            return {"difference_type": "pass"}
        result = {
            "difference_type": "exact_mismatch",
            "message": f"Key '{key}' value differs between '{src_env}' and '{tgt_env}'",
            "source_value_hash": s_hash,
            "target_value_hash": t_hash,
        }
        redaction_reason = _value_redaction_reason(source_val, target_val)
        if redaction_reason:
            result["value_redacted"] = True
            result["redaction_reason"] = redaction_reason
        return result

    # Normalize to string for comparison
    s_str = str(s_raw) if s_raw is not None else ""
    t_str = str(t_raw) if t_raw is not None else ""

    if s_str == t_str:
        return {"difference_type": "pass"}

    return {
        "difference_type": "exact_mismatch",
        "message": f"Key '{key}' value differs between '{src_env}' and '{tgt_env}'",
    }


def compare_template(
    source_val: Any, target_val: Any, schema_entry: dict[str, Any],
    *, src_env: str = "", tgt_env: str = "", key: str = "",
) -> dict[str, Any]:
    """Compare two values in 'template' mode â€” applies env_tokens before comparison."""
    env_tokens = schema_entry.get("env_tokens", [])

    # Unwrap safe_value entries
    s_raw, _ = _unwrap_safe_value(source_val)
    t_raw, _ = _unwrap_safe_value(target_val)

    s_str = str(s_raw) if s_raw is not None else ""
    t_str = str(t_raw) if t_raw is not None else ""

    s_normalized = _apply_env_tokens(s_str, env_tokens)
    t_normalized = _apply_env_tokens(t_str, env_tokens)

    if s_normalized == t_normalized:
        return {"difference_type": "pass"}

    return {
        "difference_type": "template_mismatch",
        "message": (
            f"Key '{key}' differs after template normalization between '{src_env}' and '{tgt_env}'"
        ),
    }


def compare_pattern(
    source_val: Any, target_val: Any, schema_entry: dict[str, Any],
    *, src_env: str = "", tgt_env: str = "", key: str = "",
) -> dict[str, Any]:
    """Compare in 'pattern' mode â€” validates each value independently against regex."""
    pattern = schema_entry.get("pattern", "")
    if not pattern:
        return {"difference_type": "pass"}

    # Unwrap safe_value entries
    s_raw, _ = _unwrap_safe_value(source_val)
    t_raw, _ = _unwrap_safe_value(target_val)

    def _matches_truncated_pem(candidate: Any) -> bool:
        """Validate truncated certificate fragments without requiring END CERTIFICATE marker."""
        if not isinstance(candidate, dict) or candidate.get("_type") != "safe_value":
            return False
        if not bool(candidate.get("value_truncated", False)):
            return False
        if "BEGIN CERTIFICATE" not in pattern or "END CERTIFICATE" not in pattern:
            return False
        raw = candidate.get("value")
        if not isinstance(raw, str):
            return False
        normalized = raw.replace("\\r\\n", "\n").replace("\\n", "\n").replace("\r\n", "\n")
        if not normalized.startswith("-----BEGIN CERTIFICATE-----"):
            return False
        if "-----END CERTIFICATE-----" in normalized:
            return False
        tail = normalized[len("-----BEGIN CERTIFICATE-----"):]
        if not re.match(r"\r?\n", tail):
            return False
        body = re.sub(r"[\r\n\s]", "", tail)
        if len(body) < 50:
            return False
        return re.fullmatch(r"[A-Za-z0-9+/=]+", body) is not None

    try:
        pat = re.compile(pattern)
    except re.error:
        return {"difference_type": "pass"}  # invalid regex, skip

    def _pattern_candidates(original: Any, raw: Any) -> list[str]:
        candidates = [str(raw) if raw is not None else ""]
        if isinstance(original, dict) and original.get("_type") == "safe_value":
            candidates.append(_safe_value_preview(str(original.get("value", ""))))
        return candidates

    src_ok = any(bool(pat.search(candidate)) for candidate in _pattern_candidates(source_val, s_raw))
    tgt_ok = any(bool(pat.search(candidate)) for candidate in _pattern_candidates(target_val, t_raw))
    src_ok = src_ok or _matches_truncated_pem(source_val)
    tgt_ok = tgt_ok or _matches_truncated_pem(target_val)
    source_status = "pass" if src_ok else "fail"
    target_status = "pass" if tgt_ok else "fail"

    if src_ok and tgt_ok:
        return {
            "difference_type": "pass",
            "source_pattern_status": source_status,
            "target_pattern_status": target_status,
        }

    parts = []
    if not src_ok:
        parts.append(f"source ({src_env}) fails pattern")
    if not tgt_ok:
        parts.append(f"target ({tgt_env}) fails pattern")

    return {
        "difference_type": "pattern_mismatch",
        "message": f"Key '{key}': {'; '.join(parts)} (pattern: {pattern})",
        "source_pattern_status": source_status,
        "target_pattern_status": target_status,
    }


def compare_policy(
    source_val: Any, target_val: Any, schema_entry: dict[str, Any],
    *, src_env: str = "", tgt_env: str = "", key: str = "",
) -> dict[str, Any]:
    """Validate safe, non-secret structural values against an explicit policy.

    Secret values are never available to this function. Supported policy fields
    are ``allowed_values`` and ``pattern``; unsupported policy fields are
    intentionally ignored rather than deriving data from a value.
    """
    policy = schema_entry.get("policy", {})
    if not policy:
        return {"difference_type": "pass"}
    allowed_values = {str(item) for item in policy.get("allowed_values", [])}
    pattern = str(policy.get("pattern", ""))
    try:
        compiled = re.compile(pattern) if pattern else None
    except re.error:
        compiled = None
    failures: list[str] = []
    statuses: dict[str, str] = {"source": "pass", "target": "pass"}
    for label, raw in (("source", source_val), ("target", target_val)):
        value, _ = _unwrap_safe_value(raw)
        if isinstance(raw, dict) and raw.get("value_redacted"):
            continue
        if value is None:
            continue
        value_text = str(value)
        if allowed_values and value_text not in allowed_values:
            failures.append(f"{label}: value is not in allowed_values")
            statuses[label] = "fail"
        if compiled and not compiled.search(value_text):
            failures.append(f"{label}: value does not match policy pattern")
            statuses[label] = "fail"
    if not failures:
        return {
            "difference_type": "pass",
            "source_policy_status": statuses["source"],
            "target_policy_status": statuses["target"],
        }
    return {
        "difference_type": "policy_mismatch",
        "message": f"Key '{key}' fails its safe structural policy",
        "policy_failures": failures,
        "source_policy_status": statuses["source"],
        "target_policy_status": statuses["target"],
        "value_redacted": True,
        "redaction_reason": "policy validation",
    }


def run_compare_mode(
    compare_mode: str, source_val: Any, target_val: Any, schema_entry: dict[str, Any],
    *, src_env: str = "", tgt_env: str = "", key: str = "",
) -> dict[str, Any]:
    """Dispatch comparison to the appropriate compare mode."""
    if compare_mode == "template":
        return compare_template(source_val, target_val, schema_entry, src_env=src_env, tgt_env=tgt_env, key=key)
    elif compare_mode == "pattern":
        return compare_pattern(source_val, target_val, schema_entry, src_env=src_env, tgt_env=tgt_env, key=key)
    elif compare_mode == "policy":
        return compare_policy(source_val, target_val, schema_entry, src_env=src_env, tgt_env=tgt_env, key=key)
    elif compare_mode == "ignore":
        # ignore means no comparison. Callers suppress the finding instead of
        # evaluating pattern/template/policy logic.
        return {"difference_type": "ignored"}
    else:  # "exact" or unknown
        return compare_exact(source_val, target_val, schema_entry, src_env=src_env, tgt_env=tgt_env, key=key)


# ---------------------------------------------------------------------------
# Structured Finding Construction
# ---------------------------------------------------------------------------


def _diff_entry(
    severity: str, category: str, message: str,
    source_val: Any = None, target_val: Any = None, *,
    direction: str = "changed", component: str = "", namespace: str = "",
    resource_name: str = "", source_environment: str = "", target_environment: str = "",
    area: str = "", key_path: str = "", difference_type: str = "",
    classification_reason: str = "", value_redacted: bool = False,
    redaction_reason: str = "", compare_mode: str = "",
    schema_severity: str = "", schema_notes: str = "", review_needed: bool = False,
) -> dict[str, Any]:
    """Create a single structured finding with full context."""
    resolved_area = area or _CATEGORY_TO_AREA.get(category, AREA_METADATA)
    resolved_diff_type = difference_type or _DIRECTION_TO_DIFF_TYPE.get(direction, "metadata_difference")
    resolved_resource_type = _CATEGORY_TO_KUBECTL_RESOURCE.get(category, category.lower())

    entry: dict[str, Any] = {
        "severity": severity,
        "category": category,
        "resource_type": resolved_resource_type,
        "area": resolved_area,
        "direction": direction,
        "difference_type": resolved_diff_type,
        "component": component,
        "namespace": namespace,
        "resource_name": resource_name,
        "key": key_path,
        "source_environment": source_environment,
        "target_environment": target_environment,
        "message": message,
        "classification_reason": classification_reason,
        "value_redacted": value_redacted,
        "compare_mode": compare_mode or "exact",
        "review_needed": review_needed,
    }
    if key_path:
        entry["key_path"] = key_path
    if redaction_reason:
        entry["redaction_reason"] = redaction_reason
    if source_val is not None:
        entry["source_value"] = source_val
    if target_val is not None:
        entry["target_value"] = target_val
    if schema_severity:
        entry["schema_severity"] = schema_severity
    if schema_notes:
        entry["schema_notes"] = schema_notes
    entry["difference_types"] = _map_internal_difference_types(entry)
    return entry


def _assign_finding_ids(findings: list[dict[str, Any]]) -> None:
    """Assign sequential finding IDs (F0001, F0002, â€¦)."""
    for i, f in enumerate(findings, 1):
        f["finding_id"] = f"F{i:04d}"


# ---------------------------------------------------------------------------
# Comparison Logic â€” Resource-Level
# ---------------------------------------------------------------------------


def _litellm_contract_finding(
    severity: str, category: str, message: str, *, key_path: str,
    source_val: Any = None, target_val: Any = None,
    difference_type: str = "contract_mismatch", classification_reason: str = "",
    **ctx: Any,
) -> dict[str, Any]:
    return _diff_entry(
        severity, category, message,
        source_val=source_val, target_val=target_val,
        direction="mismatch", difference_type=difference_type,
        key_path=key_path, classification_reason=classification_reason,
        **ctx,
    )


def _runtime_probe_matches(container: dict[str, Any] | None, probe_key: str, *, path: str, port: int) -> bool:
    probe = (container or {}).get(probe_key, {}) or {}
    http_get = probe.get("http_get", {}) if isinstance(probe, dict) else {}
    return http_get.get("path") == path and _to_int_port(http_get.get("port")) == port


def _runtime_has_mount(container: dict[str, Any] | None, name: str, path: str, *, read_only: bool | None = None) -> bool:
    for mount in (container or {}).get("volume_mounts", []) or []:
        if mount.get("name") == name and mount.get("mount_path") == path:
            return read_only is None or bool(mount.get("read_only")) == read_only
    return False


def _runtime_env(container: dict[str, Any] | None) -> dict[str, Any]:
    return {str(item.get("name", "")): item for item in (container or {}).get("env", []) or []}


def _runtime_resource(kubernetes: dict[str, Any], rule: dict[str, Any]) -> dict[str, Any] | None:
    """Resolve a schema runtime-rule resource from a normalized snapshot."""
    kind = str(rule.get("kind", ""))
    if kind == "Namespace":
        return kubernetes.get("namespace") if isinstance(kubernetes.get("namespace"), dict) else None
    collection = {
        "Deployment": "deployments", "ServiceAccount": "serviceaccounts",
        "ConfigMap": "configmaps", "Service": "services", "Secret": "secrets",
        "StatefulSet": "statefulsets", "PVC": "pvc",
    }.get(kind, "")
    if not collection:
        return None
    name = str(rule.get("name", ""))
    name_pattern = str(rule.get("name_pattern", ""))
    for item in kubernetes.get(collection, []) or []:
        if not isinstance(item, dict):
            continue
        item_name = str(item.get("name", ""))
        if name and item_name == name:
            return item
        if name_pattern and re.fullmatch(name_pattern, item_name):
            return item
    return None


def _runtime_container(resource: dict[str, Any] | None, name: str) -> dict[str, Any] | None:
    return _find_named_container((resource or {}).get("container_specs", []), name)


def _runtime_field(value: Any, field: str) -> Any:
    """Resolve a dotted field from normalized, schema-safe runtime metadata."""
    current = value
    for part in str(field or "").split("."):
        if not part:
            continue
        if not isinstance(current, dict) or part not in current:
            return None
        current = current[part]
    return current


def _runtime_rule_value(resource: dict[str, Any] | None, rule: dict[str, Any]) -> Any:
    selected: Any = resource
    if rule.get("container"):
        selected = _runtime_container(resource, str(rule.get("container", "")))
    return _runtime_field(selected, str(rule.get("field", "")))


def _runtime_value_matches(value: Any, rule: dict[str, Any]) -> bool:
    if "expected" in rule:
        return value == rule.get("expected")
    if value is None:
        return False
    return bool(re.fullmatch(str(rule.get("pattern", "")), str(value)))


def _runtime_configmap_plain_value(resource: dict[str, Any], key: str) -> str | None:
    value = (resource.get("values") or {}).get(key)
    if isinstance(value, dict):
        if value.get("value_redacted"):
            return None
        value = value.get("value")
    return None if value is None else str(value)


def _runtime_rule_passes(kubernetes: dict[str, Any], rule: dict[str, Any]) -> bool:
    """Evaluate one declarative structural rule without exposing value data."""
    operator = str(rule.get("operator", ""))
    resource = _runtime_resource(kubernetes, rule)
    if operator == "resource_exists":
        return resource is not None
    if resource is None:
        return False
    if operator == "field_matches":
        return _runtime_value_matches(
            _runtime_field(resource, str(rule.get("field", ""))), rule,
        )
    if operator == "field_contains":
        value = _runtime_field(resource, str(rule.get("field", "")))
        return isinstance(value, list) and rule.get("expected") in value
    if operator == "annotation_shape":
        annotation = (resource.get("annotations") or {}).get(str(rule.get("annotation", "")), {})
        return isinstance(annotation, dict) and annotation.get("shape") == rule.get("expected")
    if operator == "key_present":
        return str(rule.get("key", "")) in (resource.get("keys") or [])
    if operator == "containers_present":
        names = {str(c.get("name", "")) for c in resource.get("container_specs", []) or []}
        return set(rule.get("containers", [])) <= names
    if operator == "container_tokens":
        container = _runtime_container(resource, str(rule.get("container", "")))
        return bool(container) and set(rule.get("command_tokens", [])) <= set(container.get("command_tokens", [])) and set(rule.get("arg_tokens", [])) <= set(container.get("arg_tokens", []))
    if operator == "env_matches":
        container = _runtime_container(resource, str(rule.get("container", "")))
        env = _runtime_env(container)
        entry = env.get(str(rule.get("env", "")), {})
        return bool(entry and re.fullmatch(str(rule.get("pattern", "")), str(entry.get("value", ""))))
    if operator == "env_present":
        container = _runtime_container(resource, str(rule.get("container", "")))
        entry = _runtime_env(container).get(str(rule.get("env", "")), {})
        if not entry:
            return False
        if "secret_ref_present" in rule:
            return bool(entry.get("secret_ref_present")) == bool(rule.get("secret_ref_present"))
        return True
    if operator == "env_from_configmap":
        container = _runtime_container(resource, str(rule.get("container", "")))
        return str(rule.get("config_map", "")) in ((container or {}).get("config_map_refs", []) or [])
    if operator == "container_field_matches":
        return _runtime_value_matches(_runtime_rule_value(resource, rule), rule)
    if operator == "container_port":
        container = _runtime_container(resource, str(rule.get("container", "")))
        if not _container_has_port(
            container, expected_port=int(rule.get("port", 0)),
            expected_name=str(rule.get("port_name", "")),
        ):
            return False
        expected_protocol = str(rule.get("protocol", "")).upper()
        if not expected_protocol:
            return True
        return any(
            _to_int_port(port.get("container_port")) == int(rule.get("port", 0))
            and (not rule.get("port_name") or port.get("name") == rule.get("port_name"))
            and str(port.get("protocol", "TCP")).upper() == expected_protocol
            for port in (container or {}).get("ports", []) or []
        )
    if operator == "http_probe":
        container = _runtime_container(resource, str(rule.get("container", "")))
        probe = (container or {}).get(str(rule.get("probe", "")), {}) or {}
        http_get = probe.get("http_get", {}) if isinstance(probe, dict) else {}
        return http_get.get("path") == rule.get("path") and _to_int_port(http_get.get("port")) == int(rule.get("port", 0))
    if operator == "exec_probe":
        container = _runtime_container(resource, str(rule.get("container", "")))
        probe = (container or {}).get(str(rule.get("probe", "")), {}) or {}
        exec_probe = probe.get("exec", {}) if isinstance(probe, dict) else {}
        command_text = " ".join(str(token) for token in (exec_probe.get("command", []) or []))
        return bool(command_text) and all(str(token) in command_text for token in (rule.get("tokens", []) or []))
    if operator == "container_mount":
        container = _runtime_container(resource, str(rule.get("container", "")))
        return _runtime_has_mount(container, str(rule.get("volume", "")), str(rule.get("mount_path", "")), read_only=rule.get("read_only"))
    if operator == "volume":
        for volume in resource.get("volume_refs", []) or []:
            if volume.get("name") != rule.get("volume_name"):
                continue
            field = str(rule.get("field", ""))
            return volume.get(field) == rule.get("expected")
        return False
    if operator == "service_contract":
        ports = resource.get("ports", []) or []
        return (
            resource.get("type") == rule.get("service_type")
            and resource.get("selector") == rule.get("selector")
            and ("headless" not in rule or (not bool(resource.get("has_cluster_ip"))) == bool(rule.get("headless")))
            and any(
                _to_int_port(p.get("port")) == int(rule.get("port", 0))
                and _to_int_port(p.get("target_port")) == int(rule.get("target_port", 0))
                and (not rule.get("port_name") or p.get("name") == rule.get("port_name"))
                and (not rule.get("protocol") or str(p.get("protocol", "TCP")).upper() == str(rule.get("protocol")).upper())
                for p in ports
            )
        )
    if operator == "service_port":
        expected_port = _to_int_port(rule.get("port"))
        if expected_port is None:
            return False
        expected_target = rule.get("target_port")
        expected_name = str(rule.get("port_name", ""))
        expected_protocol = str(rule.get("protocol", "TCP")).upper()
        for port in resource.get("ports", []) or []:
            if _to_int_port(port.get("port")) != expected_port:
                continue
            if expected_name and str(port.get("name", "")) != expected_name:
                continue
            if str(port.get("protocol", "TCP")).upper() != expected_protocol:
                continue
            if expected_target is None:
                return True
            actual_target = port.get("target_port")
            if _to_int_port(expected_target) is not None:
                if _to_int_port(actual_target) == _to_int_port(expected_target):
                    return True
            elif str(actual_target) == str(expected_target):
                return True
        return False
    if operator == "secret_metadata":
        return resource.get("type") == rule.get("secret_type") and str(rule.get("key", "")) in (resource.get("keys") or [])
    if operator == "configmap_value_pattern":
        value = _runtime_configmap_plain_value(resource, str(rule.get("key", "")))
        return value is not None and bool(re.fullmatch(str(rule.get("pattern", "")), value))
    if operator == "field_compare":
        # Evaluated across source and target by evaluate_runtime_rules().
        return True
    return False


def evaluate_runtime_rules(
    source_kubernetes: dict[str, Any], target_kubernetes: dict[str, Any], schema: dict[str, Any], *,
    component: str, namespace: str, src_env: str, tgt_env: str,
    namespace_rules_only: bool = False,
) -> list[dict[str, Any]]:
    """Execute schema-declared structural runtime rules for any component."""
    findings: list[dict[str, Any]] = []
    for rule in schema.get("runtime_rules", []) or []:
        if not isinstance(rule, dict):
            continue
        if namespace_rules_only and rule.get("kind") != "Namespace":
            continue
        if rule.get("namespace") and str(rule["namespace"]) != namespace:
            continue
        source_resource = _runtime_resource(source_kubernetes, rule)
        target_resource = _runtime_resource(target_kubernetes, rule)
        if (
            rule.get("kind") == "Namespace"
            and rule.get("field") == "exists"
            and bool((source_resource or {}).get("exists"))
            and not bool((target_resource or {}).get("exists"))
        ):
            # compare_snapshots emits the source-only namespace finding and
            # applies this rule's severity to it, avoiding a duplicate finding.
            continue
        required = bool(rule.get("required", True))
        source_value: Any = None
        target_value: Any = None
        if rule.get("operator") == "field_compare":
            source_value = _runtime_rule_value(source_resource, rule)
            target_value = _runtime_rule_value(target_resource, rule)
            source_ok = (source_resource is None and not required) or source_value is not None
            target_ok = (target_resource is None and not required) or target_value is not None
            values_match = source_ok and target_ok and source_value == target_value
            if values_match:
                continue
        else:
            source_ok = (source_resource is None and not required) or _runtime_rule_passes(source_kubernetes, rule)
            target_ok = (target_resource is None and not required) or _runtime_rule_passes(target_kubernetes, rule)
        if rule.get("operator") != "field_compare" and source_ok and target_ok:
            continue
        finding = _diff_entry(
            str(rule.get("severity", SEVERITY_WARNING)), str(rule.get("kind", "Metadata")),
            str(rule.get("message", rule.get("id", "Runtime contract failed"))),
            source_val=source_value if rule.get("operator") == "field_compare" else source_ok,
            target_val=target_value if rule.get("operator") == "field_compare" else target_ok,
            direction="mismatch", difference_type="contract_mismatch",
            component=component, namespace=namespace, resource_name=str(rule.get("name", "")),
            source_environment=src_env, target_environment=tgt_env, key_path=str(rule.get("id", "runtime_rule")),
            classification_reason="Schema runtime structural contract", compare_mode="exact",
        )
        if rule.get("source_refs"):
            finding["terraform_references"] = _normalize_schema_references(rule)
        findings.append(finding)
    return findings


def _compare_litellm_deployment_contract(
    src: dict[str, Any], tgt: dict[str, Any], *,
    src_env: str, tgt_env: str, component: str, namespace: str,
) -> list[dict[str, Any]]:
    diffs: list[dict[str, Any]] = []
    ctx = dict(component=component, namespace=namespace, resource_name="litellm",
               source_environment=src_env, target_environment=tgt_env)

    src_images = sorted(src.get("images", []))
    tgt_images = sorted(tgt.get("images", []))
    if src_images != tgt_images:
        src_allowed = all(_litellm_allowed_image(i) for i in src_images)
        tgt_allowed = all(_litellm_allowed_image(i) for i in tgt_images)
        reason = (
            "LiteLLM image repositories are allowed but differ by environment"
            if src_allowed and tgt_allowed
            else "LiteLLM image should use an allowed official or custom repository"
        )
        diffs.append(_litellm_contract_finding(
            SEVERITY_WARNING, "Deployment",
            f"LiteLLM Deployment image differs between '{src_env}' and '{tgt_env}'",
            key_path="litellm.deployment.image_policy",
            source_val=src_images, target_val=tgt_images,
            difference_type="metadata_difference",
            classification_reason=reason,
            **ctx,
        ))

    src_ready = src.get("ready_replicas", 0) or 0
    tgt_ready = tgt.get("ready_replicas", 0) or 0
    if src_ready < 1 or tgt_ready < 1:
        sev = SEVERITY_CRITICAL if src_ready >= 1 and tgt_ready < 1 else SEVERITY_WARNING
        diffs.append(_litellm_contract_finding(
            sev, "Deployment",
            "LiteLLM Deployment should have at least one ready replica in each environment",
            key_path="litellm.deployment.ready",
            source_val=src_ready, target_val=tgt_ready,
            classification_reason="LiteLLM app availability requires ready replicas",
            **ctx,
        ))

    src_container = _find_litellm_container(src.get("container_specs", []) or [])
    tgt_container = _find_litellm_container(tgt.get("container_specs", []) or [])
    if src.get("container_specs") or tgt.get("container_specs"):
        if not src_container or not tgt_container:
            diffs.append(_litellm_contract_finding(
                SEVERITY_WARNING, "Deployment",
                "LiteLLM Deployment should define a container named 'litellm' in both environments",
                key_path="litellm.deployment.container",
                source_val=bool(src_container), target_val=bool(tgt_container),
                classification_reason="LiteLLM runtime contract expects a litellm application container",
                **ctx,
            ))
        else:
            src_port_ok = _container_has_port(src_container, expected_port=4000, expected_name="http")
            tgt_port_ok = _container_has_port(tgt_container, expected_port=4000, expected_name="http")
            if not src_port_ok or not tgt_port_ok:
                diffs.append(_litellm_contract_finding(
                    SEVERITY_WARNING, "Deployment",
                    "LiteLLM container should expose port 4000/TCP",
                    key_path="litellm.deployment.container_port",
                    source_val=src_container.get("ports", []), target_val=tgt_container.get("ports", []),
                    classification_reason="LiteLLM service and ingress route to the app on port 4000",
                    **ctx,
                ))

            src_mount_ok = _litellm_has_config_mount(src_container)
            tgt_mount_ok = _litellm_has_config_mount(tgt_container)
            if src_mount_ok is not None and tgt_mount_ok is not None and (not src_mount_ok or not tgt_mount_ok):
                diffs.append(_litellm_contract_finding(
                    SEVERITY_WARNING, "Deployment",
                    "LiteLLM config file should be mounted at /etc/litellm/config.yaml",
                    key_path="litellm.deployment.config_mount",
                    source_val=src_mount_ok, target_val=tgt_mount_ok,
                    classification_reason="LiteLLM Helm config is expected to be available at the runtime config path",
                    **ctx,
                ))

            src_resources_ok = _litellm_has_resources(src_container)
            tgt_resources_ok = _litellm_has_resources(tgt_container)
            if src_resources_ok is not None and tgt_resources_ok is not None and (not src_resources_ok or not tgt_resources_ok):
                diffs.append(_litellm_contract_finding(
                    SEVERITY_WARNING, "Deployment",
                    "LiteLLM container resources should include both requests and limits",
                    key_path="litellm.deployment.resources",
                    source_val=src_container.get("resources", {}), target_val=tgt_container.get("resources", {}),
                    classification_reason="Terraform sets LiteLLM resource requests and limits through Helm values",
                    **ctx,
                ))

    return diffs


def _compare_litellm_hpa_contract(
    hpa: dict[str, Any], *, side: str, env_name: str, src_env: str, tgt_env: str, namespace: str,
) -> list[dict[str, Any]]:
    reasons = _litellm_hpa_broken_reasons(hpa)
    if not reasons:
        return []
    source_val = reasons if side == "source" else None
    target_val = reasons if side == "target" else None
    return [_diff_entry(
        SEVERITY_WARNING, "HPA",
        f"LiteLLM HPA in '{env_name}' should have valid replica bounds and active scaling conditions",
        source_val=source_val, target_val=target_val,
        direction="mismatch", difference_type="contract_mismatch",
        component="litellm", namespace=namespace, resource_name="litellm",
        source_environment=src_env, target_environment=tgt_env,
        key_path="litellm.hpa.health",
        classification_reason="LiteLLM HPA is optional, but when present it should be healthy",
    )]


def _compare_litellm_cross_resource_contracts(
    src_k8s: dict[str, Any], tgt_k8s: dict[str, Any], *,
    src_env: str, tgt_env: str, component: str, namespace: str,
) -> list[dict[str, Any]]:
    diffs: list[dict[str, Any]] = []
    ctx = dict(component=component, namespace=namespace, resource_name="litellm",
               source_environment=src_env, target_environment=tgt_env)
    src_deploy = _find_litellm_named_resource(src_k8s.get("deployments", []))
    tgt_deploy = _find_litellm_named_resource(tgt_k8s.get("deployments", []))
    if src_deploy and tgt_deploy:
        diffs.extend(_compare_litellm_deployment_contract(
            src_deploy, tgt_deploy, src_env=src_env, tgt_env=tgt_env,
            component=component, namespace=namespace,
        ))

    src_container = _find_litellm_container((src_deploy or {}).get("container_specs", []) or [])
    tgt_container = _find_litellm_container((tgt_deploy or {}).get("container_specs", []) or [])
    src_ports = _container_port_map(src_container)
    tgt_ports = _container_port_map(tgt_container)
    src_service = _find_litellm_named_resource(src_k8s.get("services", []))
    tgt_service = _find_litellm_named_resource(tgt_k8s.get("services", []))
    if src_service and tgt_service:
        src_type_ok = str(src_service.get("type", "")).upper() in {"CLUSTERIP", "NODEPORT"}
        tgt_type_ok = str(tgt_service.get("type", "")).upper() in {"CLUSTERIP", "NODEPORT"}
        if not src_type_ok or not tgt_type_ok:
            diffs.append(_litellm_contract_finding(
                SEVERITY_WARNING, "Service",
                "LiteLLM Service should use ClusterIP or NodePort",
                key_path="litellm.service.type",
                source_val=src_service.get("type", ""), target_val=tgt_service.get("type", ""),
                classification_reason="NodePort is acceptable for ALB mode; ClusterIP is acceptable for internal/nginx routing",
                **ctx,
            ))
        src_port_ok = _litellm_service_port_ok(src_service, src_ports)
        tgt_port_ok = _litellm_service_port_ok(tgt_service, tgt_ports)
        if not src_port_ok or not tgt_port_ok:
            diffs.append(_litellm_contract_finding(
                SEVERITY_WARNING, "Service",
                "LiteLLM Service should expose port 4000/TCP and target the LiteLLM app port",
                key_path="litellm.service.port",
                source_val=src_service.get("ports", []), target_val=tgt_service.get("ports", []),
                classification_reason="LiteLLM runtime traffic is expected on service port 4000",
                **ctx,
            ))
        selector_keys = ("app.kubernetes.io/name", "app", "app.kubernetes.io/instance")
        src_selector_ok = any(_litellm_label_value(src_service.get("selector", {}).get(k)) for k in selector_keys)
        tgt_selector_ok = any(_litellm_label_value(tgt_service.get("selector", {}).get(k)) for k in selector_keys)
        if not src_selector_ok or not tgt_selector_ok:
            diffs.append(_litellm_contract_finding(
                SEVERITY_WARNING, "Service",
                "LiteLLM Service selector should target LiteLLM app labels",
                key_path="litellm.service.selector",
                source_val=src_service.get("selector", {}), target_val=tgt_service.get("selector", {}),
                classification_reason="Service selector should route traffic to LiteLLM pods",
                **ctx,
            ))

    src_endpoint = _find_litellm_named_resource(src_k8s.get("endpoints", []))
    tgt_endpoint = _find_litellm_named_resource(tgt_k8s.get("endpoints", []))
    if src_endpoint and tgt_endpoint:
        src_ready_ok = (src_endpoint.get("ready_addresses_count", 0) or 0) >= 1
        tgt_ready_ok = (tgt_endpoint.get("ready_addresses_count", 0) or 0) >= 1
        src_endpoint_port_ok = _litellm_endpoint_port_ok(src_endpoint)
        tgt_endpoint_port_ok = _litellm_endpoint_port_ok(tgt_endpoint)
        if not src_ready_ok or not tgt_ready_ok or not src_endpoint_port_ok or not tgt_endpoint_port_ok:
            diffs.append(_litellm_contract_finding(
                SEVERITY_WARNING, "Endpoint",
                "LiteLLM Endpoint should have at least one ready address and expose port 4000",
                key_path="litellm.endpoint.health",
                source_val={"ready": src_endpoint.get("ready_addresses_count", 0), "ports": src_endpoint.get("ports", [])},
                target_val={"ready": tgt_endpoint.get("ready_addresses_count", 0), "ports": tgt_endpoint.get("ports", [])},
                classification_reason="LiteLLM service must have ready backend endpoints",
                **ctx,
            ))

    src_ingress = _find_litellm_named_resource(src_k8s.get("ingresses", []))
    tgt_ingress = _find_litellm_named_resource(tgt_k8s.get("ingresses", []))
    if src_ingress and tgt_ingress:
        src_class_ok = src_ingress.get("ingress_class") == "alb"
        tgt_class_ok = tgt_ingress.get("ingress_class") == "alb"
        if not src_class_ok or not tgt_class_ok:
            diffs.append(_litellm_contract_finding(
                SEVERITY_WARNING, "Ingress",
                "LiteLLM Ingress should use class 'alb'",
                key_path="litellm.ingress.class",
                source_val=src_ingress.get("ingress_class", ""), target_val=tgt_ingress.get("ingress_class", ""),
                classification_reason="LiteLLM Helm ingress uses ALB class for direct ALB mode",
                **ctx,
            ))
        src_path_ok = "/" in (src_ingress.get("paths", []) or [])
        tgt_path_ok = "/" in (tgt_ingress.get("paths", []) or [])
        if not src_path_ok or not tgt_path_ok:
            diffs.append(_litellm_contract_finding(
                SEVERITY_WARNING, "Ingress",
                "LiteLLM Ingress should include path '/'",
                key_path="litellm.ingress.path",
                source_val=src_ingress.get("paths", []), target_val=tgt_ingress.get("paths", []),
                classification_reason="LiteLLM ALB ingress should route the root path to the service",
                **ctx,
            ))
        src_backend_ok = _litellm_ingress_backend_ok(src_ingress)
        tgt_backend_ok = _litellm_ingress_backend_ok(tgt_ingress)
        if src_backend_ok is not None and tgt_backend_ok is not None and (not src_backend_ok or not tgt_backend_ok):
            diffs.append(_litellm_contract_finding(
                SEVERITY_WARNING, "Ingress",
                "LiteLLM Ingress backend should point to Service/litellm on port 4000",
                key_path="litellm.ingress.backend",
                source_val=src_ingress.get("backends", []), target_val=tgt_ingress.get("backends", []),
                classification_reason="Ingress backend should route to the LiteLLM service",
                **ctx,
            ))

    for side, env_name, hpa_list in (("source", src_env, src_k8s.get("hpa", [])), ("target", tgt_env, tgt_k8s.get("hpa", []))):
        hpa = _find_litellm_named_resource(hpa_list)
        if hpa:
            diffs.extend(_compare_litellm_hpa_contract(
                hpa, side=side, env_name=env_name, src_env=src_env, tgt_env=tgt_env, namespace=namespace,
            ))

    return diffs


def _is_litellm_job_pod(pod: dict[str, Any]) -> bool:
    labels = pod.get("labels", {}) or {}
    return bool(labels.get("job-name") or labels.get("batch.kubernetes.io/job-name"))


def _is_litellm_app_pod(pod: dict[str, Any]) -> bool:
    labels = pod.get("labels", {}) or {}
    if _is_litellm_job_pod(pod):
        return False
    if pod.get("phase") == "Succeeded":
        return False
    return (
        _litellm_label_value(labels.get("app.kubernetes.io/name"))
        or _litellm_label_value(labels.get("app"))
    )


def _litellm_pod_health_issues(pods: list[dict[str, Any]]) -> list[str]:
    issues: list[str] = []
    active_app_pods = [pod for pod in pods if _is_litellm_app_pod(pod)]
    ready_app_containers = 0
    unhealthy_waiting = {"CrashLoopBackOff", "ImagePullBackOff", "ErrImagePull", "CreateContainerConfigError", "Error"}
    for pod in active_app_pods:
        for container in pod.get("containers", []) or []:
            if not _is_litellm_runtime_name(container.get("name")):
                continue
            if container.get("ready"):
                ready_app_containers += 1
            waiting = str(container.get("waiting_reason", "") or "")
            terminated = str(container.get("terminated_reason", "") or "")
            if waiting in unhealthy_waiting:
                issues.append(f"{pod.get('name', '<unknown>')} waiting_reason={waiting}")
            elif terminated and terminated != "Completed":
                issues.append(f"{pod.get('name', '<unknown>')} terminated_reason={terminated}")
    if active_app_pods and ready_app_containers < 1:
        issues.append("no ready LiteLLM app containers")
    return issues


def _compare_litellm_pods(
    source_pods: list[dict[str, Any]], target_pods: list[dict[str, Any]], *,
    src_env: str, tgt_env: str, component: str, namespace: str,
) -> list[dict[str, Any]]:
    source_issues = _litellm_pod_health_issues(source_pods)
    target_issues = _litellm_pod_health_issues(target_pods)
    if not source_issues and not target_issues:
        return []
    return [_diff_entry(
        SEVERITY_WARNING, "Pod",
        "LiteLLM app pods should be healthy and have at least one ready app container",
        source_val=source_issues or None,
        target_val=target_issues or None,
        direction="mismatch", difference_type="contract_mismatch",
        component=component, namespace=namespace, resource_name="",
        source_environment=src_env, target_environment=tgt_env,
        key_path="litellm.pod.health",
        classification_reason="LiteLLM pod health check ignores completed job pods and focuses on active app pods",
    )]


def _compare_resource_lists(
    source_list: list[dict[str, Any]], target_list: list[dict[str, Any]],
    resource_type: str, critical_if_missing: bool = True, *,
    src_env: str = "", tgt_env: str = "", component: str = "", namespace: str = "",
    resource_rules: list[dict[str, Any]] | None = None,
) -> list[dict[str, Any]]:
    """Compare two resource lists and return findings for missing/extra/differing resources."""
    diffs: list[dict[str, Any]] = []
    source_map = {r["name"]: r for r in source_list}
    target_map = {r["name"]: r for r in target_list}
    source_names = set(source_map.keys())
    target_names = set(target_map.keys())

    # Filter out resources ignored by schema resource_rules. compare_mode:
    # ignore means skip comparison for matching resources; no user-facing
    # finding is emitted.
    _rr = resource_rules or []
    if _rr:
        ignored_source_only = sorted(
            n for n in source_names - target_names
            if _should_ignore_resource(resource_type, n, _rr)[0]
        )
        ignored_target_only = sorted(
            n for n in target_names - source_names
            if _should_ignore_resource(resource_type, n, _rr)[0]
        )
        ctx = dict(component=component, namespace=namespace, source_environment=src_env, target_environment=tgt_env)
        for name in ignored_source_only:
            _, reason = _should_ignore_resource(resource_type, name, _rr)
            suppressed = _diff_entry(
                "ignore", resource_type,
                f"{resource_type} '{name}' exists in source '{src_env}' but is ignored by schema resource_rules",
                direction="source-only", resource_name=name,
                difference_type="ignored", classification_reason=reason,
                compare_mode="ignore", schema_severity="ignore", review_needed=False,
                **ctx,
            )
            suppressed["_suppress"] = True
            diffs.append(suppressed)
        for name in ignored_target_only:
            _, reason = _should_ignore_resource(resource_type, name, _rr)
            suppressed = _diff_entry(
                "ignore", resource_type,
                f"{resource_type} '{name}' exists only in target '{tgt_env}' but is ignored by schema resource_rules",
                direction="target-only", resource_name=name,
                difference_type="ignored", classification_reason=reason,
                compare_mode="ignore", schema_severity="ignore", review_needed=False,
                **ctx,
            )
            suppressed["_suppress"] = True
            diffs.append(suppressed)
        source_names = {n for n in source_names if not _should_ignore_resource(resource_type, n, _rr)[0]}
        target_names = {n for n in target_names if not _should_ignore_resource(resource_type, n, _rr)[0]}

    ctx = dict(component=component, namespace=namespace, source_environment=src_env, target_environment=tgt_env)

    if component == "litellm" and resource_type == "HPA":
        source_only_litellm_hpa = bool(_litellm_resource_names(source_names - target_names))
        target_only_litellm_hpa = bool(_litellm_resource_names(target_names - source_names))
        for name in sorted(source_names - target_names):
            if not _is_litellm_runtime_name(name):
                continue
            diffs.append(_diff_entry(
                SEVERITY_INFO, resource_type,
                f"LiteLLM HPA '{name}' exists only in source '{src_env}'; HPA is optional and may differ by environment",
                direction="source-only", resource_name=name,
                difference_type="metadata_difference",
                key_path="litellm.hpa.optional",
                classification_reason="LiteLLM autoscaling is environment-specific; absence is not a generic required-resource failure",
                **ctx,
            ))
        for name in sorted(target_names - source_names):
            if not _is_litellm_runtime_name(name):
                continue
            diffs.append(_diff_entry(
                SEVERITY_INFO, resource_type,
                f"LiteLLM HPA '{name}' exists only in target '{tgt_env}'; HPA is optional and may differ by environment",
                direction="target-only", resource_name=name,
                difference_type="metadata_difference",
                key_path="litellm.hpa.optional",
                classification_reason="LiteLLM autoscaling is environment-specific; absence is not a generic required-resource failure",
                **ctx,
            ))
        if source_only_litellm_hpa:
            source_names -= _litellm_resource_names(source_names)
        if target_only_litellm_hpa:
            target_names -= _litellm_resource_names(target_names)

    if component == "litellm":
        required_litellm_resources = {
            "Deployment": ("litellm.deployment.exists", SEVERITY_CRITICAL, "LiteLLM application Deployment is required"),
            "Service": ("litellm.service.exists", SEVERITY_CRITICAL, "LiteLLM Service is required for in-cluster routing"),
            "Endpoint": ("litellm.endpoint.exists", SEVERITY_WARNING, "LiteLLM Endpoint is required to verify ready service backends"),
            "Ingress": ("litellm.ingress.exists", SEVERITY_WARNING, "LiteLLM Ingress is required for ALB routing"),
        }
        contract = required_litellm_resources.get(resource_type)
        if contract:
            key_path, sev, reason = contract
            source_only_required = bool(_litellm_resource_names(source_names - target_names))
            target_only_required = bool(_litellm_resource_names(target_names - source_names))
            if source_only_required:
                diffs.append(_diff_entry(
                    sev, resource_type,
                    f"LiteLLM {resource_type}/litellm exists in source '{src_env}' but missing in target '{tgt_env}'",
                    direction="source-only", resource_name="litellm",
                    difference_type="resource_missing",
                    key_path=key_path,
                    source_val=True, target_val=False,
                    classification_reason=reason,
                    **ctx,
                ))
                source_names -= _litellm_resource_names(source_names)
            if target_only_required:
                diffs.append(_diff_entry(
                    SEVERITY_WARNING, resource_type,
                    f"LiteLLM {resource_type}/litellm exists only in target '{tgt_env}'",
                    direction="target-only", resource_name="litellm",
                    difference_type="resource_extra",
                    key_path=key_path,
                    source_val=False, target_val=True,
                    classification_reason=reason,
                    **ctx,
                ))
                target_names -= _litellm_resource_names(target_names)

    # Resources in source but not target
    for name in sorted(source_names - target_names):
        is_noisy = _is_noisy_resource(name)
        sev = SEVERITY_INFO if is_noisy else (SEVERITY_CRITICAL if critical_if_missing else SEVERITY_WARNING)
        reason = ("Platform-generated resource difference (noise)" if is_noisy
                  else f"Required {resource_type} missing in target")
        diffs.append(_diff_entry(
            sev, resource_type,
            f"{resource_type} '{name}' exists in source '{src_env}' but missing in target '{tgt_env}'",
            direction="source-only", resource_name=name,
            difference_type="resource_missing", classification_reason=reason, **ctx,
        ))

    # Resources in target but not source
    for name in sorted(target_names - source_names):
        is_noisy = _is_noisy_resource(name)
        sev = SEVERITY_INFO if is_noisy else SEVERITY_WARNING
        reason = ("Platform-generated resource difference (noise)" if is_noisy
                  else f"{resource_type} exists only in target; may be an addition")
        diffs.append(_diff_entry(
            sev, resource_type,
            f"{resource_type} '{name}' exists only in target '{tgt_env}'",
            direction="target-only", resource_name=name,
            difference_type="resource_extra", classification_reason=reason, **ctx,
        ))

    # Compare resources present in both
    for name in sorted(source_names & target_names):
        src = source_map[name]
        tgt = target_map[name]
        diffs.extend(_compare_single_resource(
            src, tgt, resource_type, name, src_env, tgt_env, component, namespace,
        ))

    return diffs


def _compare_single_resource(
    src: dict[str, Any], tgt: dict[str, Any],
    resource_type: str, name: str,
    src_env: str, tgt_env: str, component: str, namespace: str,
) -> list[dict[str, Any]]:
    """Compare a single resource and return findings."""
    diffs: list[dict[str, Any]] = []
    ctx = dict(component=component, namespace=namespace, resource_name=name,
               source_environment=src_env, target_environment=tgt_env)

    is_secret = resource_type == "Secret"
    is_configmap = resource_type == "ConfigMap"
    is_workload = resource_type in ("Deployment", "StatefulSet")
    is_litellm_deployment = component == "litellm" and resource_type == "Deployment" and name == "litellm"

    # Image comparison for workloads
    if is_workload and not is_litellm_deployment:
        src_images = sorted(src.get("images", []))
        tgt_images = sorted(tgt.get("images", []))
        if src_images != tgt_images:
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' image differs between '{src_env}' ({', '.join(src_images)}) and '{tgt_env}' ({', '.join(tgt_images)})",
                source_val=src_images, target_val=tgt_images,
                direction="mismatch", difference_type="value_mismatch",
                classification_reason="Image tag drift; may be intentional per environment", **ctx,
            ))

        # Replica comparison
        if src.get("replicas") != tgt.get("replicas"):
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' replicas differ between '{src_env}' ({src.get('replicas')}) and '{tgt_env}' ({tgt.get('replicas')})",
                source_val=src.get("replicas"), target_val=tgt.get("replicas"),
                direction="mismatch", difference_type="value_mismatch",
                classification_reason="Replica count difference; may be scaling policy", **ctx,
            ))

        # Ready replicas: critical if source is ready but target is not
        src_ready = src.get("ready_replicas", 0) or 0
        tgt_ready = tgt.get("ready_replicas", 0) or 0
        if src_ready > 0 and tgt_ready == 0:
            diffs.append(_diff_entry(
                SEVERITY_CRITICAL, resource_type,
                f"{resource_type} '{name}' has {src_ready} ready replicas in source '{src_env}' but none in target '{tgt_env}'",
                source_val=src_ready, target_val=tgt_ready,
                direction="mismatch", difference_type="value_mismatch",
                classification_reason="Target workload has zero ready replicas; may be down", **ctx,
            ))
        elif src_ready != tgt_ready:
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"{resource_type} '{name}' ready replicas differ: source '{src_env}' ({src_ready}), target '{tgt_env}' ({tgt_ready})",
                source_val=src_ready, target_val=tgt_ready,
                direction="mismatch", difference_type="value_mismatch",
                classification_reason="Ready replica difference; may be transient", **ctx,
            ))

    # Endpoint comparison
    if resource_type == "Endpoint" and not (component == "litellm" and name == "litellm"):
        src_ready = src.get("ready_addresses_count", 0)
        tgt_ready = tgt.get("ready_addresses_count", 0)
        if component == "litellm" and name == "litellm" and src_ready > 0 and tgt_ready > 0:
            pass
        elif src_ready > 0 and tgt_ready == 0:
            diffs.append(_diff_entry(
                SEVERITY_CRITICAL, resource_type,
                f"Endpoint '{name}' has {src_ready} ready addresses in source '{src_env}' but none in target '{tgt_env}'",
                source_val=src_ready, target_val=tgt_ready,
                direction="mismatch", difference_type="value_mismatch",
                classification_reason="Target endpoint has no ready addresses; backend may be down", **ctx,
            ))
        elif src_ready != tgt_ready:
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"Endpoint '{name}' ready addresses differ: source '{src_env}' ({src_ready}), target '{tgt_env}' ({tgt_ready})",
                source_val=src_ready, target_val=tgt_ready,
                direction="mismatch", difference_type="value_mismatch",
                classification_reason="Endpoint address count difference", **ctx,
            ))

    # ConfigMap/Secret key comparison
    if is_configmap or is_secret:
        src_keys = set(src.get("keys", []))
        tgt_keys = set(tgt.get("keys", []))
        key_area = AREA_SECRET_KEYS if is_secret else AREA_CONFIGMAP_KEYS

        # Keys missing in target (exist in source)
        for k in sorted(src_keys - tgt_keys):
            src_preview = ""
            is_redacted = False
            redact_reason = ""

            if is_secret:
                is_redacted = True
                redact_reason = "secret resource"
            elif "values" in src:
                raw_val = src.get("values", {}).get(k, "")
                if isinstance(raw_val, dict) and raw_val.get("value_redacted"):
                    src_preview = "***REDACTED***"
                    is_redacted = True
                    redact_reason = str(raw_val.get("redaction_reason") or "sensitive key")
                elif _is_redacted_config_body(raw_val):
                    src_preview = _configmap_value_preview(raw_val)
                    is_redacted = True
                    redact_reason = str(raw_val.get("redaction_reason") or "ConfigMap body redacted")
                elif isinstance(raw_val, dict) and raw_val.get("_type") == "safe_value":
                    src_preview = _configmap_value_preview(raw_val)
                elif raw_val and _is_sensitive_key(k):
                    src_preview = "***REDACTED***"
                    is_redacted = True
                    redact_reason = "sensitive key name"
                elif raw_val:
                    src_preview = _safe_value_preview(str(raw_val))

            msg = (
                f"{resource_type} '{name}' key '{k}' exists in source '{src_env}' "
                f"but missing in target '{tgt_env}'"
            )
            if src_preview:
                msg += f" (source value: {src_preview})"

            sev = SEVERITY_CRITICAL if not is_secret else SEVERITY_WARNING
            reason = ("Required key missing in target" if sev == SEVERITY_CRITICAL else
                      "Key missing in target (Secret resource; conservative severity)")

            diffs.append(_diff_entry(
                sev, resource_type, msg,
                source_val=src_preview if src_preview else None,
                direction="source-only", area=key_area, key_path=k,
                difference_type="missing_in_target", classification_reason=reason,
                value_redacted=is_redacted, redaction_reason=redact_reason, **ctx,
            ))

        # Keys in target but not source
        for k in sorted(tgt_keys - src_keys):
            tgt_preview = ""
            is_redacted = False
            redact_reason = ""

            if is_secret:
                is_redacted = True
                redact_reason = "secret resource"
            elif "values" in tgt:
                raw_val = tgt.get("values", {}).get(k, "")
                if isinstance(raw_val, dict) and raw_val.get("value_redacted"):
                    tgt_preview = "***REDACTED***"
                    is_redacted = True
                    redact_reason = str(raw_val.get("redaction_reason") or "sensitive key")
                elif _is_redacted_config_body(raw_val):
                    tgt_preview = _configmap_value_preview(raw_val)
                    is_redacted = True
                    redact_reason = str(raw_val.get("redaction_reason") or "ConfigMap body redacted")
                elif isinstance(raw_val, dict) and raw_val.get("_type") == "safe_value":
                    tgt_preview = _configmap_value_preview(raw_val)
                elif raw_val and _is_sensitive_key(k):
                    tgt_preview = "***REDACTED***"
                    is_redacted = True
                    redact_reason = "sensitive key name"
                elif raw_val:
                    tgt_preview = _safe_value_preview(str(raw_val))

            msg = f"{resource_type} '{name}' key '{k}' exists only in target '{tgt_env}'"
            if tgt_preview:
                msg += f" (target value: {tgt_preview})"

            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type, msg,
                target_val=tgt_preview if tgt_preview else None,
                direction="target-only", area=key_area, key_path=k,
                difference_type="missing_in_source",
                classification_reason="Key exists only in target; may be an addition",
                value_redacted=is_redacted, redaction_reason=redact_reason, **ctx,
            ))

        # ConfigMap value comparison (common keys)
        if not is_secret and "values" in src and "values" in tgt:
            src_values = src.get("values", {})
            tgt_values = tgt.get("values", {})
            for k in sorted(src_keys & tgt_keys):
                s_val = src_values.get(k)
                t_val = tgt_values.get(k)
                if s_val is None or t_val is None:
                    continue

                # Use value_hash for safe_value entries to compare correctly
                s_is_sv = isinstance(s_val, dict) and s_val.get("_type") == "safe_value"
                t_is_sv = isinstance(t_val, dict) and t_val.get("_type") == "safe_value"
                s_is_redacted = _is_redacted_config_body(s_val)
                t_is_redacted = _is_redacted_config_body(t_val)
                s_is_hash_backed = s_is_sv or s_is_redacted
                t_is_hash_backed = t_is_sv or t_is_redacted
                if s_is_hash_backed and t_is_hash_backed:
                    if s_val.get("value_hash") == t_val.get("value_hash"):
                        continue
                elif s_val == t_val:
                    continue

                is_redacted_v = _is_sensitive_key(k)
                s_is_redacted_value = isinstance(s_val, dict) and s_val.get("value_redacted")
                t_is_redacted_value = isinstance(t_val, dict) and t_val.get("value_redacted")
                is_body_redacted = s_is_redacted or t_is_redacted

                extra_fields: dict[str, Any] = {}
                if is_redacted_v or s_is_redacted_value or t_is_redacted_value:
                    s_display = "***REDACTED***"
                    t_display = "***REDACTED***"
                    redact_r = "sensitive key name"
                elif s_is_hash_backed or t_is_hash_backed:
                    s_display = _configmap_value_preview(s_val)
                    t_display = _configmap_value_preview(t_val)
                    redact_r = _value_redaction_reason(s_val, t_val)
                    if s_is_hash_backed:
                        extra_fields["source_val"] = s_val
                        extra_fields["source_value_hash"] = s_val.get("value_hash", "")
                    if t_is_hash_backed:
                        extra_fields["target_val"] = t_val
                        extra_fields["target_value_hash"] = t_val.get("value_hash", "")
                else:
                    s_display = _safe_value_preview(str(s_val))
                    t_display = _safe_value_preview(str(t_val))
                    redact_r = ""

                entry = _diff_entry(
                    SEVERITY_WARNING, resource_type,
                    f"Value for key '{k}' in {resource_type} '{name}' differs between source and target",
                    source_val=s_display, target_val=t_display,
                    direction="mismatch", area=AREA_CONFIGMAP_VALUES, key_path=k,
                    difference_type="value_mismatch",
                    classification_reason="Value mismatch; may be valid per environment",
                    value_redacted=is_redacted_v or s_is_redacted_value or t_is_redacted_value or is_body_redacted,
                    redaction_reason=redact_r, **ctx,
                )
                entry.update(extra_fields)
                diffs.append(entry)

    # Redis-specific serviceName and workload contract checks
    if component == "redis" and resource_type == "StatefulSet" and name == "redis":
        src_replicas = src.get("replicas", 1)
        tgt_replicas = tgt.get("replicas", 1)
        if src_replicas != 1 or tgt_replicas != 1:
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                "Redis StatefulSet 'redis' should have replicas=1 in both environments",
                source_val=src_replicas, target_val=tgt_replicas,
                direction="mismatch", difference_type="metadata_difference",
                classification_reason="Redis StatefulSet replica contract requires one replica",
                **ctx,
            ))

        src_container = _find_redis_container(src.get("container_specs", []) or [])
        tgt_container = _find_redis_container(tgt.get("container_specs", []) or [])

        if not src_container or not tgt_container:
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                "Redis StatefulSet 'redis' should define a Redis container in both environments",
                source_val=bool(src_container),
                target_val=bool(tgt_container),
                direction="mismatch", difference_type="metadata_difference",
                classification_reason="Redis StatefulSet contract expects container presence in source and target",
                **ctx,
            ))
        else:
            if not _redis_container_has_port(src_container) or not _redis_container_has_port(tgt_container):
                diffs.append(_diff_entry(
                    SEVERITY_WARNING, resource_type,
                    "Redis StatefulSet 'redis' should expose container port 6379/TCP for Redis",
                    source_val=[c.get("name", "") for c in (src.get("container_specs", []) or []) if _redis_container_has_port(c)],
                    target_val=[c.get("name", "") for c in (tgt.get("container_specs", []) or []) if _redis_container_has_port(c)],
                    direction="mismatch", difference_type="value_mismatch",
                    classification_reason="Redis container must expose port 6379/TCP",
                    **ctx,
                ))

            src_ready_probe = src_container.get("readiness_probe", {})
            tgt_ready_probe = tgt_container.get("readiness_probe", {})
            if not _redis_probe_uses_ping_semantics(src_ready_probe) or not _redis_probe_uses_ping_semantics(tgt_ready_probe):
                diffs.append(_diff_entry(
                    SEVERITY_WARNING, resource_type,
                    "Redis StatefulSet 'redis' readiness probe should use Redis ping semantics",
                    source_val=bool(_redis_probe_uses_ping_semantics(src_ready_probe)),
                    target_val=bool(_redis_probe_uses_ping_semantics(tgt_ready_probe)),
                    direction="mismatch", difference_type="value_mismatch",
                    classification_reason="Readiness probe should validate Redis is reachable",
                    **ctx,
                ))

            src_live_probe = src_container.get("liveness_probe", {})
            tgt_live_probe = tgt_container.get("liveness_probe", {})
            if not _redis_probe_uses_ping_semantics(src_live_probe) or not _redis_probe_uses_ping_semantics(tgt_live_probe):
                diffs.append(_diff_entry(
                    SEVERITY_WARNING, resource_type,
                    "Redis StatefulSet 'redis' liveness probe should use Redis ping semantics",
                    source_val=bool(_redis_probe_uses_ping_semantics(src_live_probe)),
                    target_val=bool(_redis_probe_uses_ping_semantics(tgt_live_probe)),
                    direction="mismatch", difference_type="value_mismatch",
                    classification_reason="Liveness probe should validate Redis is responsive",
                    **ctx,
                ))

            src_resources = src_container.get("resources", {})
            tgt_resources = tgt_container.get("resources", {})
            src_has_resources = isinstance(src_resources, dict) and bool(src_resources.get("requests")) and bool(src_resources.get("limits"))
            tgt_has_resources = isinstance(tgt_resources, dict) and bool(tgt_resources.get("requests")) and bool(tgt_resources.get("limits"))
            if not src_has_resources or not tgt_has_resources:
                diffs.append(_diff_entry(
                    SEVERITY_WARNING, resource_type,
                    "Redis StatefulSet 'redis' container resources should include both requests and limits",
                    source_val=src_resources,
                    target_val=tgt_resources,
                    direction="mismatch", difference_type="value_mismatch",
                    classification_reason="Redis pods should declare requests and limits",
                    **ctx,
                ))

    # Redis StatefulSet contract requires stable DNS serviceName
    if component == "redis" and resource_type == "Service" and name == "redis":
        if src.get("type", "").upper() != "CLUSTERIP":
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                "Redis Service 'redis' type should be ClusterIP",
                source_val=src.get("type", ""), target_val=tgt.get("type", ""),
                direction="mismatch", difference_type="value_mismatch",
                classification_reason="Redis service type contract requires ClusterIP for stable service naming",
                **ctx,
            ))

        def _service_has_redis_port(entry: dict[str, Any]) -> bool:
            if not entry:
                return False
            for p in entry.get("ports", []):
                port = _to_int_port(p.get("port"))
                target = _to_int_port(p.get("target_port", p.get("targetPort")))
                proto = str(p.get("protocol", "TCP")).upper()
                if port == 6379 and target == 6379 and proto == "TCP":
                    return True
            return False

        if not _service_has_redis_port(src) or not _service_has_redis_port(tgt):
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                "Redis Service 'redis' should expose port 6379/TCP (targetPort=6379)",
                source_val=[_to_int_port(p.get("port")) for p in src.get("ports", [])],
                target_val=[_to_int_port(p.get("port")) for p in tgt.get("ports", [])],
                direction="mismatch", difference_type="value_mismatch",
                classification_reason="Redis service contract requires port and targetPort 6379/TCP",
                **ctx,
            ))

    # Redis PVC contract checks for data-redis-0
    if component == "redis" and resource_type == "PVC" and name == "data-redis-0":
        expected_storage_class = "gp3-encrypted"
        expected_storage = "5Gi"
        expected_access_mode = "ReadWriteOnce"
        expected_volume_mode = "Filesystem"

        if src.get("storage_class", "") != expected_storage_class or tgt.get("storage_class", "") != expected_storage_class:
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                "Redis PVC 'data-redis-0' should use storageClassName gp3-encrypted",
                source_val=src.get("storage_class", ""),
                target_val=tgt.get("storage_class", ""),
                direction="mismatch", difference_type="value_mismatch",
                classification_reason="Redis PVC storage class contract",
                **ctx,
            ))
        if src.get("requested_storage", "") != expected_storage or tgt.get("requested_storage", "") != expected_storage:
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                "Redis PVC 'data-redis-0' should request 5Gi storage",
                source_val=src.get("requested_storage", ""),
                target_val=tgt.get("requested_storage", ""),
                direction="mismatch", difference_type="value_mismatch",
                classification_reason="Redis PVC requested storage contract",
                **ctx,
            ))
        src_access_modes = src.get("access_modes", [])
        tgt_access_modes = tgt.get("access_modes", [])
        if (expected_access_mode not in src_access_modes) or (expected_access_mode not in tgt_access_modes):
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                "Redis PVC 'data-redis-0' should include ReadWriteOnce access mode",
                source_val=src_access_modes,
                target_val=tgt_access_modes,
                direction="mismatch", difference_type="value_mismatch",
                classification_reason="Redis PVC access mode contract",
                **ctx,
            ))
        if src.get("volume_mode", "") != expected_volume_mode or tgt.get("volume_mode", "") != expected_volume_mode:
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                "Redis PVC 'data-redis-0' should use volumeMode Filesystem",
                source_val=src.get("volume_mode", ""),
                target_val=tgt.get("volume_mode", ""),
                direction="mismatch", difference_type="value_mismatch",
                classification_reason="Redis PVC volume mode contract",
                **ctx,
            ))

    # HPA comparison
    if resource_type == "HPA" and not (component == "litellm" and name == "litellm"):
        for field in ("min_replicas", "max_replicas"):
            if src.get(field) != tgt.get(field):
                diffs.append(_diff_entry(
                    SEVERITY_WARNING, resource_type,
                    f"HPA '{name}' {field} differs: source '{src_env}' ({src.get(field)}), target '{tgt_env}' ({tgt.get(field)})",
                    source_val=src.get(field), target_val=tgt.get(field),
                    direction="mismatch", difference_type="value_mismatch",
                    classification_reason="HPA scaling parameter difference", **ctx,
                ))

    # PVC status and binding fields are runtime-generated. Contract comparison
    # is handled through schema rules for requested storage, class, modes, and
    # volume wiring only.

    # Ingress comparison
    if resource_type == "Ingress" and not (component == "litellm" and name == "litellm"):
        if src.get("hosts") != tgt.get("hosts"):
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"Ingress '{name}' hosts differ between '{src_env}' and '{tgt_env}'",
                source_val=src.get("hosts"), target_val=tgt.get("hosts"),
                direction="mismatch", difference_type="value_mismatch",
                classification_reason="Ingress host difference; expected per environment", **ctx,
            ))
        if src.get("paths") != tgt.get("paths"):
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"Ingress '{name}' paths differ between '{src_env}' and '{tgt_env}'",
                source_val=src.get("paths"), target_val=tgt.get("paths"),
                direction="mismatch", difference_type="value_mismatch",
                classification_reason="Ingress path difference", **ctx,
            ))

    # Service type comparison
    if resource_type == "Service" and not (component == "litellm" and name == "litellm"):
        if src.get("type") and tgt.get("type") and src.get("type") != tgt.get("type"):
            diffs.append(_diff_entry(
                SEVERITY_WARNING, resource_type,
                f"Service '{name}' type differs between '{src_env}' and '{tgt_env}'",
                source_val=src.get("type"), target_val=tgt.get("type"),
                direction="mismatch", difference_type="value_mismatch",
                classification_reason="Service type difference", **ctx,
            ))

    return diffs


def _compare_pods(
    source_pods: list[dict[str, Any]], target_pods: list[dict[str, Any]], *,
    src_env: str = "", tgt_env: str = "", component: str = "", namespace: str = "",
) -> list[dict[str, Any]]:
    """Compare pods with awareness of running/failing states."""
    diffs: list[dict[str, Any]] = []
    source_map = {p["name"]: p for p in source_pods}
    target_map = {p["name"]: p for p in target_pods}

    for name in sorted(set(source_map.keys()) & set(target_map.keys())):
        src = source_map[name]
        tgt = target_map[name]
        ctx = dict(component=component, namespace=namespace, resource_name=name,
                   source_environment=src_env, target_environment=tgt_env)

        if src["phase"] == "Running" and tgt["phase"] != "Running":
            diffs.append(_diff_entry(
                SEVERITY_CRITICAL, "Pod",
                f"Pod '{name}' is Running in source '{src_env}' but '{tgt['phase']}' in target '{tgt_env}'",
                direction="mismatch", difference_type="value_mismatch",
                classification_reason="Target pod not running; workload may be down", **ctx,
            ))

        for src_c in src.get("containers", []):
            tgt_containers = {c["name"]: c for c in tgt.get("containers", [])}
            tgt_c = tgt_containers.get(src_c["name"])
            if tgt_c and tgt_c.get("restart_count", 0) > src_c.get("restart_count", 0) + 5:
                diffs.append(_diff_entry(
                    SEVERITY_WARNING, "Pod",
                    f"Pod '{name}' container '{src_c['name']}' has higher restart count in target '{tgt_env}'",
                    source_val=src_c.get("restart_count"), target_val=tgt_c.get("restart_count"),
                    direction="mismatch", difference_type="value_mismatch",
                    classification_reason="High restart count may indicate instability", **ctx,
                ))
            if tgt_c and (tgt_c.get("waiting_reason") or tgt_c.get("terminated_reason")):
                reason = tgt_c.get("waiting_reason") or tgt_c.get("terminated_reason")
                if not (src_c.get("waiting_reason") or src_c.get("terminated_reason")):
                    diffs.append(_diff_entry(
                        SEVERITY_CRITICAL, "Pod",
                        f"Pod '{name}' container '{src_c['name']}' is unhealthy in target '{tgt_env}': {reason}",
                        direction="mismatch", difference_type="value_mismatch",
                        classification_reason="Container is unhealthy in target environment", **ctx,
                    ))

    if len(source_pods) != len(target_pods):
        diffs.append(_diff_entry(
            SEVERITY_INFO, "Pod",
            f"Pod count differs between '{src_env}' ({len(source_pods)}) and '{tgt_env}' ({len(target_pods)})",
            direction="changed", difference_type="metadata_difference",
            classification_reason="Pod count difference is informational; affected by scaling",
            component=component, namespace=namespace, resource_name="",
            source_environment=src_env, target_environment=tgt_env,
        ))

    return diffs


# ---------------------------------------------------------------------------
# Comparison Rules (backward compat â€” flat rules file)
# ---------------------------------------------------------------------------


def load_comparison_rules(rules_path: str | None = None) -> list[dict[str, Any]]:
    """Load comparison rules from YAML file (flat list under ``rules:`` key).

    Kept for backward compatibility with --rules-file.
    """
    if rules_path is None:
        return []
    if not os.path.isfile(rules_path):
        return []
    try:
        import yaml  # type: ignore[import-untyped]
    except ImportError:
        try:
            with open(rules_path, "r", encoding="utf-8") as f:
                data = json.load(f)
            return data.get("rules", []) if isinstance(data, dict) else []
        except Exception:
            return []
    try:
        with open(rules_path, "r", encoding="utf-8") as f:
            data = yaml.safe_load(f)
        if not isinstance(data, dict):
            return []
        return data.get("rules", [])
    except Exception:
        return []


def _match_rule_field(rule_value: str | None, actual_value: str) -> bool:
    """Check if a rule field matches (case-insensitive, * = wildcard)."""
    if rule_value is None or rule_value == "*":
        return True
    return rule_value.lower() == actual_value.lower()


def match_comparison_rule(
    rules: list[dict[str, Any]], component: str, resource_type: str,
    resource_name: str, key: str = "",
) -> dict[str, Any] | None:
    """Find the first matching comparison rule for a finding."""
    for rule in rules:
        if not _match_rule_field(rule.get("component"), component):
            continue
        if not _match_rule_field(rule.get("resource_type"), resource_type):
            continue
        if not _match_rule_field(rule.get("resource_name"), resource_name):
            continue
        rule_key = rule.get("key")
        if rule_key is not None and rule_key != "*":
            if not key or rule_key.lower() != key.lower():
                continue
        return rule
    return None


def _apply_rule_to_finding(finding: dict[str, Any], rule: dict[str, Any]) -> tuple[bool, bool]:
    """Apply rule overrides to a finding. Returns (is_ignored, pattern_failed)."""
    if rule.get("ignore"):
        finding["difference_type"] = "ignored"
        finding["classification_reason"] = rule.get("reason", "Ignored by rule")
        return True, False

    diff_type = finding.get("difference_type", "")
    pattern_failed = False

    if diff_type in ("missing_in_target", "missing_in_source", "resource_missing", "resource_extra"):
        if "severity_if_missing" in rule:
            finding["severity"] = rule["severity_if_missing"]
        if rule.get("required") is False and finding["severity"] == SEVERITY_CRITICAL:
            finding["severity"] = rule.get("severity_if_missing", SEVERITY_WARNING)
    elif diff_type == "value_mismatch":
        if "severity_if_value_mismatch" in rule:
            finding["severity"] = rule["severity_if_value_mismatch"]

    # value_pattern validation
    value_pattern = rule.get("value_pattern")
    if value_pattern and not finding.get("value_redacted"):
        src_val = str(finding.get("source_value", ""))
        tgt_val = str(finding.get("target_value", ""))
        try:
            pat = re.compile(value_pattern)
            src_ok = bool(pat.match(src_val)) if src_val else True
            tgt_ok = bool(pat.match(tgt_val)) if tgt_val else True
            if not src_ok or not tgt_ok:
                pattern_failed = True
                if "severity_if_pattern_mismatch" in rule:
                    finding["severity"] = rule["severity_if_pattern_mismatch"]
                finding["difference_type"] = "pattern_mismatch"
                parts = []
                if not src_ok:
                    parts.append(f"source value does not match pattern '{value_pattern}'")
                if not tgt_ok:
                    parts.append(f"target value does not match pattern '{value_pattern}'")
                finding["message"] += " | Pattern check: " + "; ".join(parts)
        except re.error:
            pass

    if rule.get("reason"):
        finding["classification_reason"] = rule["reason"]

    return False, pattern_failed


# ---------------------------------------------------------------------------
# Main Comparison Engine
# ---------------------------------------------------------------------------


def compare_snapshots(
    source: dict[str, Any], target: dict[str, Any], *,
    comparison_rules: list[dict[str, Any]] | None = None,
    schema: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Compare two environment snapshots and produce a structured comparison.

    Args:
        source: Source environment snapshot dict.
        target: Target environment snapshot dict.
        comparison_rules: Optional flat rules list (backward compat).
        schema: Optional per-component schema dict for schema-driven comparison.
    """
    diffs: list[dict[str, Any]] = []
    src_k8s = source.get("kubernetes", {})
    tgt_k8s = target.get("kubernetes", {})
    src_env = source.get("run", {}).get("environment", "")
    tgt_env = target.get("run", {}).get("environment", "")
    component = source.get("run", {}).get("component", "")
    ns = source.get("run", {}).get("namespace", "")
    # Load resource_rules from schema for resource-level ignore
    resource_rules = get_resource_rules(schema) if schema else []

    ctx = dict(src_env=src_env, tgt_env=tgt_env, component=component, namespace=ns)

    # Namespace comparison
    src_ns = src_k8s.get("namespace", {})
    tgt_ns = tgt_k8s.get("namespace", {})
    source_namespace_exists = bool(src_ns.get("exists"))
    target_namespace_exists = bool(tgt_ns.get("exists"))
    both_namespaces_exist = source_namespace_exists and target_namespace_exists
    namespace_severity = SEVERITY_CRITICAL
    for rule in (schema or {}).get("runtime_rules", []) or []:
        if (
            isinstance(rule, dict)
            and rule.get("kind") == "Namespace"
            and rule.get("namespace") == ns
            and rule.get("field") == "exists"
            and rule.get("expected") is True
        ):
            namespace_severity = str(rule.get("severity", SEVERITY_CRITICAL))
            break
    if source_namespace_exists and not target_namespace_exists:
        diffs.append(_diff_entry(
            namespace_severity, "Namespace",
            f"Namespace '{src_ns.get('name')}' exists in source '{src_env}' but missing in target '{tgt_env}'",
            direction="source-only", difference_type="resource_missing",
            classification_reason="Required namespace missing in target",
            component=component, namespace=ns, resource_name=src_ns.get("name", ""),
            source_environment=src_env, target_environment=tgt_env,
        ))
    elif not source_namespace_exists and target_namespace_exists:
        diffs.append(_diff_entry(
            SEVERITY_INFO, "Namespace",
            f"Namespace '{tgt_ns.get('name')}' exists in target '{tgt_env}' but missing in source '{src_env}'",
            direction="target-only", difference_type="resource_extra",
            classification_reason="Namespace exists only in target; informational",
            component=component, namespace=ns, resource_name=tgt_ns.get("name", ""),
            source_environment=src_env, target_environment=tgt_env,
        ))

    # Resource-level comparisons
    resource_configs = [
        ("deployments", "Deployment", True),
        ("statefulsets", "StatefulSet", True),
        ("services", "Service", True),
        ("endpoints", "Endpoint", False),
        ("ingresses", "Ingress", False),
        ("configmaps", "ConfigMap", False),
        ("secrets", "Secret", False),
        ("hpa", "HPA", False),
        ("pvc", "PVC", False),
    ]
    # A missing namespace is the actionable root cause. Do not emit a cascade
    # of duplicate missing Service/Secret/ConfigMap findings below it.
    if both_namespaces_exist:
        for k8s_key, res_type, critical in resource_configs:
            diffs.extend(_compare_resource_lists(
                src_k8s.get(k8s_key, []), tgt_k8s.get(k8s_key, []),
                res_type, critical_if_missing=critical, resource_rules=resource_rules, **ctx,
            ))

    # Redis-specific cross-resource checks that need both StatefulSet + Service context.
    if both_namespaces_exist and component == "redis":
        src_statefulset = next(
            (item for item in src_k8s.get("statefulsets", []) if item.get("name") == "redis"),
            None,
        )
        tgt_statefulset = next(
            (item for item in tgt_k8s.get("statefulsets", []) if item.get("name") == "redis"),
            None,
        )
        if src_statefulset and tgt_statefulset:
            src_services = {svc.get("name", ""): svc for svc in src_k8s.get("services", [])}
            tgt_services = {svc.get("name", ""): svc for svc in tgt_k8s.get("services", [])}
            src_ref = src_statefulset.get("service_name", "")
            tgt_ref = tgt_statefulset.get("service_name", "")
            missing_refs: list[str] = []
            if src_ref and src_ref not in src_services:
                missing_refs.append(f"source={src_ref}")
            if tgt_ref and tgt_ref not in tgt_services:
                missing_refs.append(f"target={tgt_ref}")
            if missing_refs:
                if src_ref and tgt_ref and src_ref == tgt_ref:
                    service_label = src_ref
                else:
                    service_label = f"{src_ref}/{tgt_ref}".strip("/")
                finding = _diff_entry(
                    SEVERITY_WARNING, "StatefulSet",
                    f"Redis StatefulSet references serviceName {service_label}, but required service is missing in the same namespace snapshot. "
                    "Redis pod may still run, but StatefulSet stable DNS identity is unavailable.",
                    direction="mismatch", difference_type="contract_mismatch",
                    classification_reason="Redis StatefulSet serviceName must resolve to an existing Service in the same namespace",
                    component=component, namespace=ns, resource_name="redis",
                    source_environment=src_env, target_environment=tgt_env,
                )
                if src_ref and src_ref not in src_services:
                    finding["source_observation"] = f"Service/{src_ref} is missing in namespace {ns}."
                if tgt_ref and tgt_ref not in tgt_services:
                    finding["target_observation"] = f"Service/{tgt_ref} is missing in namespace {ns}."
                diffs.append(finding)

    if both_namespaces_exist and component == "litellm":
        diffs.extend(_compare_litellm_cross_resource_contracts(
            src_k8s, tgt_k8s,
            src_env=src_env, tgt_env=tgt_env, component=component, namespace=ns,
        ))
    if schema and both_namespaces_exist:
        diffs.extend(evaluate_runtime_rules(
            src_k8s, tgt_k8s, schema, component=component, namespace=ns,
            src_env=src_env, tgt_env=tgt_env,
        ))
    elif schema and not source_namespace_exists and not target_namespace_exists:
        # Preserve explicitly modelled optional namespace checks, such as the
        # SecGov Phase-1 consumer namespaces, without evaluating child rules.
        diffs.extend(evaluate_runtime_rules(
            src_k8s, tgt_k8s, schema, component=component, namespace=ns,
            src_env=src_env, tgt_env=tgt_env, namespace_rules_only=True,
        ))

    # Pod comparison. A component schema may ignore generated/ephemeral Pods
    # with the same resource_rules mechanism used for other resource kinds.
    source_pods = src_k8s.get("pods", []) if both_namespaces_exist else []
    target_pods = tgt_k8s.get("pods", []) if both_namespaces_exist else []
    if resource_rules:
        source_pods = [
            pod for pod in source_pods
            if not _should_ignore_resource("Pod", str(pod.get("name", "")), resource_rules)[0]
        ]
        target_pods = [
            pod for pod in target_pods
            if not _should_ignore_resource("Pod", str(pod.get("name", "")), resource_rules)[0]
        ]
    if component == "litellm":
        diffs.extend(_compare_litellm_pods(
            source_pods, target_pods,
            src_env=src_env, tgt_env=tgt_env, component=component, namespace=ns,
        ))
    else:
        diffs.extend(_compare_pods(
            source_pods, target_pods,
            src_env=src_env, tgt_env=tgt_env, component=component, namespace=ns,
        ))

    # Enrich with inspection metadata
    enrich_all_differences(diffs, src_env, tgt_env)

    # Apply schema overrides if schema is provided
    if schema:
        _apply_schema_to_findings(diffs, schema, src_env=src_env, tgt_env=tgt_env)

    # Apply flat comparison rules (backward compat)
    rules = comparison_rules or []
    active_findings: list[dict[str, Any]] = []
    ignored_findings: list[dict[str, Any]] = []
    suppressed_findings: list[dict[str, Any]] = []
    for d in diffs:
        if d.get("_suppress"):
            suppressed_findings.append(d)
            continue
        # Check schema ignore
        if d.get("schema_severity") == "ignore" or d.get("difference_type") == "ignored":
            ignored_findings.append(d)
            continue
        # Check flat rules
        rule = match_comparison_rule(
            rules, d.get("component", ""), d.get("category", ""),
            d.get("resource_name", ""), d.get("key", ""),
        )
        if rule:
            is_ignored, _ = _apply_rule_to_finding(d, rule)
            if is_ignored:
                ignored_findings.append(d)
                continue
        active_findings.append(d)

    diffs = active_findings

    # Assign finding IDs
    _assign_finding_ids(diffs)
    _assign_finding_ids(ignored_findings)

    # Classify
    status_findings = [d for d in diffs if d.get("difference_type") != "pass"]
    critical = [d for d in status_findings if d["severity"] == SEVERITY_CRITICAL]
    warnings = [d for d in status_findings if d["severity"] == SEVERITY_WARNING]
    info = [d for d in status_findings if d["severity"] == SEVERITY_INFO]

    overall_status = STATUS_PASS
    if critical:
        overall_status = SEVERITY_CRITICAL
    elif warnings:
        overall_status = SEVERITY_WARNING
    elif info:
        overall_status = SEVERITY_INFO

    # Area counts
    area_counts: dict[str, int] = {}
    for d in diffs:
        a = d.get("area", AREA_METADATA)
        area_counts[a] = area_counts.get(a, 0) + 1

    # Pass count: resources compared without findings
    compared_resources: set[tuple[str, str]] = set()
    if both_namespaces_exist:
        for k8s_key, _, _ in resource_configs:
            for item in src_k8s.get(k8s_key, []):
                compared_resources.add((k8s_key, item.get("name", "")))
            for item in tgt_k8s.get(k8s_key, []):
                compared_resources.add((k8s_key, item.get("name", "")))
    resources_with_findings = {
        (d.get("category", ""), d.get("resource_name", ""))
        for d in (diffs + ignored_findings)
        if d.get("resource_name")
    }
    pass_count = max(0, len(compared_resources) - len(resources_with_findings))

    # Review needed count
    review_needed_count = sum(1 for d in diffs if d.get("review_needed"))

    # Schema coverage tracking
    coverage = _empty_schema_coverage()
    has_schema = schema is not None and (bool(schema.get("settings")) or bool(resource_rules))
    for d in diffs:
        _classify_finding_schema_coverage(d, schema or {}, resource_rules, coverage)
    for d in ignored_findings:
        _classify_finding_schema_coverage(d, schema or {}, resource_rules, coverage)
    for d in suppressed_findings:
        _classify_finding_schema_coverage(d, schema or {}, resource_rules, coverage)
    coverage["pass_by_schema"] = pass_count

    return {
        "source_environment": src_env,
        "target_environment": tgt_env,
        "component": component,
        "namespace": ns,
        "scope": "Kubernetes comparison",
        "schema_registry_enabled": schema is not None,
        "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "status": overall_status,
        "critical": critical,
        "warnings": warnings,
        "info": info,
        "all_differences": diffs,
        "ignored_findings": ignored_findings,
        "summary": {
            "critical_count": len(critical),
            "warning_count": len(warnings),
            "info_count": len(info),
            "pass_count": pass_count,
            "total_differences": len(diffs),
            "area_counts": area_counts,
            "review_needed_count": review_needed_count,
        },
        "schema_coverage": {
            "has_schema": has_schema,
            "by_schema_rule": coverage["by_schema_rule"],
            "by_fallback": coverage["by_fallback"],
            "ignored_by_schema": coverage["ignored_by_schema"],
            "pass_by_schema": coverage["pass_by_schema"],
            "review_needed": coverage["review_needed"],
        },
    }


def _apply_schema_to_findings(
    findings: list[dict[str, Any]], schema: dict[str, Any], *,
    src_env: str = "", tgt_env: str = "",
) -> None:
    """Apply schema registry severity and compare_mode overrides to findings.

    Mutates findings in place.
    Policy/pattern findings are re-validated per environment and mapped to the
    combined schema-vs-environment result matrix.
    """
    settings = schema.get("settings", {})
    runtime_rules = {
        str(rule.get("id", "")): rule
        for rule in schema.get("runtime_rules", []) or []
        if isinstance(rule, dict) and rule.get("id")
    }
    if not settings and not runtime_rules:
        return

    for f in findings:
        if f.get("difference_type") == "ignored" or f.get("schema_severity") == "ignore":
            f["severity"] = "ignore"
            f["schema_severity"] = "ignore"
            f["compare_mode"] = "ignore"
            f["review_needed"] = False
            _sanitize_ignored_sensitive_configmap_finding(f)
            continue
        key = f.get("key", "")
        if not key:
            continue
        entry = settings.get(key)
        if entry is None and key in runtime_rules:
            runtime_entry = runtime_rules[key]
            f["severity"] = str(runtime_entry.get("severity", SEVERITY_WARNING))
            f["schema_severity"] = f["severity"]
            f["schema_required"] = bool(runtime_entry.get("required", True))
            f["schema_rule_id"] = key
            f["review_needed"] = False
            f["schema_notes"] = str(runtime_entry.get("message", "Runtime structural contract"))
            refs = _normalize_schema_references(runtime_entry)
            if refs:
                f["terraform_references"] = refs
            continue
        if entry is None:
            # No schema entry â€” always fallback to exact mode and surface as warning.
            f["severity"] = SEVERITY_WARNING
            f["schema_severity"] = SEVERITY_WARNING
            f["compare_mode"] = "exact"
            f["schema_required"] = False
            f["review_needed"] = True
            f["schema_notes"] = (
                "No schema entry found for this item; falling back to exact comparison. "
                "Please verify whether this key should be added to the schema."
            )
            f["classification_reason"] = "Unknown schema entry; applied exact fallback."

            if f.get("difference_type") in {
                "value_mismatch", "metadata_difference", "exact_mismatch", "template_mismatch",
                "policy_mismatch", "pattern_mismatch",
            }:
                fallback_result = compare_exact(
                    _finding_compare_value(f, "source", compare_mode="exact"),
                    _finding_compare_value(f, "target", compare_mode="exact"),
                    {},
                    src_env=src_env, tgt_env=tgt_env, key=key,
                )
                if fallback_result["difference_type"] == "pass":
                    f["difference_type"] = "pass"
                    f["message"] = f"Key '{key}' values match under exact fallback."
                else:
                    f["difference_type"] = fallback_result.get("difference_type", "exact_mismatch")
                    f["message"] = fallback_result.get("message", f.get("message", ""))
                    for k in ("source_value_hash", "target_value_hash", "value_redacted", "redaction_reason"):
                        if k in fallback_result:
                            f[k] = fallback_result[k]

            f["difference_types"] = _map_internal_difference_types(f)
            continue

        schema_sev = entry.get("severity", "warning")
        compare_mode = entry.get("compare_mode", "exact")
        schema_required = entry.get("required", True)
        review_needed = entry.get("review_needed", entry.get("need_review", False))
        terraform_refs = _normalize_schema_references(entry)

        f["schema_severity"] = schema_sev
        f["compare_mode"] = compare_mode
        f["schema_required"] = bool(schema_required)
        f["review_needed"] = bool(review_needed)
        if entry.get("id") or entry.get("rule_id") or entry.get("name"):
            f["schema_rule_id"] = entry.get("id") or entry.get("rule_id") or entry.get("name")
        if terraform_refs:
            f["terraform_references"] = terraform_refs
        if entry.get("notes"):
            f["schema_notes"] = entry["notes"]

        if compare_mode == "ignore":
            f["severity"] = SEVERITY_IGNORE
            f["schema_severity"] = SEVERITY_IGNORE
            f["difference_type"] = "ignored"
            f["classification_reason"] = entry.get("notes", "Skipped by schema compare_mode: ignore")
            f["review_needed"] = False
            f["_suppress"] = True
            _sanitize_ignored_sensitive_configmap_finding(f)
            f["difference_types"] = _map_internal_difference_types(f)
            continue

        # Optional schema keys: missing key/resource should not create a finding.
        if schema_required is False and f.get("difference_type") in {
            "missing_in_target", "missing_in_source", "resource_missing", "resource_extra",
        }:
            f["_suppress"] = True
            continue

        if compare_mode in {"template", "policy", "pattern"} and f.get("difference_type") in {
            "value_mismatch", "metadata_difference", "exact_mismatch", "template_mismatch",
            "policy_mismatch", "pattern_mismatch",
        }:
            source_cmp = _finding_compare_value(f, "source", compare_mode=compare_mode)
            target_cmp = _finding_compare_value(f, "target", compare_mode=compare_mode)

            mode_result = run_compare_mode(
                compare_mode,
                source_cmp,
                target_cmp,
                entry,
                src_env=src_env, tgt_env=tgt_env, key=key,
            )

            f["difference_type"] = mode_result.get("difference_type", "pass")
            f["message"] = mode_result.get("message", f.get("message", ""))
            f["severity"] = schema_sev
            if compare_mode == "policy":
                default_status = "pass" if mode_result.get("difference_type") == "pass" else "fail"
                f["source_policy_status"] = mode_result.get("source_policy_status", default_status)
                f["target_policy_status"] = mode_result.get("target_policy_status", default_status)
                f["policy_failures"] = mode_result.get("policy_failures", [])
            elif compare_mode == "pattern":
                default_status = "pass" if mode_result.get("difference_type") == "pass" else "fail"
                f["source_pattern_status"] = mode_result.get("source_pattern_status", default_status)
                f["target_pattern_status"] = mode_result.get("target_pattern_status", default_status)

            for k in ("source_value_hash", "target_value_hash", "value_redacted", "redaction_reason"):
                if k in mode_result:
                    f[k] = mode_result[k]

            if mode_result.get("difference_type") != "pass":
                f["classification_reason"] = mode_result.get("message", f"Schema '{compare_mode}' validation failed for {key}.")
            f["difference_types"] = _map_internal_difference_types(f)
            continue

        # Map schema severity to finding status
        if schema_sev == "ignore":
            f["severity"] = SEVERITY_IGNORE
            f["difference_type"] = "ignored"
            f["classification_reason"] = entry.get("notes", "Skipped by schema severity: ignore")
            f["review_needed"] = False
            f["_suppress"] = True
            _sanitize_ignored_sensitive_configmap_finding(f)
        elif schema_sev in (SEVERITY_CRITICAL, SEVERITY_WARNING, SEVERITY_INFO):
            is_missing_required = (
                schema_required is not False
                and (
                    f.get("difference_type") in {
                        "resource_missing", "resource_extra", "key_missing",
                        "missing_in_target", "missing_in_source",
                    }
                    or "missing_required" in f.get("difference_types", [])
                )
            )
            f["severity"] = _missing_required_severity(schema_sev) if is_missing_required else schema_sev
            if entry.get("notes"):
                f["classification_reason"] = entry["notes"]

        f["difference_types"] = _map_internal_difference_types(f)


def _empty_status_buckets() -> dict[str, list[dict[str, Any]]]:
    return {status: [] for status in USER_STATUS_ORDER}


def _finding_status_group(finding: dict[str, Any], forced: str | None = None) -> str:
    if forced:
        return forced
    diff_type = str(finding.get("difference_type", "")).lower()
    if diff_type == "ignored":
        return "ignored"
    if diff_type == "pass":
        return STATUS_PASS
    sev = str(finding.get("severity", SEVERITY_WARNING)).lower()
    if sev in (SEVERITY_CRITICAL, SEVERITY_WARNING, SEVERITY_INFO):
        return sev
    return SEVERITY_WARNING


def _short_user_message(status: str, difference_types: list[str], fallback: str) -> str:
    if fallback:
        return fallback[:180]
    if status == STATUS_PASS:
        return "Comparison passed."
    if status == "ignored":
        return "Ignored by schema/rules."
    if "schema_mismatch" in difference_types and "environment_mismatch" in difference_types:
        return "Schema and environment mismatch. Check source/target details."
    if "schema_mismatch" in difference_types:
        return "Schema validation mismatch. Check source/target details."
    if "missing_required" in difference_types:
        return "Required setting is missing."
    if "source_only" in difference_types or "target_only" in difference_types:
        return "Setting exists in only one environment."
    if "environment_mismatch" in difference_types:
        return "Environment mismatch between source and target."
    return "Difference detected."


def _extract_schema_observations(
    finding: dict[str, Any], src_env: str, tgt_env: str,
) -> tuple[list[str], list[str]]:
    """Split schema mismatch details into source/target observations."""
    source_obs: list[str] = []
    target_obs: list[str] = []

    for field, bucket in (("source_observation", source_obs), ("target_observation", target_obs)):
        custom = finding.get(field)
        if isinstance(custom, list):
            bucket.extend(str(item) for item in custom if item)
        elif custom:
            bucket.append(str(custom))

    failures = finding.get("policy_failures", [])
    if isinstance(failures, list):
        for item in failures:
            text = str(item)
            m = re.match(r"^(source|target)\s*\([^)]*\):\s*(.*)$", text)
            if m:
                side = m.group(1)
                detail = m.group(2).strip()
                if side == "source":
                    source_obs.append(detail)
                else:
                    target_obs.append(detail)

    # Handle pattern mode messages if explicit policy_failures are not available.
    message = str(finding.get("message", ""))
    if "pattern" in message.lower() and not source_obs and not target_obs:
        if f"source ({src_env}) fails pattern" in message:
            source_obs.append("Pattern validation failed.")
        if f"target ({tgt_env}) fails pattern" in message:
            target_obs.append("Pattern validation failed.")

    if finding.get("source_policy_status") == "fail" and not source_obs:
        source_obs.append("Policy validation failed.")
    if finding.get("target_policy_status") == "fail" and not target_obs:
        target_obs.append("Policy validation failed.")

    return source_obs, target_obs


def _build_side_block(
    finding: dict[str, Any], side: str, env_name: str,
    source_obs: list[str], target_obs: list[str],
) -> dict[str, Any]:
    direction = str(finding.get("direction", "")).lower()
    present = True
    if side == "source" and direction == "target-only":
        present = False
    if side == "target" and direction == "source-only":
        present = False

    block: dict[str, Any] = {
        "environment": env_name,
        "present": present,
        "observation": source_obs if side == "source" else target_obs,
    }

    val_key = "source_value" if side == "source" else "target_value"

    if not finding.get("value_redacted"):
        val = finding.get(val_key)
        if val is not None and str(val) != "":
            block["value"] = str(val)[:200]

    return block


def _to_user_finding(finding: dict[str, Any], status: str, src_env: str, tgt_env: str) -> dict[str, Any]:
    difference_types = _map_internal_difference_types(finding)
    source_obs, target_obs = _extract_schema_observations(finding, src_env, tgt_env)

    schema_check = {
        "compare_mode": finding.get("compare_mode", "exact"),
        "severity": finding.get("schema_severity", finding.get("severity", SEVERITY_WARNING)),
        "required": bool(finding.get("schema_required", True)),
    }
    if finding.get("schema_rule_id"):
        schema_check["rule_id"] = finding.get("schema_rule_id")
    if finding.get("terraform_references"):
        schema_check["terraform_references"] = finding.get("terraform_references", [])

    key = finding.get("key") or finding.get("key_path")
    resource = {
        "kind": finding.get("category", finding.get("resource_type", "")),
        "name": finding.get("resource_name", ""),
    }
    message = (
        str(finding.get("message", ""))
        if finding.get("difference_type") == "contract_mismatch"
        else _short_user_message(status, difference_types, str(finding.get("message", "")))
    )
    result: dict[str, Any] = {
        "status": status,
        "key": key,
        "difference_types": difference_types,
        "message": message,
        "namespace": finding.get("namespace", ""),
        "resource": resource,
        "lookup": {
            "resource": f"{resource.get('kind', '')}/{resource.get('name', '')}",
            "key": key,
            "source": finding.get("how_to_check_source", ""),
            "target": finding.get("how_to_check_target", ""),
        },
        "schema_check": schema_check,
        "source": _build_side_block(finding, "source", src_env, source_obs, target_obs),
        "target": _build_side_block(finding, "target", tgt_env, source_obs, target_obs),
    }

    return result


def _add_findings_to_component_bucket(
    component_bucket: dict[str, list[dict[str, Any]]],
    findings: list[dict[str, Any]],
    src_env: str,
    tgt_env: str,
    forced_status: str | None = None,
) -> None:
    for finding in findings:
        status = _finding_status_group(finding, forced=forced_status)
        component_bucket[status].append(_to_user_finding(finding, status, src_env, tgt_env))


def build_user_facing_comparison(internal_comparison: dict[str, Any]) -> dict[str, Any]:
    """Build simplified user-facing comparison grouped by component and status."""
    source_env = internal_comparison.get("source_environment", "")
    target_env = internal_comparison.get("target_environment", "")
    schema_enabled = bool(internal_comparison.get("schema_registry_enabled", False))

    components_map: dict[str, dict[str, list[dict[str, Any]]]] = {}

    # Aggregate internal shape (multi-component compare)
    if isinstance(internal_comparison.get("components"), list):
        for comp in internal_comparison.get("components", []):
            comp_name = str(comp.get("name") or comp.get("component") or comp.get("namespace") or "unknown")
            bucket = _empty_status_buckets()
            _add_findings_to_component_bucket(
                bucket,
                comp.get("all_differences", []),
                source_env,
                target_env,
            )
            _add_findings_to_component_bucket(
                bucket,
                comp.get("ignored_findings", []),
                source_env,
                target_env,
                forced_status="ignored",
            )
            if comp.get("schema_coverage") is not None:
                bucket["schema_coverage"] = comp.get("schema_coverage", {})
            if comp.get("summary", {}).get("review_needed_count") is not None:
                bucket["review_needed_count"] = comp.get("summary", {}).get("review_needed_count", 0)
            bucket["area_counts"] = comp.get("area_counts", comp.get("summary", {}).get("area_counts", {}))
            bucket["pass_count"] = max(
                len(bucket["pass"]),
                int(comp.get("pass_count", 0) or 0),
                int(comp.get("summary", {}).get("pass_count", 0) or 0),
                int(bucket.get("schema_coverage", {}).get("pass_by_schema", 0) or 0),
            )
            components_map[comp_name] = bucket
    else:
        # Single component internal shape
        comp_name = str(internal_comparison.get("component") or internal_comparison.get("namespace") or "unknown")
        bucket = _empty_status_buckets()
        _add_findings_to_component_bucket(
            bucket,
            internal_comparison.get("all_differences", []),
            source_env,
            target_env,
        )
        _add_findings_to_component_bucket(
            bucket,
            internal_comparison.get("ignored_findings", []),
            source_env,
            target_env,
            forced_status="ignored",
        )
        if internal_comparison.get("schema_coverage") is not None:
            bucket["schema_coverage"] = internal_comparison.get("schema_coverage", {})
        if internal_comparison.get("summary", {}).get("review_needed_count") is not None:
            bucket["review_needed_count"] = internal_comparison.get("summary", {}).get("review_needed_count", 0)
        bucket["pass_count"] = max(
            len(bucket["pass"]),
            int(internal_comparison.get("summary", {}).get("pass_count", 0) or 0),
            int(bucket.get("schema_coverage", {}).get("pass_by_schema", 0) or 0),
        )
        components_map[comp_name] = bucket

    status_counts = {status: 0 for status in USER_STATUS_ORDER}
    for comp_bucket in components_map.values():
        for status in USER_STATUS_ORDER:
            if status == "pass":
                status_counts[status] += int(comp_bucket.get("pass_count", len(comp_bucket.get("pass", []))) or 0)
            else:
                status_counts[status] += len(comp_bucket.get(status, []))

    return {
        "summary": {
            "source": source_env,
            "target": target_env,
            "schema_registry_enabled": schema_enabled,
            "components_compared": len(components_map),
            "status_counts": status_counts,
        },
        "components": components_map,
    }


def generate_user_friendly_markdown(user_comparison: dict[str, Any]) -> str:
    """Render markdown from user-facing comparison JSON."""
    lines: list[str] = []
    summary = user_comparison.get("summary", {})
    components = user_comparison.get("components", {})

    def _md_cell(value: Any, max_len: int = 120) -> str:
        text = str(value or "")[:max_len]
        return text.replace("|", "\\|").replace("\n", " ")

    lines.append("# Environment Comparison Report")
    lines.append("")
    lines.append(f"Source: {summary.get('source', '')}  ")
    lines.append(f"Target: {summary.get('target', '')}  ")
    lines.append(f"Schema registry: {'enabled' if summary.get('schema_registry_enabled') else 'disabled'}  ")
    lines.append(f"Components compared: {summary.get('components_compared', 0)}  ")
    lines.append("")

    lines.append("## Status counts")
    lines.append("")
    lines.append("| Status | Count |")
    lines.append("|---|---:|")
    counts = summary.get("status_counts", {})
    for status in USER_STATUS_ORDER:
        lines.append(f"| {status} | {counts.get(status, 0)} |")
    lines.append("")

    if len(components) > 1:
        lines.append("## Component overview")
        lines.append("")
        lines.append("| Component | Critical | Warning | Info | Pass | Ignored | Affected areas |")
        lines.append("|---|---:|---:|---:|---:|---:|---|")
        for comp_name in sorted(components.keys()):
            comp_bucket = components.get(comp_name, {})
            areas = comp_bucket.get("area_counts", {})
            area_parts = [f"{area}: {count}" for area, count in sorted(areas.items())]
            area_label = ", ".join(area_parts) if area_parts else "—"
            lines.append(
                f"| {comp_name} | {len(comp_bucket.get('critical', []))} "
                f"| {len(comp_bucket.get('warning', []))} | {len(comp_bucket.get('info', []))} "
                f"| {int(comp_bucket.get('pass_count', 0) or 0)} "
                f"| {len(comp_bucket.get('ignored', []))} | {area_label} |"
            )
        lines.append("")

    not_compared_components = summary.get("not_compared_components", [])
    if isinstance(not_compared_components, list) and not_compared_components:
        lines.append("## Not compared by environment profile")
        lines.append("")
        lines.append("| Component | Reason |")
        lines.append("|---|---|")
        for entry in not_compared_components:
            if isinstance(entry, dict):
                lines.append(f"| {_md_cell(entry.get('component', ''))} | {_md_cell(entry.get('reason', ''))} |")
        lines.append("")

    for comp_name in sorted(components.keys()):
        lines.append(f"## Component: {comp_name}")
        lines.append("")
        comp_bucket = components.get(comp_name, {})
        schema_cov = comp_bucket.get("schema_coverage", {})
        if schema_cov:
            lines.append("### Schema Coverage")
            lines.append("")
            if schema_cov.get("has_schema"):
                lines.append("| Metric | Count |")
                lines.append("|---|---:|")
                lines.append(f"| Findings classified by schema rule | {schema_cov.get('by_schema_rule', 0)} |")
                lines.append(f"| Findings using fallback behavior | {schema_cov.get('by_fallback', 0)} |")
                lines.append(f"| Findings ignored by schema | {schema_cov.get('ignored_by_schema', 0)} |")
                lines.append(f"| Pass findings from schema | {schema_cov.get('pass_by_schema', 0)} |")
                lines.append(f"| Review needed | {schema_cov.get('review_needed', 0)} |")
            else:
                lines.append("- No schema file found for this component. Findings use fallback behavior.")
            lines.append("")

        review_needed_count = comp_bucket.get("review_needed_count", 0)
        if review_needed_count:
            lines.append("### Review Needed")
            lines.append("")
            lines.append(f"**{review_needed_count}** finding(s) require reviewer attention.")
            lines.append("")

        for status in USER_STATUS_ORDER:
            findings = comp_bucket.get(status, [])
            if not findings:
                continue
            lines.append(f"### {status} ({len(findings)})")
            lines.append("")
            lines.append("| Difference types | Resource | Key | Lookup | Message | Source observation | Target observation |")
            lines.append("|---|---|---|---|---|---|---|")
            for finding in findings:
                resource = finding.get("resource", {})
                resource_label = f"{resource.get('kind', '')}/{resource.get('name', '')}"
                key = finding.get("key", "")
                lookup = finding.get("lookup", {})
                lookup_label = _md_cell(lookup.get("source") or lookup.get("target") or "")
                diff_types = _md_cell(", ".join(finding.get("difference_types", [])))
                message = _md_cell(finding.get("message", ""))
                source_obs = _md_cell("; ".join(finding.get("source", {}).get("observation", [])))
                target_obs = _md_cell("; ".join(finding.get("target", {}).get("observation", [])))
                lines.append(f"| {diff_types} | {resource_label} | {key} | {lookup_label} | {message} | {source_obs} | {target_obs} |")
            lines.append("")

        ref_rows: list[tuple[str, str, str, dict[str, Any]]] = []
        for status in USER_STATUS_ORDER:
            for finding in comp_bucket.get(status, []):
                schema_check = finding.get("schema_check", {})
                refs = schema_check.get("terraform_references", [])
                if not isinstance(refs, list):
                    continue
                resource = finding.get("resource", {})
                resource_label = f"{resource.get('kind', '')}/{resource.get('name', '')}"
                key = str(finding.get("key") or "")
                rule_id = str(schema_check.get("rule_id") or key or "")
                for ref in refs:
                    if isinstance(ref, dict):
                        ref_rows.append((resource_label, key, rule_id, ref))
        if ref_rows:
            lines.append("### Schema References")
            lines.append("")
            lines.append("| Resource | Key | Rule | Terraform/OpenTofu reference | Reason | Expression |")
            lines.append("|---|---|---|---|---|---|")
            for resource_label, key, rule_id, ref in ref_rows:
                location = str(ref.get("file", ""))
                if ref.get("line") is not None:
                    location += f":{ref.get('line')}"
                    if ref.get("line_end") is not None:
                        location += f"-{ref.get('line_end')}"
                lines.append(
                    f"| {_md_cell(resource_label)} | {_md_cell(key)} | {_md_cell(rule_id)} "
                    f"| {_md_cell(location)} | {_md_cell(ref.get('reason', ''))} "
                    f"| {_md_cell(ref.get('expression', ''))} |"
                )
            lines.append("")

    return "\n".join(lines)


# ---------------------------------------------------------------------------
# CSV Generation
# ---------------------------------------------------------------------------


def generate_findings_csv(findings: list[dict[str, Any]]) -> str:
    """Generate CSV content from structured findings."""
    output = io.StringIO()
    fieldnames = [
        "finding_id", "component", "status", "severity", "configured_severity", "difference_type", "compare_mode",
        "source_env", "target_env", "namespace", "resource_type",
        "resource_name", "key", "source_value", "target_value", "difference_types",
        "value_redacted", "redaction_reason", "message",
        "classification_reason", "schema_notes", "schema_rule_id", "terraform_references", "review_needed",
        "how_to_check_source", "how_to_check_target",
    ]
    writer = csv.DictWriter(output, fieldnames=fieldnames, extrasaction="ignore")
    writer.writeheader()
    for f in findings:
        if f.get("value_redacted"):
            source_value = ""
            target_value = ""
        else:
            source_value = str(f.get("source_value", ""))[:200]
            target_value = str(f.get("target_value", ""))[:200]
        status = _finding_status_group(f)
        configured_severity = f.get("schema_severity", f.get("severity", ""))
        row = {
            "finding_id": f.get("finding_id", ""),
            "component": f.get("component", ""),
            "status": status,
            "severity": status,
            "configured_severity": configured_severity,
            "difference_type": f.get("difference_type", ""),
            "compare_mode": f.get("compare_mode", "exact"),
            "source_env": f.get("source_environment", ""),
            "target_env": f.get("target_environment", ""),
            "namespace": f.get("namespace", ""),
            "resource_type": f.get("resource_type", f.get("category", "")),
            "resource_name": f.get("resource_name", ""),
            "key": f.get("key", ""),
            "source_value": source_value,
            "target_value": target_value,
            "difference_types": ",".join(f.get("difference_types", []))
            if isinstance(f.get("difference_types"), list)
            else str(f.get("difference_types", "")),
            "value_redacted": f.get("value_redacted", False),
            "redaction_reason": f.get("redaction_reason", ""),
            "message": f.get("message", ""),
            "classification_reason": f.get("classification_reason", ""),
            "schema_notes": f.get("schema_notes", ""),
            "schema_rule_id": f.get("schema_rule_id", ""),
            "terraform_references": json.dumps(f.get("terraform_references", []), default=str),
            "review_needed": f.get("review_needed", False),
            "how_to_check_source": f.get("how_to_check_source", ""),
            "how_to_check_target": f.get("how_to_check_target", ""),
        }
        writer.writerow(row)
    return output.getvalue()


# ---------------------------------------------------------------------------
# Report Generation
# ---------------------------------------------------------------------------


def generate_markdown_report(comparison: dict[str, Any], source: dict[str, Any], target: dict[str, Any]) -> str:
    """Generate markdown comparison report with drill-down by area."""
    lines: list[str] = []
    src_env = comparison.get("source_environment", "")
    tgt_env = comparison.get("target_environment", "")
    component = comparison.get("component", "")
    namespace = comparison.get("namespace", "")
    summary = comparison.get("summary", {})
    area_counts = summary.get("area_counts", {})
    schema_enabled = comparison.get("schema_registry_enabled", False)

    lines.append("# Environment Comparison Report")
    lines.append("")
    lines.append(f"Source: {src_env}  ")
    lines.append(f"Target: {tgt_env}  ")
    lines.append(f"Scope: Kubernetes comparison  ")
    lines.append(f"Schema registry: {'enabled' if schema_enabled else 'disabled'}  ")
    lines.append(f"Component: {component}  ")
    lines.append(f"Namespace: {namespace}  ")
    lines.append(f"Timestamp: {comparison.get('timestamp_utc', '')}  ")
    lines.append("")

    # Overall status counts
    lines.append("## Overall status counts")
    lines.append("")
    lines.append("| Status | Count |")
    lines.append("|---|---:|")
    lines.append(f"| critical | {summary.get('critical_count', 0)} |")
    lines.append(f"| warning | {summary.get('warning_count', 0)} |")
    lines.append(f"| info | {summary.get('info_count', 0)} |")
    lines.append(f"| pass | {summary.get('pass_count', 0)} |")
    lines.append("")

    # Area summary
    if area_counts:
        lines.append("## Difference areas")
        lines.append("")
        lines.append("| Area | Count |")
        lines.append("|------|------:|")
        for area_name in sorted(area_counts.keys()):
            lines.append(f"| {area_name} | {area_counts[area_name]} |")
        lines.append("")

    # Detailed findings
    all_diffs = comparison.get("all_differences", [])
    if all_diffs:
        lines.append(f"## Detailed findings: {component}")
        lines.append("")
        lines.append("| Status | Compare mode | Resource | Key | Difference | Reason |")
        lines.append("|---|---|---|---|---|---|")
        for d in all_diffs:
            sev = d.get("severity", "info")
            mode = d.get("compare_mode", "exact")
            res_name = d.get("resource_name", "")
            key_name = d.get("key", "")
            diff_msg = d.get("message", "")[:100]
            reason = d.get("classification_reason", "")[:60]
            lines.append(f"| {sev} | {mode} | {res_name} | {key_name} | {diff_msg} | {reason} |")
        lines.append("")
    else:
        lines.append("## Detailed findings")
        lines.append("")
        lines.append("No differences detected.")
        lines.append("")

    # Resource summary
    lines.append("## Resource summary")
    lines.append("")
    lines.append("| Resource | Source Count | Target Count |")
    lines.append("|----------|-------------|--------------|")
    src_k8s = source.get("kubernetes", {})
    tgt_k8s = target.get("kubernetes", {})
    for resource_type in ("deployments", "statefulsets", "pods", "services", "endpoints", "ingresses", "configmaps", "secrets", "hpa", "pvc"):
        src_count = len(src_k8s.get(resource_type, []))
        tgt_count = len(tgt_k8s.get(resource_type, []))
        marker = " âš ï¸" if src_count != tgt_count else ""
        lines.append(f"| {resource_type.capitalize()} | {src_count} | {tgt_count}{marker} |")
    lines.append("")

    # Schema coverage summary
    schema_cov = comparison.get("schema_coverage", {})
    if schema_cov:
        lines.append("## Schema Coverage Summary")
        lines.append("")
        if schema_cov.get("has_schema"):
            cov_header = "| Metric | Count |"
            cov_sep = "|--------|------:|"
            lines.append(cov_header)
            lines.append(cov_sep)
            lines.append(f"| Findings classified by schema rule | {schema_cov.get('by_schema_rule', 0)} |")
            lines.append(f"| Findings using fallback behavior | {schema_cov.get('by_fallback', 0)} |")
            lines.append(f"| Findings ignored by schema | {schema_cov.get('ignored_by_schema', 0)} |")
            lines.append(f"| Pass findings from schema | {schema_cov.get('pass_by_schema', 0)} |")
            lines.append(f"| Review needed | {schema_cov.get('review_needed', 0)} |")
        else:
            lines.append("- No schema file found for this component. All findings use fallback behavior.")
        lines.append("")

    # Review-needed findings
    _rn_count = comparison.get("summary", {}).get("review_needed_count", 0)
    if _rn_count > 0:
        lines.append("## Review Needed")
        lines.append("")
        lines.append(f"**{_rn_count}** finding(s) require reviewer attention.")
        lines.append("")

    return "\n".join(lines)


def generate_step_summary(comparison: dict[str, Any], scope_label: str = "") -> str:
    """Generate concise GitHub Step Summary."""
    lines: list[str] = []
    src_env = comparison.get("source_environment", "")
    tgt_env = comparison.get("target_environment", "")
    component = comparison.get("component", "")
    summary = comparison.get("summary", {})
    area_counts = summary.get("area_counts", {})
    schema_enabled = comparison.get("schema_registry_enabled", False)
    scope = scope_label or component
    status_buckets = _empty_status_buckets()
    _add_findings_to_component_bucket(
        status_buckets,
        comparison.get("all_differences", []),
        src_env=src_env,
        tgt_env=tgt_env,
    )
    _add_findings_to_component_bucket(
        status_buckets,
        comparison.get("ignored_findings", []),
        src_env=src_env,
        tgt_env=tgt_env,
        forced_status="ignored",
    )
    status_counts = {status: len(items) for status, items in status_buckets.items()}
    status_counts["pass"] = max(
        status_counts["pass"], int(summary.get("pass_count", 0) or 0),
    )

    lines.append("# Environment Comparison Summary")
    lines.append("")
    lines.append(f"Source: {src_env}  ")
    lines.append(f"Target: {tgt_env}  ")
    lines.append(f"Scope: Kubernetes comparison  ")
    lines.append(f"Schema registry: {'enabled' if schema_enabled else 'disabled'}  ")
    lines.append(f"Components: {scope}")
    lines.append("")

    lines.append("## Overall status counts")
    lines.append("")
    lines.append("| Status | Count |")
    lines.append("|---|---:|")
    lines.append(f"| critical | {status_counts.get('critical', 0)} |")
    lines.append(f"| warning | {status_counts.get('warning', 0)} |")
    lines.append(f"| info | {status_counts.get('info', 0)} |")
    lines.append(f"| pass | {status_counts.get('pass', 0)} |")
    lines.append("")

    # Component overview
    area_summary_parts = [f"{a}: {c}" for a, c in sorted(area_counts.items())]
    area_summary_str = ", ".join(area_summary_parts) if area_summary_parts else "none"
    ignored_count = len(comparison.get("ignored_findings", []))
    lines.append("## Component overview")
    lines.append("")
    lines.append("| Component | Critical | Warning | Info | Pass | Ignored | Affected areas |")
    lines.append("|---|---:|---:|---:|---:|---:|---|")
    lines.append(
        f"| {component} | {status_counts.get('critical', 0)} "
        f"| {status_counts.get('warning', 0)} | {status_counts.get('info', 0)} "
        f"| {status_counts.get('pass', 0)} | {ignored_count} "
        f"| {area_summary_str} |"
    )
    lines.append("")
    lines.append("> Full technical details are available in the artifacts.")
    lines.append("")

    return "\n".join(lines)


def generate_all_markdown_report(aggregate: dict[str, Any], scope_label: str = "") -> str:
    """Generate aggregate markdown report for all/multi-component mode."""
    lines: list[str] = []
    src_env = aggregate["source_environment"]
    tgt_env = aggregate["target_environment"]
    summary = aggregate["summary"]
    components = aggregate["components"]
    scope = scope_label or aggregate.get("scope", "all components")
    schema_enabled = aggregate.get("schema_registry_enabled", False)

    lines.append("# Environment Comparison Summary")
    lines.append("")
    lines.append(f"Source: {src_env}  ")
    lines.append(f"Target: {tgt_env}  ")
    lines.append(f"Scope: Kubernetes comparison  ")
    lines.append(f"Schema registry: {'enabled' if schema_enabled else 'disabled'}  ")
    lines.append(f"Components: {scope}")
    lines.append("")

    lines.append("## Overall status counts")
    lines.append("")
    lines.append("| Status | Count |")
    lines.append("|---|---:|")
    lines.append(f"| critical | {summary.get('critical_count', 0)} |")
    lines.append(f"| warning | {summary.get('warning_count', 0)} |")
    lines.append(f"| info | {summary.get('info_count', 0)} |")
    lines.append(f"| pass | {summary.get('components_passed', 0)} |")
    lines.append("")

    # Component overview
    lines.append("## Component overview")
    lines.append("")
    lines.append("| Component | Critical | Warning | Info | Pass | Ignored | Affected areas |")
    lines.append("|---|---:|---:|---:|---:|---:|---|")
    for comp in components:
        comp_areas = comp.get("area_counts", {})
        area_parts = [f"{a}: {c}" for a, c in sorted(comp_areas.items())]
        area_str = ", ".join(area_parts) if area_parts else "â€”"
        comp_pass = 1 if comp["critical_count"] == 0 and comp["warning_count"] == 0 and comp["info_count"] == 0 else 0
        ignored = len(comp.get("ignored_findings", []))
        lines.append(
            f"| {comp['name']} | {comp['critical_count']} "
            f"| {comp['warning_count']} | {comp['info_count']} | {comp_pass} "
            f"| {ignored} | {area_str} |"
        )
    lines.append("")

    # Detailed findings per component (limited to avoid huge reports)
    for comp in components:
        all_diffs = comp.get("all_differences", [])
        if not all_diffs:
            continue
        lines.append(f"## Detailed findings: {comp['name']}")
        lines.append("")
        lines.append("| Status | Compare mode | Resource | Key | Difference | Reason |")
        lines.append("|---|---|---|---|---|---|")
        for d in all_diffs:
            sev = d.get("severity", "info")
            mode = d.get("compare_mode", "exact")
            res_name = d.get("resource_name", "")
            key_name = d.get("key", "")
            diff_msg = d.get("message", "")[:100]
            reason = d.get("classification_reason", "")[:60]
            lines.append(f"| {sev} | {mode} | {res_name} | {key_name} | {diff_msg} | {reason} |")
        lines.append("")

    # Schema coverage per component
    any_coverage = any(c.get("schema_coverage") for c in components)
    if any_coverage:
        lines.append("## Aggregate Schema Coverage")
        lines.append("")
        lines.append("| Component | Has Schema | By Rule | Fallback | Ignored | Pass | Review Needed |")
        lines.append("|---|:---:|---:|---:|---:|---:|---:|")
        for comp in components:
            sc = comp.get("schema_coverage", {})
            has = "yes" if sc.get("has_schema") else "no"
            lines.append(
                f"| {comp['name']} | {has} "
                f"| {sc.get('by_schema_rule', 0)} | {sc.get('by_fallback', 0)} "
                f"| {sc.get('ignored_by_schema', 0)} | {sc.get('pass_by_schema', 0)} "
                f"| {sc.get('review_needed', 0)} |"
            )
        lines.append("")

    # Aggregate review-needed
    total_rn = sum(c.get("review_needed_count", 0) for c in components)
    if total_rn > 0:
        lines.append("## Review Needed")
        lines.append("")
        lines.append(f"**{total_rn}** finding(s) across all components require reviewer attention.")
        lines.append("")
        for comp in components:
            rn_count = comp.get("review_needed_count", 0)
            if rn_count > 0:
                lines.append(f"- **{comp['name']}**: {rn_count} finding(s)")
        lines.append("")

    return "\n".join(lines)


def generate_all_step_summary(aggregate: dict[str, Any], scope_label: str = "") -> str:
    """Generate GitHub Step Summary for all/multi-component mode."""
    lines: list[str] = []
    src_env = aggregate["source_environment"]
    tgt_env = aggregate["target_environment"]
    components = aggregate["components"]
    scope = scope_label or "all components"
    schema_enabled = aggregate.get("schema_registry_enabled", False)
    user_aggregate = build_user_facing_comparison(aggregate)
    summary = user_aggregate.get("summary", {})
    status_counts = summary.get("status_counts", {})

    lines.append("# Environment Comparison Summary")
    lines.append("")
    lines.append(f"Source: {src_env}  ")
    lines.append(f"Target: {tgt_env}  ")
    lines.append(f"Scope: Kubernetes comparison  ")
    lines.append(f"Schema registry: {'enabled' if schema_enabled else 'disabled'}  ")
    lines.append(f"Components: {scope}")
    lines.append("")

    lines.append("## Overall status counts")
    lines.append("")
    lines.append("| Status | Count |")
    lines.append("|---|---:|")
    lines.append(f"| critical | {status_counts.get('critical', 0)} |")
    lines.append(f"| warning | {status_counts.get('warning', 0)} |")
    lines.append(f"| info | {status_counts.get('info', 0)} |")
    lines.append(f"| pass | {status_counts.get('pass', 0)} |")
    lines.append("")

    lines.append("## Component overview")
    lines.append("")
    lines.append("| Component | Critical | Warning | Info | Pass | Ignored | Affected areas |")
    lines.append("|---|---:|---:|---:|---:|---:|---|")
    for comp in components:
        comp_areas = comp.get("area_counts", {})
        area_parts = [f"{a}: {c}" for a, c in sorted(comp_areas.items())]
        area_str = ", ".join(area_parts) if area_parts else "â€”"
        comp_bucket = user_aggregate.get("components", {}).get(comp["name"], {})
        ignored = len(comp.get("ignored_findings", []))
        lines.append(
            f"| {comp['name']} | {len(comp_bucket.get('critical', []))} "
            f"| {len(comp_bucket.get('warning', []))} | {len(comp_bucket.get('info', []))} "
            f"| {int(comp_bucket.get('pass_count', 0) or 0)} "
            f"| {ignored} | {area_str} |"
        )
    lines.append("")
    not_compared_components = aggregate.get("not_compared_components", [])
    if isinstance(not_compared_components, list) and not_compared_components:
        lines.append("## Not compared by environment profile")
        lines.append("")
        lines.append("| Component | Reason |")
        lines.append("|---|---|")
        for entry in not_compared_components:
            if isinstance(entry, dict):
                lines.append(f"| {entry.get('component', '')} | {entry.get('reason', '')} |")
        lines.append("")
    lines.append("> Full technical details are available in the artifacts.")
    lines.append("")

    return "\n".join(lines)


# ---------------------------------------------------------------------------
# Schema Template / Bootstrap Generation
# ---------------------------------------------------------------------------


def generate_rules_template_from_snapshot(
    snapshot: dict[str, Any], component: str = "",
) -> dict[str, Any]:
    """Generate a starter rules template from an existing snapshot.

    Kept for backward compat with generate-rules-template command.
    """
    k8s = snapshot.get("kubernetes", {})
    component = component or snapshot.get("run", {}).get("component", "unknown")
    namespace = snapshot.get("run", {}).get("namespace", component)
    rules_list: list[dict[str, Any]] = []

    for res_type, k8s_key, critical in [
        ("Deployment", "deployments", True), ("StatefulSet", "statefulsets", True),
        ("Service", "services", True), ("Ingress", "ingresses", False),
        ("HPA", "hpa", False), ("PVC", "pvc", False),
    ]:
        for item in k8s.get(k8s_key, []):
            name = item.get("name", "")
            if _is_noisy_resource(name):
                rules_list.append({
                    "component": component, "namespace": namespace,
                    "resource_type": res_type, "resource_name": name,
                    "key": None, "required": False, "ignore": True,
                    "reason": "Platform-generated resource; typically noisy",
                })
                continue
            rules_list.append({
                "component": component, "namespace": namespace,
                "resource_type": res_type, "resource_name": name,
                "key": None, "required": True, "ignore": False,
                "severity_if_missing": "critical" if critical else "warning",
                "reason": "Generated from source snapshot; review required",
            })

    for cm in k8s.get("configmaps", []):
        cm_name = cm.get("name", "")
        if _is_noisy_resource(cm_name):
            rules_list.append({
                "component": component, "namespace": namespace,
                "resource_type": "ConfigMap", "resource_name": cm_name,
                "key": None, "required": False, "ignore": True,
                "reason": "Platform-generated resource; typically noisy",
            })
            continue
        rules_list.append({
            "component": component, "namespace": namespace,
            "resource_type": "ConfigMap", "resource_name": cm_name,
            "key": None, "required": True, "ignore": False,
            "severity_if_missing": "warning",
            "reason": "Generated from source snapshot; review required",
        })
        for key in cm.get("keys", []):
            entry: dict[str, Any] = {
                "component": component, "namespace": namespace,
                "resource_type": "ConfigMap", "resource_name": cm_name,
                "key": key, "required": True, "ignore": False,
                "severity_if_missing": "warning",
                "severity_if_value_mismatch": "warning",
                "value_pattern": None,
                "reason": "Generated from source snapshot; review required",
            }
            if _is_sensitive_key(key):
                entry["reason"] = "Sensitive key; value never exposed"
            rules_list.append(entry)

    for s in k8s.get("secrets", []):
        s_name = s.get("name", "")
        if _is_noisy_resource(s_name):
            rules_list.append({
                "component": component, "namespace": namespace,
                "resource_type": "Secret", "resource_name": s_name,
                "key": None, "required": False, "ignore": True,
                "reason": "Platform-generated resource; typically noisy",
            })
            continue
        rules_list.append({
            "component": component, "namespace": namespace,
            "resource_type": "Secret", "resource_name": s_name,
            "key": None, "required": False, "ignore": False,
            "severity_if_missing": "warning",
            "reason": "Generated from source snapshot; review required",
        })
        for key in s.get("keys", []):
            rules_list.append({
                "component": component, "namespace": namespace,
                "resource_type": "Secret", "resource_name": s_name,
                "key": key, "required": True, "ignore": False,
                "severity_if_missing": "warning",
                "reason": "Generated from source snapshot; review required",
            })

    return {"rules": rules_list}


def generate_schema_template(
    snapshots: list[dict[str, Any]], component: str = "",
) -> dict[str, Any]:
    """Generate a draft schema template from one or more snapshot files.

    Produces a schema with one entry per discovered key, using conservative
    defaults (severity: warning, compare_mode: exact, review_needed: true).
    """
    settings: dict[str, dict[str, Any]] = {}
    seen_values: dict[str, list[str]] = {}  # key -> list of values across envs

    for snapshot in snapshots:
        k8s = snapshot.get("kubernetes", {})
        env = snapshot.get("run", {}).get("environment", "unknown")

        # ConfigMap keys
        for cm in k8s.get("configmaps", []):
            for key in cm.get("keys", []):
                if key not in settings:
                    if _is_sensitive_key(key):
                        settings[key] = {
                            "severity": "critical",
                            "compare_mode": "exact",
                            "required": True,
                            "review_needed": True,
                            "notes": "Sensitive key; metadata-only presence contract. Review required.",
                        }
                    else:
                        settings[key] = {
                            "severity": "warning",
                            "compare_mode": "exact",
                            "required": True,
                            "review_needed": True,
                            "notes": "Generated from snapshots; review required",
                        }
                # Track values for env-specific detection
                values = cm.get("values", {})
                if key in values and not _is_sensitive_key(key):
                    val = values[key] if not isinstance(values[key], dict) else None
                    if val:
                        seen_values.setdefault(key, []).append(str(val))

        # Secret keys
        for secret in k8s.get("secrets", []):
            for key in secret.get("keys", []):
                if key not in settings:
                    settings[key] = {
                        "severity": "critical",
                        "compare_mode": "exact",
                        "required": True,
                        "review_needed": True,
                        "notes": "Secret key; metadata-only presence contract. Review required.",
                    }

    # Detect environment-specific values and suggest template mode
    env_patterns = [r"(dev|prod|demo|devops)\d{2,}", r"dev\d+", r"prod\d+"]
    for key, values in seen_values.items():
        if key not in settings:
            continue
        for val in values:
            for pat in env_patterns:
                if re.search(pat, val, re.IGNORECASE):
                    settings[key]["compare_mode"] = "template"
                    settings[key]["env_tokens"] = [
                        {"pattern": r"(dev|prod|demo|devops)\d{2,}", "placeholder": "{ENV}"},
                    ]
                    settings[key]["notes"] = "Detected environment-specific value; template mode suggested. Review required."
                    break

    return {"settings": settings}


def _extract_hcl_braced_body(text: str, opening_brace: int) -> tuple[str, int]:
    """Return a braced HCL body's text and the index after its closing brace.

    This deliberately supports only structural brace matching. Quoted strings
    and HCL comments are skipped so braces inside either do not affect nesting.
    """
    if opening_brace >= len(text) or text[opening_brace] != "{":
        raise ValueError("Expected an opening brace")

    depth = 0
    index = opening_brace
    in_string = False
    escaped = False
    line_comment = False
    block_comment = False

    while index < len(text):
        char = text[index]
        next_char = text[index + 1] if index + 1 < len(text) else ""

        if line_comment:
            if char == "\n":
                line_comment = False
            index += 1
            continue

        if block_comment:
            if char == "*" and next_char == "/":
                block_comment = False
                index += 2
            else:
                index += 1
            continue

        if in_string:
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == '"':
                in_string = False
            index += 1
            continue

        if char == '"':
            in_string = True
        elif char == "#":
            line_comment = True
        elif char == "/" and next_char == "/":
            line_comment = True
            index += 1
        elif char == "/" and next_char == "*":
            block_comment = True
            index += 1
        elif char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                return text[opening_brace + 1:index], index + 1

        index += 1

    raise ValueError("Unterminated HCL object")


def extract_tfvars_object_map(
    tfvars_paths: list[str | Path],
    variable_name: str,
    allowed_fields: set[str],
) -> dict[str, dict[str, str]]:
    """Extract a map of flat string objects from ordered tfvars files.

    The files are evaluated in Terraform variable-file precedence order: when
    a later file declares ``variable_name``, its whole map replaces the earlier
    value. Only explicitly allow-listed string fields are returned, which keeps
    callers from accidentally extracting passwords or other secret values.

    This is intentionally a narrow extension of the existing metadata-only
    Terraform source scanner, not a general HCL evaluator.
    """
    if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_-]*", variable_name):
        raise ValueError(f"Invalid Terraform variable name: {variable_name!r}")
    if not allowed_fields or any(
        not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_-]*", field)
        for field in allowed_fields
    ):
        raise ValueError("allowed_fields must contain valid Terraform identifiers")

    variable_pattern = re.compile(
        rf"(?m)^\s*{re.escape(variable_name)}\s*=\s*(\{{)"
    )
    entry_pattern = re.compile(
        r'(?m)^\s*(?:"([^"]+)"|([A-Za-z_][A-Za-z0-9_-]*))\s*=\s*(\{)'
    )
    field_pattern = re.compile(
        r'(?m)^\s*([A-Za-z_][A-Za-z0-9_-]*)\s*=\s*"((?:\\.|[^"\\])*)"'
    )

    extracted: dict[str, dict[str, str]] = {}
    found_value = False

    for raw_path in tfvars_paths:
        path = Path(raw_path)
        if not path.is_file():
            continue

        text = path.read_text(encoding="utf-8")
        matches = list(variable_pattern.finditer(text))
        if not matches:
            continue

        # Duplicate variable assignments in one tfvars file are invalid HCL;
        # use the last one here so diagnostics still reflect normal precedence.
        variable_match = matches[-1]
        map_body, _ = _extract_hcl_braced_body(text, variable_match.start(1))
        current: dict[str, dict[str, str]] = {}
        position = 0

        while True:
            entry_match = entry_pattern.search(map_body, position)
            if entry_match is None:
                break

            entry_name = entry_match.group(1) or entry_match.group(2)
            entry_body, entry_end = _extract_hcl_braced_body(
                map_body, entry_match.start(3)
            )
            fields: dict[str, str] = {}
            for field_match in field_pattern.finditer(entry_body):
                field_name = field_match.group(1)
                if field_name in allowed_fields:
                    fields[field_name] = json.loads(
                        f'"{field_match.group(2)}"'
                    )
            current[entry_name] = fields
            position = entry_end

        extracted = current
        found_value = True

    return extracted if found_value else {}


def resolve_tfvars_files(
    component_dir: str | Path,
    *,
    environment_type: str = "",
    environment_name: str = "",
) -> list[Path]:
    """Return existing tfvars files in the repository's deployment order."""
    tfvars_dir = Path(component_dir) / "tfvars"
    candidates = [tfvars_dir / "base.tfvars"]

    for value in (environment_type, environment_name):
        safe_value = value.strip()
        if safe_value and re.fullmatch(r"[A-Za-z0-9_-]+", safe_value):
            candidate = tfvars_dir / f"{safe_value}.tfvars"
            if candidate not in candidates:
                candidates.append(candidate)

    return [path for path in candidates if path.is_file()]


def collect_terraform_alignment_context(
    component: str, *,
    terraform_root: str = "",
) -> dict[str, Any]:
    """Collect non-sensitive Terraform alignment hints for a component."""
    base_root = Path(terraform_root).expanduser()
    if not base_root.exists() or not terraform_root:
        return {
            "enabled": False,
            "reason": "Terraform root path not provided or not found",
        }

    component_dir = base_root / component
    if not component_dir.exists():
        return {
            "enabled": False,
            "reason": f"Terraform component directory not found: {component_dir}",
        }

    tf_files = sorted(component_dir.glob("*.tf"))
    if not tf_files:
        return {
            "enabled": False,
            "reason": f"No Terraform files found under {component_dir}",
        }

    var_re = re.compile(r"^\s*variable\s+\"([^\"]+)\"")
    resource_re = re.compile(r"^\s*resource\s+\"([^\"]+)\"\s+\"([^\"]+)\"")

    variables: set[str] = set()
    resources: set[tuple[str, str]] = set()
    helm_resources: list[str] = []
    source_refs: list[dict[str, Any]] = []

    for path in tf_files:
        try:
            text = path.read_text(encoding="utf-8")
        except Exception:
            continue
        try:
            display_path = str(path.relative_to(base_root.parent)).replace("\\", "/")
        except ValueError:
            display_path = str(path).replace("\\", "/")

        for line_no, line in enumerate(text.splitlines(), start=1):
            var_match = var_re.match(line)
            if var_match:
                var_name = var_match.group(1).strip()
                variables.add(var_name)
                source_refs.append({
                    "type": "terraform_variable",
                    "file": display_path,
                    "line": line_no,
                    "name": var_name,
                })
                continue

            resource_match = resource_re.match(line)
            if resource_match:
                resource_type = resource_match.group(1).strip()
                resource_name = resource_match.group(2).strip()
                resources.add((resource_type, resource_name))
                source_refs.append({
                    "type": "terraform_resource",
                    "file": display_path,
                    "line": line_no,
                    "resource_type": resource_type,
                    "name": resource_name,
                })
                if resource_type == "helm_release":
                    helm_resources.append(resource_name)

    return {
        "enabled": True,
        "terraform_root": str(base_root),
        "component_dir": str(component_dir),
        "files": [path.name for path in tf_files],
        "variables": sorted(variables),
        "resource_types": sorted({r[0] for r in resources}),
        "resource_names": sorted({r[1] for r in resources}),
        "resources": [{"type": rtype, "name": name} for rtype, name in sorted(resources)],
        "helm_releases": sorted(set(helm_resources)),
        "source_refs": sorted(source_refs, key=lambda r: (r.get("file", ""), r.get("line", 0), r.get("name", ""))),
    }


def generate_schema_bootstrap(
    snapshots: list[dict[str, Any]], component: str = "",
    terraform_context: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Generate a schema bootstrap package from snapshots.

    Extracts ConfigMap metadata without raw Secret values or derived fields.
    """
    keys_data: list[dict[str, Any]] = []

    for snapshot in snapshots:
        k8s = snapshot.get("kubernetes", {})
        env = snapshot.get("run", {}).get("environment", "unknown")
        comp = snapshot.get("run", {}).get("component", component)

        for cm in k8s.get("configmaps", []):
            cm_name = cm.get("name", "")
            for key in cm.get("keys", []):
                entry: dict[str, Any] = {
                    "component": comp, "environment": env,
                    "resource_type": "ConfigMap", "resource_name": cm_name,
                    "key": key, "value_type": "plain",
                }
                if _is_sensitive_key(key):
                    entry["value_type"] = "redacted"
                    entry["value"] = "***REDACTED***"
                elif "values" in cm:
                    val = cm["values"].get(key)
                    if isinstance(val, dict) and val.get("value_redacted"):
                        entry["value_type"] = "redacted"
                        entry["value"] = "***REDACTED***"
                    elif isinstance(val, dict) and val.get("_type") == "safe_value":
                        entry["value_type"] = "plain"
                        entry["value"] = str(val.get("value", ""))[:200]
                        entry["value_hash"] = val.get("value_hash", "")
                        entry["value_truncated"] = val.get("value_truncated", False)
                    elif val is not None:
                        entry["value"] = str(val)[:200]
                        entry["value_truncated"] = len(str(val)) > 200
                keys_data.append(entry)

        for secret_index, secret in enumerate(k8s.get("secrets", []), start=1):
            for key_index, _ in enumerate(secret.get("keys", []), start=1):
                keys_data.append({
                    "component": comp, "environment": env,
                    "resource_type": "Secret", "resource_name": f"Secret#{secret_index}",
                    "resource_name_redacted": True,
                    "key": f"key#{key_index}", "key_redacted": True, "value_type": "redacted",
                    "value_redacted": True,
                    "redaction_reason": "secret metadata omitted from schema bootstrap",
                })

    return {
        "component": component,
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "keys_count": len(keys_data),
        "keys": keys_data,
        "terraform_context": terraform_context or {"enabled": False, "reason": "Not provided"},
        "instructions": (
            "Use this file as input for a GenAI agent to generate a schema file. "
            "The agent should classify each key with severity, compare_mode, and notes. "
            "Raw Secret values and all value-derived Secret fields are never included. "
            "Secret entries are redacted metadata only. If Terraform context is enabled, "
            "derive schema rules from both Kubernetes snapshots and Terraform usage, and add "
            "metadata-only source_refs with Terraform file names, line numbers, and short reasons "
            "where the source line is clear."
        ),
    }


# ---------------------------------------------------------------------------
# Heuristic Schema Suggestions
# ---------------------------------------------------------------------------

# Patterns for Kubernetes-generated / noise resources
_KUBE_NOISE_CONFIGMAPS: Final[set[str]] = {"kube-root-ca.crt"}
_HELM_SECRET_PATTERN: Final[str] = r"^sh\.helm\.release\.v1\."

# Port-like key patterns
_PORT_KEY_PATTERN: Final[re.Pattern[str]] = re.compile(r"(?:_PORT|_port|PORT_)$|^port$", re.IGNORECASE)

# Boolean value pattern
_BOOLEAN_PATTERN: Final[str] = r"^(true|false)$"


def suggest_compare_mode(
    key: str, value: Any, *,
    resource_type: str = "ConfigMap", resource_name: str = "",
    src_env: str = "", tgt_env: str = "",
    source_val: Any = None, target_val: Any = None,
) -> dict[str, Any]:
    """Suggest a compare_mode and severity for a key based on heuristics.

    Returns a dict with: compare_mode, severity, pattern/env_tokens/policy (if applicable),
    review_needed, reason, review_priority.
    """
    # Unwrap safe_value if needed
    raw_val = value
    if isinstance(value, dict) and value.get("_type") == "safe_value":
        raw_val = value.get("value", "")

    val_str = str(raw_val) if raw_val is not None else ""

    # A. Kubernetes noise (kube-root-ca.crt, helm release secrets)
    if resource_name in _KUBE_NOISE_CONFIGMAPS:
        return {
            "compare_mode": "ignore", "severity": "ignore",
            "required": True,
            "review_needed": False, "reason": "Kubernetes-generated resource (noise)",
            "review_priority": "low",
        }
    if re.match(_HELM_SECRET_PATTERN, resource_name):
        return {
            "compare_mode": "ignore", "severity": "ignore",
            "required": True,
            "review_needed": False, "reason": "Helm release metadata secret",
            "review_priority": "low",
        }

    # B. Secret keys -> metadata-only presence checks.
    if resource_type == "Secret" or _is_sensitive_key(key):
        return {
            "compare_mode": "exact", "severity": "critical",
            "required": True,
            "review_needed": True, "reason": "Secret key presence only; values are never collected",
            "review_priority": "high",
        }

    # C. Environment-specific values -> template
    env_patterns = [r"(devops|dev|demo|test|prod)\d{2,}"]
    if src_env:
        env_patterns.append(re.escape(src_env))
    if tgt_env:
        env_patterns.append(re.escape(tgt_env))
    for pat in env_patterns:
        if val_str and re.search(pat, val_str, re.IGNORECASE):
            return {
                "compare_mode": "template", "severity": "warning",
                "required": True,
                "env_tokens": [{"pattern": r"(devops|dev|demo|test|prod)\d{2,}", "placeholder": "{ENV}"}],
                "review_needed": False,
                "reason": f"Value contains environment-specific token matching {pat}",
                "review_priority": "medium",
            }

    # D. Numeric port keys
    if _PORT_KEY_PATTERN.search(key):
        return {
            "compare_mode": "pattern", "severity": "warning",
            "required": True,
            "pattern": r"^\d+$",
            "review_needed": False, "reason": "Port-like key; numeric pattern",
            "review_priority": "low",
        }

    # E. Boolean values
    if val_str and re.match(_BOOLEAN_PATTERN, val_str, re.IGNORECASE):
        return {
            "compare_mode": "pattern", "severity": "warning",
            "required": True,
            "pattern": _BOOLEAN_PATTERN,
            "review_needed": False, "reason": "Boolean value pattern detected",
            "review_priority": "low",
        }

    # F. Static equal values (if both source and target available)
    if source_val is not None and target_val is not None:
        s_cmp = source_val
        t_cmp = target_val
        if isinstance(s_cmp, dict) and s_cmp.get("_type") == "safe_value":
            s_cmp = s_cmp.get("value_hash", "")
        if isinstance(t_cmp, dict) and t_cmp.get("_type") == "safe_value":
            t_cmp = t_cmp.get("value_hash", "")
        if s_cmp == t_cmp and s_cmp:
            return {
                "compare_mode": "exact", "severity": "warning",
                "required": True,
                "review_needed": False, "reason": "Values identical across environments",
                "review_priority": "low",
            }

    # G. Unknown / fallback
    return {
        "compare_mode": "exact", "severity": "warning",
        "required": False,
        "review_needed": True, "reason": "Generated fallback; review required.",
        "review_priority": "medium",
    }


# ---------------------------------------------------------------------------
# Schema Gap Report
# ---------------------------------------------------------------------------


def generate_schema_gap_report(
    comparison: dict[str, Any], schema_registry: dict[str, Any],
    source: dict[str, Any], target: dict[str, Any],
) -> dict[str, Any]:
    """Generate a structured schema gap report from comparison results.

    Identifies:
    - Components without schema files
    - Keys not covered by schema (using fallback)
    - Suggested compare modes from heuristics
    """
    gaps: list[dict[str, Any]] = []
    src_env = source.get("run", {}).get("environment", "")
    tgt_env = target.get("run", {}).get("environment", "")
    component = source.get("run", {}).get("component", "")

    # Check if component has a schema
    has_schema = component in schema_registry if component else False

    # Scan all findings for fallback usage
    all_diffs = comparison.get("all_differences", [])
    for f in all_diffs:
        key = f.get("key", "") or f.get("key_path", "")
        if not key:
            continue
        if f.get("schema_notes") == "No schema entry found; default fallback applied" or f.get("review_needed"):
            # Look up source/target values for heuristics
            s_val = f.get("source_val")
            t_val = f.get("target_val")
            suggestion = suggest_compare_mode(
                key, s_val,
                resource_type=f.get("category", "ConfigMap"),
                resource_name=f.get("resource_name", ""),
                src_env=src_env, tgt_env=tgt_env,
                source_val=s_val, target_val=t_val,
            )
            gaps.append({
                "component": f.get("component", component),
                "resource_type": f.get("category", ""),
                "resource_name": f.get("resource_name", ""),
                "key": key,
                "current_behavior": f"fallback {f.get('severity', 'warning')} {f.get('difference_type', '')}",
                "suggested_compare_mode": suggestion["compare_mode"],
                "suggested_severity": suggestion["severity"],
                "reason": suggestion["reason"],
                "review_priority": suggestion["review_priority"],
                "suggestion_details": {k: v for k, v in suggestion.items()
                                       if k not in ("compare_mode", "severity", "reason", "review_priority", "review_needed")},
            })

    # Also check ignored findings for gap info
    for f in comparison.get("ignored_findings", []):
        key = f.get("key", "") or f.get("key_path", "")
        if key and f.get("schema_notes") == "No schema entry found; default fallback applied":
            gaps.append({
                "component": f.get("component", component),
                "resource_type": f.get("category", ""),
                "resource_name": f.get("resource_name", ""),
                "key": key,
                "current_behavior": "fallback ignored",
                "suggested_compare_mode": "ignore",
                "suggested_severity": "ignore",
                "reason": "Already ignored but missing schema entry",
                "review_priority": "low",
                "suggestion_details": {},
            })

    # Sort by review priority
    priority_order = {"high": 0, "medium": 1, "low": 2}
    gaps.sort(key=lambda g: (priority_order.get(g["review_priority"], 9), g["key"]))

    return {
        "component": component,
        "has_schema": has_schema,
        "schema_coverage": "full" if has_schema and not gaps else ("partial" if has_schema else "none"),
        "total_gaps": len(gaps),
        "gaps": gaps,
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }


def generate_schema_gap_report_all(
    aggregate: dict[str, Any], schema_registry: dict[str, Any],
    source: dict[str, Any], target: dict[str, Any],
) -> dict[str, Any]:
    """Generate schema gap report for all-components comparison."""
    component_gaps: list[dict[str, Any]] = []
    src_env = source.get("run", {}).get("environment", "")
    tgt_env = target.get("run", {}).get("environment", "")

    for comp_result in aggregate.get("components", []):
        comp_name = comp_result.get("name", "")
        has_schema = comp_name in schema_registry

        gaps: list[dict[str, Any]] = []
        for f in comp_result.get("all_differences", []):
            key = f.get("key", "") or f.get("key_path", "")
            if not key:
                continue
            if f.get("schema_notes") == "No schema entry found; default fallback applied" or (
                f.get("review_needed") and not has_schema
            ):
                suggestion = suggest_compare_mode(
                    key, f.get("source_val"),
                    resource_type=f.get("category", "ConfigMap"),
                    resource_name=f.get("resource_name", ""),
                    src_env=src_env, tgt_env=tgt_env,
                    source_val=f.get("source_val"), target_val=f.get("target_val"),
                )
                gaps.append({
                    "component": comp_name,
                    "resource_type": f.get("category", ""),
                    "resource_name": f.get("resource_name", ""),
                    "key": key,
                    "current_behavior": f"fallback {f.get('severity', 'warning')} {f.get('difference_type', '')}",
                    "suggested_compare_mode": suggestion["compare_mode"],
                    "suggested_severity": suggestion["severity"],
                    "reason": suggestion["reason"],
                    "review_priority": suggestion["review_priority"],
                })

        component_gaps.append({
            "component": comp_name,
            "has_schema": has_schema,
            "gap_count": len(gaps),
            "gaps": gaps,
        })

    total_gaps = sum(c["gap_count"] for c in component_gaps)
    components_without_schema = [c["component"] for c in component_gaps if not c["has_schema"]]

    return {
        "scope": "all",
        "total_components": len(component_gaps),
        "components_without_schema": components_without_schema,
        "total_gaps": total_gaps,
        "components": component_gaps,
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }


def generate_schema_gap_markdown(gap_report: dict[str, Any]) -> str:
    """Generate markdown from a schema gap report."""
    lines = ["# Schema Gap Report", ""]

    if gap_report.get("scope") == "all":
        lines.append(f"**Components analyzed:** {gap_report.get('total_components', 0)}")
        lines.append(f"**Total gaps:** {gap_report.get('total_gaps', 0)}")
        without = gap_report.get("components_without_schema", [])
        if without:
            lines.append(f"**Components without schema:** {', '.join(without[:20])}")
        lines.append("")
        for comp in gap_report.get("components", []):
            if comp["gap_count"] == 0:
                continue
            lines.append(f"## {comp['component']} ({comp['gap_count']} gaps)")
            lines.append("")
            lines.append("| Key | Resource | Suggested Mode | Priority | Reason |")
            lines.append("|-----|----------|----------------|----------|--------|")
            for g in comp["gaps"][:50]:
                lines.append(f"| `{g['key']}` | {g['resource_type']}/{g['resource_name']} | {g['suggested_compare_mode']} | {g['review_priority']} | {g['reason']} |")
            lines.append("")
    else:
        comp = gap_report.get("component", "unknown")
        lines.append(f"**Component:** {comp}")
        lines.append(f"**Has schema:** {gap_report.get('has_schema', False)}")
        lines.append(f"**Coverage:** {gap_report.get('schema_coverage', 'none')}")
        lines.append(f"**Total gaps:** {gap_report.get('total_gaps', 0)}")
        lines.append("")
        if gap_report.get("gaps"):
            lines.append("| Key | Resource | Suggested Mode | Priority | Reason |")
            lines.append("|-----|----------|----------------|----------|--------|")
            for g in gap_report["gaps"][:100]:
                lines.append(f"| `{g['key']}` | {g['resource_type']}/{g['resource_name']} | {g['suggested_compare_mode']} | {g['review_priority']} | {g['reason']} |")
            lines.append("")

    return "\n".join(lines)


# ---------------------------------------------------------------------------
# Auto Schema Template Generation
# ---------------------------------------------------------------------------


def generate_auto_schema_template(
    snapshots: list[dict[str, Any]], component: str = "",
    existing_schema: dict[str, Any] | None = None,
    src_env: str = "", tgt_env: str = "",
) -> dict[str, Any]:
    """Generate a draft schema template from snapshots using heuristics.

    Does NOT overwrite existing schema entries â€” only fills gaps.
    Returns a full settings dict marked as generated draft.
    """
    settings: dict[str, Any] = {}
    existing_keys = set((existing_schema or {}).get("settings", {}).keys())

    # Collect all keys and values from snapshots
    seen_values: dict[str, list[Any]] = {}  # key -> list of values seen across envs

    for snapshot in snapshots:
        k8s = snapshot.get("kubernetes", {})
        env = snapshot.get("run", {}).get("environment", "")

        for cm in k8s.get("configmaps", []):
            cm_name = cm.get("name", "")
            for key in cm.get("keys", []):
                if key in existing_keys:
                    continue
                val = None
                if "values" in cm:
                    val = cm["values"].get(key)
                suggestion = suggest_compare_mode(
                    key, val, resource_type="ConfigMap", resource_name=cm_name,
                    src_env=src_env, tgt_env=tgt_env,
                )
                if key not in settings:
                    entry: dict[str, Any] = {
                        "severity": suggestion["severity"],
                        "compare_mode": suggestion["compare_mode"],
                        "required": suggestion.get("required", True),
                        "review_needed": suggestion["review_needed"],
                        "notes": f"GENERATED: {suggestion['reason']}",
                    }
                    if "pattern" in suggestion:
                        entry["pattern"] = suggestion["pattern"]
                    if "env_tokens" in suggestion:
                        entry["env_tokens"] = suggestion["env_tokens"]
                    if "policy" in suggestion:
                        entry["policy"] = suggestion["policy"]
                    settings[key] = entry

                # Track values for cross-env comparison
                if val is not None:
                    seen_values.setdefault(key, []).append(val)

        for secret in k8s.get("secrets", []):
            s_name = secret.get("name", "")
            for key in secret.get("keys", []):
                if key in existing_keys or key in settings:
                    continue
                suggestion = suggest_compare_mode(
                    key, None, resource_type="Secret", resource_name=s_name,
                    src_env=src_env, tgt_env=tgt_env,
                )
                entry = {
                    "severity": suggestion["severity"],
                    "compare_mode": suggestion["compare_mode"],
                    "required": suggestion.get("required", True),
                    "review_needed": suggestion["review_needed"],
                    "notes": f"GENERATED: {suggestion['reason']}",
                }
                if "policy" in suggestion:
                    entry["policy"] = suggestion["policy"]
                if "pattern" in suggestion:
                    entry["pattern"] = suggestion["pattern"]
                settings[key] = entry

    # Refine: if all values for a key are identical across snapshots -> exact
    for key, vals in seen_values.items():
        if key not in settings:
            continue
        if len(vals) >= 2:
            # Compare value hashes if safe_value, otherwise string equality
            normalized = []
            for v in vals:
                if isinstance(v, dict) and v.get("_type") == "safe_value":
                    normalized.append(v.get("value_hash", ""))
                else:
                    normalized.append(str(v) if v is not None else "")
            if len(set(normalized)) == 1 and normalized[0]:
                settings[key]["compare_mode"] = "exact"
                settings[key]["notes"] = "GENERATED: Values identical across environments; exact mode"
                settings[key]["review_needed"] = False

    return {
        "_generated": True,
        "_draft": True,
        "_generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "settings": settings,
    }


def generate_auto_schema_yaml(template: dict[str, Any], component: str = "") -> str:
    """Render a generated schema template as YAML-like text (safe output, no raw secrets)."""
    lines = [
        "# GENERATED DRAFT â€” review before committing",
        f"# Component: {component}",
        f"# Generated at: {template.get('_generated_at', '')}",
        "#",
        "# This is a draft schema template generated from observed snapshot data.",
        "# Review each entry and adjust severity/compare_mode as needed.",
        "",
        "settings:",
    ]
    for key, entry in sorted(template.get("settings", {}).items()):
        lines.append(f"  {key}:")
        lines.append(f"    severity: {entry.get('severity', 'warning')}")
        lines.append(f"    compare_mode: {entry.get('compare_mode', 'exact')}")
        lines.append(f"    required: {str(entry.get('required', True)).lower()}")
        if entry.get("pattern"):
            lines.append(f"    pattern: \"{entry['pattern']}\"")
        if entry.get("env_tokens"):
            lines.append("    env_tokens:")
            for tok in entry["env_tokens"]:
                lines.append(f"      - pattern: \"{tok.get('pattern', '')}\"")
                lines.append(f"        placeholder: \"{tok.get('placeholder', '{ENV}')}\"")
        if entry.get("policy"):
            lines.append("    policy:")
            pol = entry["policy"]
            if "allowed_values" in pol:
                lines.append("      allowed_values:")
                for allowed in pol["allowed_values"]:
                    lines.append(f"        - \"{allowed}\"")
            if "pattern" in pol:
                lines.append(f"      pattern: \"{pol['pattern']}\"")
        lines.append(f"    review_needed: {str(entry.get('review_needed', True)).lower()}")
        lines.append(f"    notes: \"{entry.get('notes', '')}\"")
        lines.append("")

    return "\n".join(lines)


# ---------------------------------------------------------------------------
# CLI Commands
# ---------------------------------------------------------------------------


def resolve_namespace(component: str, namespace_override: str | None = None) -> str:
    """Resolve the Kubernetes namespace for a component."""
    if namespace_override:
        return namespace_override
    return COMPONENT_NAMESPACE_MAP.get(component, component)


def resolve_component_namespaces(component: str, namespace_override: str | None = None) -> list[str]:
    """Resolve all namespaces for a logical component without special collectors."""
    if namespace_override:
        return [namespace_override]
    return COMPONENT_MULTI_NAMESPACE_MAP.get(component, [resolve_namespace(component)])


def supported_component_names() -> list[str]:
    """Return the stable, schema-aware component set used by ``component=all``."""
    return list(COMPONENT_NAMESPACE_MAP) + list(COMPONENT_MULTI_NAMESPACE_MAP)


def load_environment_component_profile(
    environment: str,
    *,
    profile_path: Path | None = None,
) -> dict[str, Any]:
    """Load optional component applicability for ``component=all`` safely.

    A missing or malformed profile is intentionally non-blocking: all supported
    components remain in scope. Explicit component selections never use this
    profile and therefore remain strict comparisons.
    """
    supported = supported_component_names()
    result: dict[str, Any] = {
        "environment": environment,
        "profile_found": False,
        "applicable_components": supported,
        "excluded_components": [],
    }
    path = profile_path or ENVIRONMENT_COMPONENT_PROFILES_PATH
    if not path.is_file():
        return result
    try:
        import yaml  # type: ignore[import-untyped]
        with path.open("r", encoding="utf-8") as file:
            data = yaml.safe_load(file) or {}
    except (OSError, ImportError, ValueError):
        return result
    profiles = data.get("profiles", {}) if isinstance(data, dict) else {}
    profile = profiles.get(environment.lower(), {}) if isinstance(profiles, dict) else {}
    if not isinstance(profile, dict) or not profile:
        return result
    raw_excluded = profile.get("excluded_components", [])
    if not isinstance(raw_excluded, list) or not all(isinstance(item, str) for item in raw_excluded):
        return result
    excluded = [component for component in supported if component in set(raw_excluded)]
    result.update({
        "profile_found": True,
        "applicable_components": [component for component in supported if component not in excluded],
        "excluded_components": excluded,
    })
    return result


def resolve_namespaces_for_all(
    include_namespaces: str | None = None, exclude_namespaces: str | None = None,
) -> list[str]:
    """Discover and filter namespaces for 'all' mode."""
    if include_namespaces:
        return sorted([ns.strip() for ns in include_namespaces.split(",") if ns.strip()])
    all_ns = discover_namespaces()
    if not all_ns:
        print("WARNING: Could not discover namespaces from cluster.")
        return []
    exclusions = set(DEFAULT_EXCLUDED_NAMESPACES)
    if exclude_namespaces:
        for ns in exclude_namespaces.split(","):
            ns = ns.strip()
            if ns:
                exclusions.add(ns)
    return sorted([ns for ns in all_ns if ns not in exclusions])


def cmd_snapshot(args: argparse.Namespace) -> int:
    """Handle the 'snapshot' subcommand."""
    selected = parse_component_input(args.component)
    if not selected:
        print("ERROR: No component specified.")
        return 1
    if selected == ["all"]:
        # ``all`` is the supported Environment Comparison component set, not an
        # unbounded discovery of cluster namespaces.  The optional environment
        # profile narrows only this automatic scope; explicit selections remain
        # strict and are never silently filtered.
        environment = getattr(args, "environment", "")
        profile = load_environment_component_profile(environment)
        selected_components = profile["applicable_components"]
        print(f"  Environment profile: {environment} ({'found' if profile['profile_found'] else 'default'})")
        if profile["excluded_components"]:
            print(f"  Not applicable in this environment: {', '.join(profile['excluded_components'])}")
        return cmd_snapshot_selected(
            args,
            selected_components,
            all_mode=True,
            environment_profile=profile,
        )
    if len(selected) > 1:
        is_valid, error_msg = validate_selected_components(selected)
        if not is_valid:
            print(f"ERROR: {error_msg}")
            return 1
        return cmd_snapshot_selected(args, selected)

    component = selected[0]
    is_valid, error_msg = validate_selected_components([component])
    if not is_valid:
        print(f"ERROR: {error_msg}")
        return 1

    namespaces = resolve_component_namespaces(component, args.namespace)
    if len(namespaces) > 1:
        return cmd_snapshot_selected(args, [component])
    namespace = namespaces[0]
    print(f"Collecting snapshot for environment={args.environment}, component={component}, namespace={namespace}")

    enable_validation = getattr(args, "enable_value_validation", False)
    validation_rules: dict[str, Any] | None = None
    if enable_validation:
        try:
            from environment_compare_validation import load_rules
            validation_rules = load_rules(getattr(args, "rules_file", None))
        except ImportError:
            print("WARNING: environment_compare_validation module not found; value validation disabled")
            enable_validation = False

    include_safe_metadata = getattr(args, "include_safe_value_metadata", False)

    snapshot = collect_snapshot(
        environment=args.environment, component=component, namespace=namespace,
        include_secrets=args.include_secrets_metadata,
        include_configmaps=args.include_configmaps_metadata,
        include_configmap_values=enable_validation, validation_rules=validation_rules,
        include_safe_value_metadata=include_safe_metadata,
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
    """Handle snapshot for component='all'."""
    namespaces = resolve_namespaces_for_all(
        include_namespaces=getattr(args, "include_namespaces", None),
        exclude_namespaces=getattr(args, "exclude_namespaces", None),
    )
    print(f"Collecting ALL snapshots for environment={args.environment}")
    print(f"  Namespaces to collect: {len(namespaces)}")

    enable_validation = getattr(args, "enable_value_validation", False)
    validation_rules: dict[str, Any] | None = None
    if enable_validation:
        try:
            from environment_compare_validation import load_rules
            validation_rules = load_rules(getattr(args, "rules_file", None))
        except ImportError:
            print("WARNING: environment_compare_validation module not found; value validation disabled")
            enable_validation = False

    include_safe_metadata = getattr(args, "include_safe_value_metadata", False)

    all_snapshots: dict[str, Any] = {
        "run": {
            "environment": args.environment, "cloud": "aws", "component": "all",
            "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        },
        "namespaces_collected": [], "components": [],
    }

    for ns in namespaces:
        print(f"  Collecting: {ns} ...", end=" ", flush=True)
        try:
            snapshot = collect_snapshot(
                environment=args.environment, component=ns, namespace=ns,
                include_secrets=args.include_secrets_metadata,
                include_configmaps=args.include_configmaps_metadata,
                include_configmap_values=enable_validation, validation_rules=validation_rules,
                include_safe_value_metadata=include_safe_metadata,
            )
            all_snapshots["components"].append(snapshot)
            all_snapshots["namespaces_collected"].append(ns)
            ns_exists = snapshot["kubernetes"]["namespace"]["exists"]
            print(f"OK ({len(snapshot['kubernetes']['pods'])} pods)" if ns_exists else "namespace not found")
        except Exception as e:
            print(f"ERROR: {e}")
            all_snapshots["components"].append({
                "run": {"environment": args.environment, "cloud": "aws", "component": ns, "namespace": ns,
                        "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")},
                "kubernetes": {"namespace": {"name": ns, "exists": False, "labels": {}},
                               "deployments": [], "statefulsets": [], "pods": [], "services": [],
                               "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
                               "hpa": [], "pvc": []},
                "summary": {"status": "error", "critical_count": 0, "warning_count": 0, "info_count": 0},
                "error": str(e),
            })

    with open(args.output, "w", encoding="utf-8") as f:
        json.dump(all_snapshots, f, indent=2, default=str)
    print(f"\nAll snapshots saved to {args.output}")
    return 0


def cmd_snapshot_selected(
    args: argparse.Namespace,
    selected_components: list[str],
    *,
    all_mode: bool = False,
    environment_profile: dict[str, Any] | None = None,
) -> int:
    """Handle snapshot for comma-separated or profile-scoped components."""
    print(f"Collecting selected components for environment={args.environment}")
    print(f"  Components: {', '.join(selected_components)}")

    enable_validation = getattr(args, "enable_value_validation", False)
    validation_rules: dict[str, Any] | None = None
    if enable_validation:
        try:
            from environment_compare_validation import load_rules
            validation_rules = load_rules(getattr(args, "rules_file", None))
        except ImportError:
            print("WARNING: environment_compare_validation module not found; value validation disabled")
            enable_validation = False

    include_safe_metadata = getattr(args, "include_safe_value_metadata", False)

    run_metadata: dict[str, Any] = {
        "environment": args.environment, "cloud": "aws",
        "component": ", ".join(selected_components),
        "selected_components": selected_components,
        "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }
    if all_mode:
        run_metadata["all_mode"] = True
        run_metadata["environment_component_profile"] = environment_profile or {
            "environment": args.environment,
            "profile_found": False,
            "applicable_components": selected_components,
            "excluded_components": [],
        }

    all_snapshots: dict[str, Any] = {
        "run": run_metadata,
        "namespaces_collected": [], "components": [],
    }

    for component in selected_components:
        for namespace in resolve_component_namespaces(component):
            print(f"  Collecting: {component} (namespace: {namespace}) ...", end=" ", flush=True)
            try:
                snapshot = collect_snapshot(
                    environment=args.environment, component=component, namespace=namespace,
                    include_secrets=args.include_secrets_metadata,
                    include_configmaps=args.include_configmaps_metadata,
                    include_configmap_values=enable_validation, validation_rules=validation_rules,
                    include_safe_value_metadata=include_safe_metadata,
                )
                all_snapshots["components"].append(snapshot)
                all_snapshots["namespaces_collected"].append(namespace)
                ns_exists = snapshot["kubernetes"]["namespace"]["exists"]
                print(f"OK ({len(snapshot['kubernetes']['pods'])} pods)" if ns_exists else "namespace not found")
            except Exception as e:
                print(f"ERROR: {e}")
                all_snapshots["components"].append({
                    "run": {"environment": args.environment, "cloud": "aws", "component": component,
                            "namespace": namespace, "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")},
                    "kubernetes": {"namespace": {"name": namespace, "exists": False, "labels": {}},
                                   "deployments": [], "statefulsets": [], "pods": [], "services": [],
                                   "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
                                   "hpa": [], "pvc": [], "serviceaccounts": []},
                    "summary": {"status": "error", "critical_count": 0, "warning_count": 0, "info_count": 0},
                    "error": str(e),
                })

    with open(args.output, "w", encoding="utf-8") as f:
        json.dump(all_snapshots, f, indent=2, default=str)
    print(f"\nSelected component snapshots saved to {args.output}")
    return 0


def cmd_compare(args: argparse.Namespace) -> int:
    """Handle the 'compare' subcommand."""
    with open(args.source, "r", encoding="utf-8") as f:
        source = json.load(f)
    with open(args.target, "r", encoding="utf-8") as f:
        target = json.load(f)

    is_all_mode = "components" in source and "components" in target
    if is_all_mode:
        return cmd_compare_all(args, source, target)

    print(f"Comparing: {source['run']['environment']} vs {target['run']['environment']}")
    print(f"Component: {source['run']['component']}")

    # Load schema registry
    schema_dir = getattr(args, "schema_dir", None)
    schema_file = getattr(args, "schema_file", None)
    component = source["run"]["component"]
    schema_registry = load_schema_registry(schema_dir=schema_dir, schema_file=schema_file, component=component)
    schema = schema_registry.get(component)
    if schema:
        print(f"  Schema loaded for component: {component}")

    # Load flat rules (backward compat)
    rules_file = getattr(args, "rules_file", None)
    comp_rules = load_comparison_rules(rules_file)
    if comp_rules:
        print(f"  Loaded {len(comp_rules)} comparison rules from {rules_file}")

    comparison = compare_snapshots(source, target, comparison_rules=comp_rules, schema=schema)
    user_comparison = build_user_facing_comparison(comparison)

    # Optional value validation (backward compat)
    enable_validation = getattr(args, "enable_value_validation", False)
    if enable_validation:
        validation_results = _run_value_validation(source, target, rules_file)
        if validation_results:
            comparison["value_validation"] = validation_results

    # Write user-facing comparison JSON
    with open(args.output_json, "w", encoding="utf-8") as f:
        json.dump(user_comparison, f, indent=2, default=str)
    print(f"Comparison JSON saved to {args.output_json}")

    # Write internal/raw comparison JSON for backward compatibility and debugging.
    internal_json = args.output_json.replace(".json", "_internal_raw.json")
    with open(internal_json, "w", encoding="utf-8") as f:
        json.dump(comparison, f, indent=2, default=str)
    print(f"Internal comparison JSON saved to {internal_json}")

    # Write CSV
    output_csv = getattr(args, "output_csv", None) or args.output_json.replace(".json", "_findings.csv")
    csv_content = generate_findings_csv(comparison.get("all_differences", []))
    with open(output_csv, "w", encoding="utf-8", newline="") as f:
        f.write(csv_content)
    print(f"Comparison CSV saved to {output_csv}")

    # Write ignored findings
    ignored = comparison.get("ignored_findings", [])
    if ignored:
        ignored_path = args.output_json.replace(".json", "_ignored.json")
        with open(ignored_path, "w", encoding="utf-8") as f:
            json.dump(ignored, f, indent=2, default=str)
        print(f"Ignored findings saved to {ignored_path}")

    # Write markdown from user-facing structure
    md_report = generate_user_friendly_markdown(user_comparison)
    if enable_validation and comparison.get("value_validation"):
        try:
            from environment_compare_validation import generate_validation_markdown_section
            md_report += "\n" + generate_validation_markdown_section(comparison["value_validation"])
        except ImportError:
            pass
    with open(args.output_md, "w", encoding="utf-8") as f:
        f.write(md_report)
    print(f"Comparison markdown saved to {args.output_md}")

    # Write step summary
    if args.step_summary:
        summary = generate_step_summary(comparison)
        if enable_validation and comparison.get("value_validation"):
            try:
                from environment_compare_validation import generate_validation_step_summary
                summary += "\n" + generate_validation_step_summary(comparison["value_validation"])
            except ImportError:
                pass
        with open(args.step_summary, "a", encoding="utf-8") as f:
            f.write(summary)
        print(f"Step summary appended to {args.step_summary}")

    # Generate schema gap report
    gap_report = generate_schema_gap_report(comparison, schema_registry, source, target)
    if gap_report["total_gaps"] > 0:
        gap_json_path = args.output_json.replace(".json", "_schema_gap.json")
        with open(gap_json_path, "w", encoding="utf-8") as f:
            json.dump(gap_report, f, indent=2, default=str)
        gap_md_path = args.output_json.replace(".json", "_schema_gap.md")
        with open(gap_md_path, "w", encoding="utf-8") as f:
            f.write(generate_schema_gap_markdown(gap_report))
        print(f"Schema gap report: {gap_json_path}, {gap_md_path}")

    # Generate auto schema template
    auto_template = generate_auto_schema_template(
        [source, target], component=component,
        existing_schema=schema,
        src_env=source.get("run", {}).get("environment", ""),
        tgt_env=target.get("run", {}).get("environment", ""),
    )
    if auto_template.get("settings"):
        tpl_path = args.output_json.replace(".json", f"_schema_template_{component}.yaml")
        with open(tpl_path, "w", encoding="utf-8") as f:
            f.write(generate_auto_schema_yaml(auto_template, component=component))
        print(f"Schema template draft: {tpl_path}")

    # Print summary
    print(f"\nResult: {comparison['status'].upper()}")
    print(f"  Critical: {comparison['summary']['critical_count']}")
    print(f"  Warning: {comparison['summary']['warning_count']}")
    print(f"  Info: {comparison['summary']['info_count']}")
    print(f"  Pass: {comparison['summary'].get('pass_count', 0)}")
    print(f"  Total differences: {comparison['summary'].get('total_differences', 0)}")
    if ignored:
        print(f"  Ignored by rules/schema: {len(ignored)}")

    if args.fail_on_critical and comparison["summary"]["critical_count"] > 0:
        print("\nERROR: Critical differences found and --fail-on-critical is set.")
        return 1
    return 0


def cmd_compare_all(args: argparse.Namespace, source: dict[str, Any], target: dict[str, Any]) -> int:
    """Handle comparison for 'all'/multi-component mode."""
    src_env = source.get("run", {}).get("environment", "")
    tgt_env = target.get("run", {}).get("environment", "")
    print(f"Comparing ALL: {src_env} vs {tgt_env}")

    # Load schema registry
    schema_dir = getattr(args, "schema_dir", None)
    schema_file = getattr(args, "schema_file", None)
    schema_registry = load_schema_registry(schema_dir=schema_dir, schema_file=schema_file)
    if schema_registry:
        print(f"  Schema registry loaded: {', '.join(schema_registry.keys())}")

    # Load flat rules
    rules_file = getattr(args, "rules_file", None)
    comp_rules = load_comparison_rules(rules_file)
    if comp_rules:
        print(f"  Loaded {len(comp_rules)} comparison rules")

    source_run = source.get("run", {})
    target_run = target.get("run", {})
    source_selected = set(source_run.get("selected_components", []))
    target_selected = set(target_run.get("selected_components", []))
    profile_scoped_all = bool(source_run.get("all_mode")) and bool(target_run.get("all_mode"))
    comparable_logical_components: set[str] | None = None
    not_compared_components: list[dict[str, str]] = []
    if profile_scoped_all:
        comparable_logical_components = source_selected & target_selected
        for component in sorted(source_selected - target_selected):
            not_compared_components.append({
                "component": component,
                "reason": f"Not applicable in target environment profile '{tgt_env}'.",
            })
        for component in sorted(target_selected - source_selected):
            not_compared_components.append({
                "component": component,
                "reason": f"Not applicable in source environment profile '{src_env}'.",
            })
        print(f"  Profile-scoped components to compare: {', '.join(sorted(comparable_logical_components))}")
        if not_compared_components:
            print("  Not compared by environment profile: " + ", ".join(
                entry["component"] for entry in not_compared_components
            ))

    source_snapshots = source.get("components", [])
    target_snapshots = target.get("components", [])
    if comparable_logical_components is not None:
        source_snapshots = [
            snapshot for snapshot in source_snapshots
            if snapshot.get("run", {}).get("component") in comparable_logical_components
        ]
        target_snapshots = [
            snapshot for snapshot in target_snapshots
            if snapshot.get("run", {}).get("component") in comparable_logical_components
        ]

    src_components = {c["run"]["namespace"]: c for c in source_snapshots}
    tgt_components = {c["run"]["namespace"]: c for c in target_snapshots}
    all_namespaces = sorted(set(list(src_components.keys()) + list(tgt_components.keys())))
    print(f"  Total namespaces to compare: {len(all_namespaces)}")

    component_results: list[dict[str, Any]] = []
    all_ignored: list[dict[str, Any]] = []
    total_critical = 0
    total_warnings = 0
    total_info = 0

    for ns in all_namespaces:
        src_snap = src_components.get(ns)
        tgt_snap = tgt_components.get(ns)
        comp_name = src_snap.get("run", {}).get("component", ns) if src_snap else ns
        schema = schema_registry.get(comp_name)

        if src_snap and tgt_snap:
            comparison = compare_snapshots(src_snap, tgt_snap, comparison_rules=comp_rules, schema=schema)
            all_ignored.extend(comparison.get("ignored_findings", []))
        elif src_snap and not tgt_snap:
            critical_diffs = []
            if src_snap.get("kubernetes", {}).get("namespace", {}).get("exists"):
                critical_diffs = [_diff_entry(
                    SEVERITY_CRITICAL, "Namespace",
                    f"Namespace '{ns}' collected in source '{src_env}' but not collected in target '{tgt_env}'",
                    direction="source-only", component=ns, namespace=ns, resource_name=ns,
                    source_environment=src_env, target_environment=tgt_env,
                    difference_type="missing_in_target",
                    classification_reason="Namespace missing in target collection",
                )]
            enrich_all_differences(critical_diffs, src_env, tgt_env)
            _assign_finding_ids(critical_diffs)
            area_counts: dict[str, int] = {}
            for d in critical_diffs:
                a = d.get("area", AREA_METADATA)
                area_counts[a] = area_counts.get(a, 0) + 1
            comparison = {
                "source_environment": src_env, "target_environment": tgt_env,
                "component": ns, "namespace": ns,
                "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                "status": SEVERITY_CRITICAL if critical_diffs else SEVERITY_INFO,
                "critical": critical_diffs, "warnings": [], "info": [],
                "all_differences": critical_diffs, "ignored_findings": [],
                "summary": {"critical_count": len(critical_diffs), "warning_count": 0,
                            "info_count": 0, "total_differences": len(critical_diffs),
                            "area_counts": area_counts, "review_needed_count": 0},
            }
        else:
            info_diffs = [_diff_entry(
                SEVERITY_INFO, "Namespace",
                f"Namespace '{ns}' collected in target '{tgt_env}' but not collected in source '{src_env}'",
                direction="target-only", component=ns, namespace=ns, resource_name=ns,
                source_environment=src_env, target_environment=tgt_env,
                difference_type="missing_in_source",
                classification_reason="Namespace exists only in target; informational",
            )]
            enrich_all_differences(info_diffs, src_env, tgt_env)
            _assign_finding_ids(info_diffs)
            area_counts = {}
            for d in info_diffs:
                a = d.get("area", AREA_METADATA)
                area_counts[a] = area_counts.get(a, 0) + 1
            comparison = {
                "source_environment": src_env, "target_environment": tgt_env,
                "component": ns, "namespace": ns,
                "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                "status": SEVERITY_INFO,
                "critical": [], "warnings": [], "info": info_diffs,
                "all_differences": info_diffs, "ignored_findings": [],
                "summary": {"critical_count": 0, "warning_count": 0, "info_count": len(info_diffs),
                            "total_differences": len(info_diffs), "area_counts": area_counts,
                            "review_needed_count": 0},
            }

        crit_count = comparison["summary"]["critical_count"]
        warn_count = comparison["summary"]["warning_count"]
        info_count = comparison["summary"]["info_count"]
        total_critical += crit_count
        total_warnings += warn_count
        total_info += info_count

        component_results.append({
            "name": ns, "namespace": ns, "status": comparison["status"],
            "critical_count": crit_count, "warning_count": warn_count, "info_count": info_count,
            "total_differences": comparison["summary"].get("total_differences", 0),
            "area_counts": comparison["summary"].get("area_counts", {}),
            "review_needed_count": comparison["summary"].get("review_needed_count", 0),
            "pass_count": comparison["summary"].get("pass_count", 0),
            "critical": comparison.get("critical", []),
            "warnings": comparison.get("warnings", []),
            "info": comparison.get("info", []),
            "all_differences": comparison.get("all_differences", []),
            "ignored_findings": comparison.get("ignored_findings", []),
        })

    # Sort by severity
    status_order = {"critical": 0, "warning": 1, "info": 2, "pass": 3}
    component_results.sort(key=lambda c: (status_order.get(c["status"], 9), c["name"]))

    components_passed = sum(1 for c in component_results if c["critical_count"] == 0 and c["warning_count"] == 0 and c["info_count"] == 0)

    overall_status = STATUS_PASS
    if total_critical > 0:
        overall_status = SEVERITY_CRITICAL
    elif total_warnings > 0:
        overall_status = SEVERITY_WARNING
    elif total_info > 0:
        overall_status = SEVERITY_INFO

    aggregate = {
        "source_environment": src_env, "target_environment": tgt_env,
        "scope": sorted(comparable_logical_components) if comparable_logical_components is not None else source.get("run", {}).get("selected_components", ["all"]),
        "schema_registry_enabled": bool(schema_registry),
        "not_compared_components": not_compared_components,
        "timestamp_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "status": overall_status,
        "summary": {
            "components_compared": len(component_results),
            "components_passed": components_passed,
            "critical_count": total_critical,
            "warning_count": total_warnings,
            "info_count": total_info,
            "total_differences": sum(c.get("total_differences", 0) for c in component_results),
        },
        "components": component_results,
    }
    user_aggregate = build_user_facing_comparison(aggregate)
    user_aggregate["summary"]["not_compared_components"] = not_compared_components

    # Determine scope label
    selected_components = sorted(comparable_logical_components) if comparable_logical_components is not None else source.get("run", {}).get("selected_components", [])
    scope_label = ", ".join(selected_components) if selected_components else "all components"
    if isinstance(aggregate["scope"], list):
        aggregate["scope"] = scope_label

    # Write outputs
    with open(args.output_json, "w", encoding="utf-8") as f:
        json.dump(user_aggregate, f, indent=2, default=str)
    print(f"Aggregate comparison JSON saved to {args.output_json}")

    internal_json = args.output_json.replace(".json", "_internal_raw.json")
    with open(internal_json, "w", encoding="utf-8") as f:
        json.dump(aggregate, f, indent=2, default=str)
    print(f"Internal aggregate JSON saved to {internal_json}")

    all_findings_flat: list[dict[str, Any]] = []
    for comp in component_results:
        all_findings_flat.extend(comp.get("all_differences", []))
    output_csv = getattr(args, "output_csv", None) or args.output_json.replace(".json", "_findings.csv")
    csv_content = generate_findings_csv(all_findings_flat)
    with open(output_csv, "w", encoding="utf-8", newline="") as f:
        f.write(csv_content)
    print(f"Aggregate comparison CSV saved to {output_csv}")

    if all_ignored:
        ignored_path = args.output_json.replace(".json", "_ignored.json")
        with open(ignored_path, "w", encoding="utf-8") as f:
            json.dump(all_ignored, f, indent=2, default=str)
        print(f"Ignored findings saved to {ignored_path}")

    md_report = generate_user_friendly_markdown(user_aggregate)
    with open(args.output_md, "w", encoding="utf-8") as f:
        f.write(md_report)
    print(f"Aggregate comparison markdown saved to {args.output_md}")

    if args.step_summary:
        summary = generate_all_step_summary(aggregate, scope_label=scope_label)
        with open(args.step_summary, "a", encoding="utf-8") as f:
            f.write(summary)
        print(f"Step summary appended to {args.step_summary}")

    # Generate schema gap report for all components
    gap_report = generate_schema_gap_report_all(aggregate, schema_registry, source, target)
    if gap_report["total_gaps"] > 0:
        gap_json_path = args.output_json.replace(".json", "_schema_gap.json")
        with open(gap_json_path, "w", encoding="utf-8") as f:
            json.dump(gap_report, f, indent=2, default=str)
        gap_md_path = args.output_json.replace(".json", "_schema_gap.md")
        with open(gap_md_path, "w", encoding="utf-8") as f:
            f.write(generate_schema_gap_markdown(gap_report))
        print(f"Schema gap report: {gap_json_path}, {gap_md_path}")

    # Generate auto schema templates for each component
    src_components_list = source.get("components", [])
    tgt_components_list = target.get("components", [])
    templates_all: dict[str, Any] = {}
    for src_snap in src_components_list:
        comp_name = src_snap.get("run", {}).get("component", "")
        if not comp_name:
            continue
        tgt_snap = next((t for t in tgt_components_list if t.get("run", {}).get("component") == comp_name), None)
        snaps = [src_snap] + ([tgt_snap] if tgt_snap else [])
        existing = schema_registry.get(comp_name)
        auto_tpl = generate_auto_schema_template(
            snaps, component=comp_name, existing_schema=existing,
            src_env=src_env, tgt_env=tgt_env,
        )
        if auto_tpl.get("settings"):
            templates_all[comp_name] = auto_tpl

    if templates_all:
        tpl_json_path = args.output_json.replace(".json", "_schema_templates_all.json")
        with open(tpl_json_path, "w", encoding="utf-8") as f:
            json.dump(templates_all, f, indent=2, default=str)
        print(f"Schema templates draft: {tpl_json_path} ({len(templates_all)} components)")

    print(f"\nResult: {overall_status.upper()}")
    print(f"  Components compared: {len(component_results)}")
    print(f"  Total differences: {aggregate['summary']['total_differences']}")
    if all_ignored:
        print(f"  Ignored: {len(all_ignored)}")

    if args.fail_on_critical and total_critical > 0:
        print("\nERROR: Critical differences found and --fail-on-critical is set.")
        return 1
    return 0


def cmd_generate_rules_template(args: argparse.Namespace) -> int:
    """Handle the 'generate-rules-template' subcommand (backward compat)."""
    with open(args.snapshot, "r", encoding="utf-8") as f:
        snapshot = json.load(f)
    component = args.component or snapshot.get("run", {}).get("component", "")
    template = generate_rules_template_from_snapshot(snapshot, component=component)
    _write_yaml_or_json(template, args.output)
    print(f"Rules template saved to {args.output}")
    print(f"  Component: {component}")
    print(f"  Rules generated: {len(template.get('rules', []))}")
    return 0


def cmd_generate_schema_template(args: argparse.Namespace) -> int:
    """Handle the 'generate-schema-template' subcommand."""
    snapshots = []
    for path in args.snapshots:
        with open(path, "r", encoding="utf-8") as f:
            snapshots.append(json.load(f))

    component = args.component or ""
    template = generate_schema_template(snapshots, component=component)
    _write_yaml_or_json(template, args.output)
    print(f"Schema template saved to {args.output}")
    print(f"  Settings generated: {len(template.get('settings', {}))}")
    return 0


def cmd_generate_schema_bootstrap(args: argparse.Namespace) -> int:
    """Handle the 'generate-schema-bootstrap' subcommand."""
    snapshots = []
    for path in args.snapshots:
        with open(path, "r", encoding="utf-8") as f:
            snapshots.append(json.load(f))

    component = args.component or ""
    tf_ctx = collect_terraform_alignment_context(
        component=component, terraform_root=args.terraform_root
    ) if component else collect_terraform_alignment_context(
        component="", terraform_root=args.terraform_root
    ) if getattr(args, "terraform_root", None) else {"enabled": False, "reason": "Not provided"}
    if component == "" and args.terraform_root:
        tf_ctx = {"enabled": False, "reason": "Component not specified; Terraform context unavailable"}

    bootstrap = generate_schema_bootstrap(
        snapshots, component=component, terraform_context=tf_ctx,
    )

    with open(args.output, "w", encoding="utf-8") as f:
        json.dump(bootstrap, f, indent=2, default=str)
    print(f"Schema bootstrap saved to {args.output}")
    print(f"  Keys extracted: {bootstrap['keys_count']}")

    return 0


def _write_yaml_or_json(data: dict[str, Any], output_path: str) -> None:
    """Write data as YAML or JSON based on file extension."""
    if output_path.endswith((".yml", ".yaml")):
        try:
            import yaml  # type: ignore[import-untyped]
            with open(output_path, "w", encoding="utf-8") as f:
                yaml.dump(data, f, default_flow_style=False, sort_keys=False, allow_unicode=True)
            return
        except ImportError:
            output_path_json = output_path.rsplit(".", 1)[0] + ".json"
            with open(output_path_json, "w", encoding="utf-8") as f:
                json.dump(data, f, indent=2, default=str)
            print(f"WARNING: PyYAML not installed, wrote JSON to {output_path_json}")
            return
    with open(output_path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, default=str)


def _run_value_validation(
    source: dict[str, Any], target: dict[str, Any], rules_file: str | None = None,
) -> list[dict[str, Any]]:
    """Run value validation (unified for single and multi mode, backward compat)."""
    try:
        from environment_compare_validation import load_rules, validate_configmap_values
    except ImportError:
        try:
            sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
            from environment_compare_validation import load_rules, validate_configmap_values
        except ImportError:
            return []

    rules = load_rules(rules_file)
    if not rules:
        return []

    src_env = source.get("run", {}).get("environment", "")
    tgt_env = target.get("run", {}).get("environment", "")
    component = source.get("run", {}).get("component", "")
    namespace = source.get("run", {}).get("namespace", "")
    src_configmaps = source.get("kubernetes", {}).get("configmaps", [])
    tgt_configmaps = target.get("kubernetes", {}).get("configmaps", [])

    if not any(cm.get("values") for cm in src_configmaps):
        return []

    return validate_configmap_values(
        src_configmaps, tgt_configmaps, rules,
        component=component, namespace=namespace,
        source_environment=src_env, target_environment=tgt_env,
    )


# ---------------------------------------------------------------------------
# Main Entry Point
# ---------------------------------------------------------------------------


def main() -> int:
    """Main entry point."""
    parser = argparse.ArgumentParser(
        description="Environment Comparison â€” Kubernetes snapshot and diff tool"
    )
    subparsers = parser.add_subparsers(dest="command", required=True)

    # Common schema arguments
    def add_schema_args(p: argparse.ArgumentParser) -> None:
        p.add_argument("--schema-dir", default=None, dest="schema_dir",
                       help="Path to config schema registry directory (default: .github/config-schemas)")
        p.add_argument("--schema-file", default=None, dest="schema_file",
                       help="Path to a single schema file for one component")

    # Snapshot subcommand
    snap_parser = subparsers.add_parser("snapshot", help="Collect a Kubernetes snapshot")
    snap_parser.add_argument("--environment", required=True)
    snap_parser.add_argument("--component", required=True)
    snap_parser.add_argument("--namespace", default=None)
    snap_parser.add_argument("--output", required=True)
    snap_parser.add_argument("--include-secrets-metadata", action="store_true", default=True, dest="include_secrets_metadata")
    snap_parser.add_argument("--no-secrets-metadata", action="store_false", dest="include_secrets_metadata")
    snap_parser.add_argument("--include-configmaps-metadata", action="store_true", default=True, dest="include_configmaps_metadata")
    snap_parser.add_argument("--no-configmaps-metadata", action="store_false", dest="include_configmaps_metadata")
    snap_parser.add_argument("--include-namespaces", default=None)
    snap_parser.add_argument("--exclude-namespaces", default=None)
    snap_parser.add_argument("--enable-value-validation", action="store_true", default=False, dest="enable_value_validation")
    snap_parser.add_argument("--include-safe-value-metadata", action="store_true", default=False, dest="include_safe_value_metadata",
                             help="Collect non-sensitive ConfigMap values; sensitive values are redacted and Secrets remain metadata-only")
    snap_parser.add_argument("--rules-file", default=None, dest="rules_file")

    # Compare subcommand
    cmp_parser = subparsers.add_parser("compare", help="Compare two snapshot JSON files")
    cmp_parser.add_argument("--source", required=True)
    cmp_parser.add_argument("--target", required=True)
    cmp_parser.add_argument("--output-json", required=True)
    cmp_parser.add_argument("--output-md", required=True)
    cmp_parser.add_argument("--output-csv", default=None, dest="output_csv")
    cmp_parser.add_argument("--step-summary", default=None)
    cmp_parser.add_argument("--fail-on-critical", action="store_true", default=False)
    cmp_parser.add_argument("--enable-value-validation", action="store_true", default=False, dest="enable_value_validation")
    cmp_parser.add_argument("--rules-file", default=None, dest="rules_file",
                            help="Path to flat comparison rules YAML (backward compat)")
    cmp_parser.add_argument("--comparison-rules", default=None, dest="rules_file",
                            help="Alias for --rules-file")
    add_schema_args(cmp_parser)

    # Generate rules template (backward compat)
    tpl_parser = subparsers.add_parser("generate-rules-template",
                                        help="Generate starter rules template from snapshot")
    tpl_parser.add_argument("--snapshot", required=True)
    tpl_parser.add_argument("--component", default=None)
    tpl_parser.add_argument("--output", required=True)

    # Generate schema template
    stpl_parser = subparsers.add_parser("generate-schema-template",
                                         help="Generate draft schema template from snapshots")
    stpl_parser.add_argument("--snapshots", nargs="+", required=True)
    stpl_parser.add_argument("--component", default=None)
    stpl_parser.add_argument("--output", required=True)

    # Generate schema bootstrap
    boot_parser = subparsers.add_parser("generate-schema-bootstrap",
                                         help="Generate schema bootstrap from snapshots")
    boot_parser.add_argument("--snapshots", nargs="+", required=True)
    boot_parser.add_argument("--component", default=None)
    boot_parser.add_argument("--output", required=True)
    boot_parser.add_argument(
        "--terraform-root",
        default="",
        help="Terraform directory root (for schema generation context, e.g. ./aws)",
    )

    args = parser.parse_args()

    if args.command == "snapshot":
        return cmd_snapshot(args)
    elif args.command == "compare":
        return cmd_compare(args)
    elif args.command == "generate-rules-template":
        return cmd_generate_rules_template(args)
    elif args.command == "generate-schema-template":
        return cmd_generate_schema_template(args)
    elif args.command == "generate-schema-bootstrap":
        return cmd_generate_schema_bootstrap(args)
    else:
        parser.print_help()
        return 1


if __name__ == "__main__":
    sys.exit(main())
