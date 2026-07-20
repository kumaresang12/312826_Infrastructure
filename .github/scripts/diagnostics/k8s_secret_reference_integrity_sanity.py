#!/usr/bin/env python3
"""Kubernetes Secret reference integrity sanity checks.

Purpose
-------
This script validates Kubernetes workload specs against the Secrets they
reference, so configuration issues are caught before (or immediately after)
rollout.

It is specifically designed to detect misconfigurations that commonly cause:
    - CreateContainerConfigError
    - startup failures due to missing env values
    - silent drift between manifests and Secret contents

What this script checks
-----------------------
    T1  Workloads are discoverable (Deployment, StatefulSet, DaemonSet)
    T2  Secret references are discoverable in env/envFrom sections
    T3  Referenced Secret objects exist in the same namespace
    T4  Referenced secretKeyRef keys exist in Secret data

What this script does NOT check
-------------------------------
    - secret values (only presence of objects/keys)
    - application-level correctness of secret content
    - volume-based secret mounts (this script currently focuses on env/envFrom)

Example use cases
-----------------
    - A Deployment references key REDIS_PASSWORD but the Secret only contains
        REDIS_PASS -> script reports FAILED for missing required key.
    - envFrom.secretRef points to a Secret that does not exist -> script reports
        FAILED (or WARNED if optional=true).
    - A required Secret exists but has zero keys -> script reports FAILED.

Environment variables
---------------------
    INCLUDE_NAMESPACES               Optional comma-separated allowlist
    EXCLUDE_NAMESPACES               Optional comma-separated blocklist
                                                                     Defaults to: kube-system,kube-public,kube-node-lease
    K8S_SECRET_SANITY_JSON_OUTPUT    Optional JSON output file path
    SECRET_SANITY_JSON_OUTPUT        Legacy alias for JSON output file path

Usage
-----
    python .github/scripts/diagnostics/k8s_secret_reference_integrity_sanity.py
"""

from __future__ import annotations

import json
import logging
import os
import sys
from pathlib import Path
from typing import Any

# sys.path setup — must happen before importing local packages
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from utilities.sanity_base import SanityBase  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from utilities.test_result import TestResult  # noqa: E402  # pylint: disable=wrong-import-position,import-error

COMPONENT_NAME = "k8s-secret-reference-integrity-sanity"

_base: SanityBase = SanityBase(COMPONENT_NAME, "Kubernetes Secret Reference Integrity")
logger: logging.Logger = _base.logger
results: TestResult = _base.results

DEFAULT_EXCLUDE_NAMESPACES = {"kube-system", "kube-public", "kube-node-lease"}

_include_raw = os.getenv("INCLUDE_NAMESPACES", "")
INCLUDE_NAMESPACES: set[str] = {s.strip() for s in _include_raw.split(",") if s.strip()}

_exclude_raw = os.getenv("EXCLUDE_NAMESPACES", "")
EXCLUDE_NAMESPACES: set[str] = {s.strip() for s in _exclude_raw.split(",") if s.strip()}
if not EXCLUDE_NAMESPACES:
    EXCLUDE_NAMESPACES = set(DEFAULT_EXCLUDE_NAMESPACES)

# Keep backward compatibility with the original env var name.
JSON_OUTPUT: str = (
    os.getenv("K8S_SECRET_SANITY_JSON_OUTPUT", "")
    or os.getenv("SECRET_SANITY_JSON_OUTPUT", "")
)


def _kubectl_json(*args: str) -> dict[str, Any]:
    """Run kubectl and parse JSON output, returning empty dict on failure."""
    result = _base.k8s.kubectl(*args, check=False)
    stdout = (result.stdout or "").strip()

    if result.returncode != 0:
        logger.error("kubectl %s failed: %s", " ".join(args), (result.stderr or "").strip())
        return {}

    if not stdout:
        return {}

    try:
        payload: dict[str, Any] = json.loads(stdout)
        return payload
    except json.JSONDecodeError as exc:
        logger.error("Failed to parse kubectl JSON output for '%s': %s", " ".join(args), exc)
        return {}


def _namespace_selected(namespace: str) -> bool:
    if INCLUDE_NAMESPACES and namespace not in INCLUDE_NAMESPACES:
        return False
    if namespace in EXCLUDE_NAMESPACES:
        return False
    return True


def _workload_id(item: dict[str, Any]) -> tuple[str, str, str]:
    kind = str(item.get("kind", "Unknown"))
    metadata = item.get("metadata", {}) or {}
    namespace = str(metadata.get("namespace", "default"))
    name = str(metadata.get("name", "unknown"))
    return kind, namespace, name


def _extract_container_secret_refs(
    item: dict[str, Any],
) -> list[dict[str, Any]]:
    """Extract secret references from env and envFrom in pod template containers."""
    refs: list[dict[str, Any]] = []

    kind, namespace, workload_name = _workload_id(item)
    template_spec = (
        item.get("spec", {})
        .get("template", {})
        .get("spec", {})
    )

    containers = list(template_spec.get("containers", []) or [])
    init_containers = list(template_spec.get("initContainers", []) or [])

    for container in [*containers, *init_containers]:
        container_name = str(container.get("name", "unknown-container"))

        for env in container.get("env", []) or []:
            env_name = str(env.get("name", ""))
            value_from = env.get("valueFrom", {}) or {}
            secret_key_ref = value_from.get("secretKeyRef")
            if not secret_key_ref:
                continue

            secret_name = str(secret_key_ref.get("name", ""))
            secret_key = str(secret_key_ref.get("key", ""))
            optional = bool(secret_key_ref.get("optional", False))

            refs.append(
                {
                    "kind": kind,
                    "namespace": namespace,
                    "workload": workload_name,
                    "container": container_name,
                    "source": "env.secretKeyRef",
                    "env_name": env_name,
                    "secret_name": secret_name,
                    "secret_key": secret_key,
                    "optional": optional,
                }
            )

        for env_from in container.get("envFrom", []) or []:
            secret_ref = (env_from or {}).get("secretRef")
            if not secret_ref:
                continue

            secret_name = str(secret_ref.get("name", ""))
            optional = bool(secret_ref.get("optional", False))

            refs.append(
                {
                    "kind": kind,
                    "namespace": namespace,
                    "workload": workload_name,
                    "container": container_name,
                    "source": "envFrom.secretRef",
                    "env_name": "",
                    "secret_name": secret_name,
                    "secret_key": "",
                    "optional": optional,
                }
            )

    return refs


def _get_secret_payload(namespace: str, name: str) -> dict[str, Any] | None:
    secret = _kubectl_json("get", "secret", name, "-n", namespace, "-o", "json")
    if not secret:
        return None
    return secret


def _secret_keys(secret: dict[str, Any]) -> set[str]:
    data = secret.get("data", {}) or {}
    string_data = secret.get("stringData", {}) or {}
    return set(data.keys()) | set(string_data.keys())


def run_checks() -> None:
    """Entry point called by SanityBase.execute()."""
    _base.context_info()

    if not _base.has_environment_name():
        results.add_warned(
            "Environment setup",
            "ENVIRONMENT_NAME is not set. Running checks against current kubectl context only.",
            test_case=None,
        )

    workloads = _kubectl_json(
        "get",
        "deploy,statefulset,daemonset",
        "-A",
        "-o",
        "json",
    ).get("items", [])

    filtered_workloads: list[dict[str, Any]] = []
    for item in workloads:
        _, namespace, _ = _workload_id(item)
        if _namespace_selected(namespace):
            filtered_workloads.append(item)

    if not filtered_workloads:
        results.add_failed(
            "T1: Workloads discovered",
            "No workloads found after namespace filtering; cannot run secret checks.",
            test_case=None,
        )
        results.print_results()
        return

    results.add_passed(
        "T1: Workloads discovered",
        f"Found {len(filtered_workloads)} workloads across selected namespaces.",
        test_case=None,
    )

    refs: list[dict[str, Any]] = []
    for item in filtered_workloads:
        refs.extend(_extract_container_secret_refs(item))

    if not refs:
        results.add_warned(
            "T2: Secret references discovered",
            "No secret references found in env/envFrom for selected workloads.",
            test_case=None,
        )
        results.print_results()
        return

    results.add_passed(
        "T2: Secret references discovered",
        f"Found {len(refs)} secret references in workload specs.",
        test_case=None,
    )

    cache: dict[tuple[str, str], dict[str, Any] | None] = {}

    for ref in refs:
        kind = ref["kind"]
        namespace = ref["namespace"]
        workload = ref["workload"]
        container = ref["container"]
        source = ref["source"]
        env_name = ref["env_name"]
        secret_name = ref["secret_name"]
        secret_key = ref["secret_key"]
        optional = bool(ref["optional"])

        test_case = f"{kind}/{namespace}/{workload}"

        if not secret_name:
            results.add_failed(
                f"T3: Secret name present [{container}]",
                f"{source} has an empty secret name (env={env_name or 'n/a'}).",
                test_case=test_case,
            )
            continue

        cache_key = (namespace, secret_name)
        if cache_key not in cache:
            cache[cache_key] = _get_secret_payload(namespace, secret_name)

        secret = cache[cache_key]

        if secret is None:
            if optional:
                results.add_warned(
                    f"T3: Secret exists [{container}]",
                    f"Optional secret '{secret_name}' is missing (source={source}, env={env_name or 'n/a'}).",
                    test_case=test_case,
                )
            else:
                results.add_failed(
                    f"T3: Secret exists [{container}]",
                    f"Required secret '{secret_name}' is missing (source={source}, env={env_name or 'n/a'}).",
                    test_case=test_case,
                )
            continue

        if source == "envFrom.secretRef":
            keys = _secret_keys(secret)
            if not keys:
                severity_details = f"Secret '{secret_name}' exists but has no keys (source={source})."
                if optional:
                    results.add_warned(
                        f"T4: Secret has keys [{container}]",
                        severity_details,
                        test_case=test_case,
                    )
                else:
                    results.add_failed(
                        f"T4: Secret has keys [{container}]",
                        severity_details,
                        test_case=test_case,
                    )
            continue

        if source == "env.secretKeyRef":
            if not secret_key:
                results.add_failed(
                    f"T4: secretKeyRef key present [{container}]",
                    f"secretKeyRef for secret '{secret_name}' has empty key (env={env_name or 'n/a'}).",
                    test_case=test_case,
                )
                continue

            keys = _secret_keys(secret)
            if secret_key not in keys:
                if optional:
                    results.add_warned(
                        f"T4: Secret key exists [{container}]",
                        f"Optional key '{secret_key}' not found in secret '{secret_name}' (env={env_name or 'n/a'}).",
                        test_case=test_case,
                    )
                else:
                    results.add_failed(
                        f"T4: Secret key exists [{container}]",
                        f"Required key '{secret_key}' not found in secret '{secret_name}' (env={env_name or 'n/a'}).",
                        test_case=test_case,
                    )

    results.print_results()

    if JSON_OUTPUT:
        payload = results.to_dict()
        payload["env"] = _base.ENVIRONMENT_NAME
        payload["include_namespaces"] = sorted(INCLUDE_NAMESPACES)
        payload["exclude_namespaces"] = sorted(EXCLUDE_NAMESPACES)
        payload["references_checked"] = len(refs)

        with open(JSON_OUTPUT, "w", encoding="utf-8") as handle:
            json.dump(payload, handle, indent=2)

        logger.info("JSON report written to %s", JSON_OUTPUT)


if __name__ == "__main__":
    sys.exit(_base.execute(run_checks))
