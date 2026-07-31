#!/usr/bin/env python3
"""ECR image tag/digest existence sanity checks for Kubernetes workloads.

Purpose
-------
This script validates that container images referenced by Kubernetes workloads
exist in Amazon ECR. It is designed to catch registry-reference issues before
or right after rollout, especially ImagePullBackOff caused by missing tags.

What this script checks
-----------------------
    T1  Workloads are discoverable (Deployment, StatefulSet, DaemonSet)
    T2  Container image references are discoverable and parseable
    T3  ECR image references point to existing repository + tag/digest
    T4  Non-ECR image references follow configured policy
    T5  imagePullSecrets integrity for workloads that explicitly configure them
    T6  ServiceAccount-inherited imagePullSecrets integrity when configured

Notes
-----
    - Uses describe-images to verify exact imageTag or imageDigest existence.
    - Does not pull images and does not validate image runtime behavior.

Error taxonomy
--------------
The T3 check distinguishes missing images from authorization and lookup issues.
For each ECR image reference, this is the expected mapping:

        - describe-images returns success
            -> "image found"

        - describe-images returns ImageNotFoundException
            -> "image tag/digest not found"

        - describe-images returns RepositoryNotFoundException
            -> "repository not found"

        - describe-images returns AccessDeniedException
            -> fallback to batch-get-image

                - batch-get-image returns image in images[]
                    -> "image found (verified via batch-get-image fallback)"

                - batch-get-image failures[] contains ImageNotFound
                    -> "image tag/digest not found"

                - batch-get-image failures[] contains RepositoryNotFound
                    -> "repository not found"

                - batch-get-image returns AccessDenied
                    -> "access denied to ECR image checks (requires ecr:DescribeImages or
                         ecr:BatchGetImage, plus cross-account repository policy)"

        - unknown/non-classified AWS CLI errors
            -> "aws ecr describe-images error: ..." or
                 "aws ecr batch-get-image error: ..."

Environment variables
---------------------
    INCLUDE_NAMESPACES            Optional comma-separated allowlist
    EXCLUDE_NAMESPACES            Optional comma-separated blocklist
                                  Defaults to: kube-system,kube-public,kube-node-lease
    ECR_REGION                    Optional ECR region override (fallback REGION_NAME/AWS_REGION)
    FAIL_ON_NON_ECR_IMAGE         true/false, default false
    ACCEPT_EXTERNAL_HOSTED_IMAGES true/false, default true
    ALLOWED_EXTERNAL_REGISTRIES   Optional comma-separated registry allowlist (for non-ECR)
    FAIL_ON_MUTABLE_TAGS          true/false, default false (flags latest tag)
    ECR_SANITY_JSON_OUTPUT        Optional JSON output file path
    ECR_SANITY_TABLE_JSON_OUTPUT  Optional second JSON path with compact table + per-image records
                                  Default: container_images_overview.json

Usage
-----
    python .github/scripts/diagnostics/ecr_image_tag_existence_sanity.py
"""

from __future__ import annotations

from collections import Counter, defaultdict
import json
import logging
import os
import re
import subprocess
import sys
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from utilities.sanity_base import SanityBase  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from utilities.test_result import TestResult  # noqa: E402  # pylint: disable=wrong-import-position,import-error

COMPONENT_NAME = "ecr-image-tag-existence-sanity"

# Test default: keep explicit env value if provided by workflow/shell.
# os.environ.setdefault("REGION_NAME", "us-east-1")

_base: SanityBase = SanityBase(COMPONENT_NAME, "ECR Image Tag/Digest Existence")
logger: logging.Logger = _base.logger
results: TestResult = _base.results

DEFAULT_EXCLUDE_NAMESPACES = {"kube-system", "kube-public", "kube-node-lease"}

_include_raw = os.getenv("INCLUDE_NAMESPACES", "")
INCLUDE_NAMESPACES: set[str] = {s.strip() for s in _include_raw.split(",") if s.strip()}

_exclude_raw = os.getenv("EXCLUDE_NAMESPACES", "")
EXCLUDE_NAMESPACES: set[str] = {s.strip() for s in _exclude_raw.split(",") if s.strip()}
if not EXCLUDE_NAMESPACES:
    EXCLUDE_NAMESPACES = set(DEFAULT_EXCLUDE_NAMESPACES)

FAIL_ON_NON_ECR_IMAGE = os.getenv("FAIL_ON_NON_ECR_IMAGE", "false").strip().lower() == "true"
ACCEPT_EXTERNAL_HOSTED_IMAGES = os.getenv("ACCEPT_EXTERNAL_HOSTED_IMAGES", "true").strip().lower() == "true"
FAIL_ON_MUTABLE_TAGS = os.getenv("FAIL_ON_MUTABLE_TAGS", "false").strip().lower() == "true"

_allowed_ext_raw = os.getenv("ALLOWED_EXTERNAL_REGISTRIES", "")
ALLOWED_EXTERNAL_REGISTRIES: set[str] = {s.strip().lower() for s in _allowed_ext_raw.split(",") if s.strip()}

JSON_OUTPUT: str = os.getenv("ECR_SANITY_JSON_OUTPUT", "")
TABLE_JSON_OUTPUT_RAW: str = os.getenv("ECR_SANITY_TABLE_JSON_OUTPUT", "").strip()

LOGS_DIR = Path(__file__).resolve().parent.parent / "__logs__"
if TABLE_JSON_OUTPUT_RAW:
    _table_output_path = Path(TABLE_JSON_OUTPUT_RAW)
    TABLE_JSON_OUTPUT: Path = _table_output_path if _table_output_path.is_absolute() else LOGS_DIR / _table_output_path
else:
    TABLE_JSON_OUTPUT = LOGS_DIR / "container_images_overview.json"

# ECR registry pattern: <account-id>.dkr.ecr.<region>.amazonaws.com
ECR_REGISTRY_RE = re.compile(r"^(?P<account>\d{12})\.dkr\.ecr\.(?P<region>[a-z0-9-]+)\.amazonaws\.com$")


def _namespace_selected(namespace: str) -> bool:
    """Return whether a namespace should be included in this run.

    Selection order is intentional:
    1) If INCLUDE_NAMESPACES is set, only listed namespaces are eligible.
    2) EXCLUDE_NAMESPACES is always enforced afterward.

    This allows users to define a broad include set while still excluding
    sensitive/system namespaces.
    """
    if INCLUDE_NAMESPACES and namespace not in INCLUDE_NAMESPACES:
        return False
    if namespace in EXCLUDE_NAMESPACES:
        return False
    return True


def _kubectl_json(*args: str) -> dict[str, Any]:
    """Run a kubectl command through SanityBase and parse JSON output.

    Returns an empty dict for command failures, empty stdout, or JSON parse
    errors. This keeps callers simple and enables graceful degradation where
    checks can emit structured failures/warnings instead of crashing.
    """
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


def _workload_id(item: dict[str, Any]) -> tuple[str, str, str]:
    """Extract a stable workload identifier tuple from a K8s object.

    Returns (kind, namespace, name) with safe defaults if fields are missing.
    """
    kind = str(item.get("kind", "Unknown"))
    metadata = item.get("metadata", {}) or {}
    namespace = str(metadata.get("namespace", "default"))
    name = str(metadata.get("name", "unknown"))
    return kind, namespace, name


def _extract_images(item: dict[str, Any]) -> list[dict[str, str]]:
    """Collect image references from both containers and initContainers.

    The returned rows include workload and container metadata so downstream
    result messages can point to the exact source object/container.
    """
    refs: list[dict[str, str]] = []

    kind, namespace, workload_name = _workload_id(item)
    template_spec = (
        item.get("spec", {})
        .get("template", {})
        .get("spec", {})
    )

    for section in ("containers", "initContainers"):
        for container in template_spec.get(section, []) or []:
            container_name = str(container.get("name", "unknown-container"))
            image = str(container.get("image", "")).strip()
            refs.append(
                {
                    "kind": kind,
                    "namespace": namespace,
                    "workload": workload_name,
                    "container": container_name,
                    "container_section": section,
                    "image": image,
                }
            )

    return refs


def _extract_image_pull_secret_refs(item: dict[str, Any]) -> list[dict[str, str]]:
    """Collect explicit imagePullSecrets configured on workload pod templates.

    Only pod template-level imagePullSecrets are considered. Workloads without
    configured imagePullSecrets are intentionally skipped by T5.
    """
    refs: list[dict[str, str]] = []

    kind, namespace, workload_name = _workload_id(item)
    template_spec = (
        item.get("spec", {})
        .get("template", {})
        .get("spec", {})
    )

    for secret_ref in template_spec.get("imagePullSecrets", []) or []:
        secret_name = str((secret_ref or {}).get("name", "")).strip()
        refs.append(
            {
                "kind": kind,
                "namespace": namespace,
                "workload": workload_name,
                "secret_name": secret_name,
            }
        )

    return refs


def _extract_service_account_name(item: dict[str, Any]) -> str:
    """Return pod-template ServiceAccount name for a workload.

    Kubernetes defaults pods to the namespace 'default' ServiceAccount when
    serviceAccountName is omitted, so this helper mirrors that behavior.
    """
    template_spec = (
        item.get("spec", {})
        .get("template", {})
        .get("spec", {})
    )
    sa_name = str(template_spec.get("serviceAccountName", "")).strip()
    return sa_name or "default"


def _validate_image_pull_secret_integrity(
    *,
    namespace: str,
    secret_name: str,
    test_case: str,
    check_prefix: str,
    cache: dict[tuple[str, str], dict[str, Any] | None],
) -> None:
    """Validate one imagePullSecret reference used by T5 or T6 checks.

    Validation criteria:
    - Secret name is present.
    - Secret object exists in the workload namespace.
    - Secret type is docker auth compatible.
    - Required docker auth data key is present.

    A shared per-run cache prevents repeated kubectl lookups for the same
    namespace/secret pair when referenced by multiple workloads.
    """
    if not secret_name:
        results.add_failed(
            f"{check_prefix}: imagePullSecret name present",
            "imagePullSecrets contains an empty secret name.",
            test_case=test_case,
        )
        return

    cache_key = (namespace, secret_name)
    if cache_key not in cache:
        secret = _kubectl_json("get", "secret", secret_name, "-n", namespace, "-o", "json")
        cache[cache_key] = secret or None

    secret_payload = cache[cache_key]
    if secret_payload is None:
        results.add_failed(
            f"{check_prefix}: imagePullSecret exists",
            f"imagePullSecret '{secret_name}' not found in namespace '{namespace}'.",
            test_case=test_case,
        )
        return

    secret_type = str(secret_payload.get("type", "")).strip()
    if secret_type not in {"kubernetes.io/dockerconfigjson", "kubernetes.io/dockercfg"}:
        results.add_failed(
            f"{check_prefix}: imagePullSecret type",
            (
                f"imagePullSecret '{secret_name}' has unsupported type '{secret_type}'. "
                "Expected kubernetes.io/dockerconfigjson or kubernetes.io/dockercfg."
            ),
            test_case=test_case,
        )
        return

    data = secret_payload.get("data", {}) or {}
    required_key = ".dockerconfigjson" if secret_type == "kubernetes.io/dockerconfigjson" else ".dockercfg"
    if required_key not in data:
        results.add_failed(
            f"{check_prefix}: imagePullSecret data",
            f"imagePullSecret '{secret_name}' is missing required key '{required_key}'.",
            test_case=test_case,
        )
        return

    results.add_passed(
        f"{check_prefix}: imagePullSecret integrity",
        f"imagePullSecret '{secret_name}' exists with valid type/data.",
        test_case=test_case,
    )


def _parse_image_reference(image: str) -> dict[str, str | None]:
    """Parse image into registry/repository/tag/digest.

    Parsing rules follow Docker image conventions:
    - If no explicit registry is present, registry defaults to docker.io.
    - If no explicit tag/digest is present, tag defaults to latest.
    - Digest references (name@sha256:...) take precedence over tag parsing.
    - For docker.io single-segment repos, library/ is injected.

    Returns a normalized structure containing registry, repository, tag/digest,
    and parse_error for caller-side policy/error reporting.
    """
    image = image.strip()
    if not image:
        return {
            "registry": None,
            "repository": None,
            "tag": None,
            "digest": None,
            "normalized": image,
            "parse_error": "empty image reference",
        }

    digest = None
    name_part = image
    if "@" in image:
        name_part, digest = image.rsplit("@", 1)

    tag = None
    if digest is None:
        last_slash = name_part.rfind("/")
        last_colon = name_part.rfind(":")
        if last_colon > last_slash:
            name_part, tag = name_part[:last_colon], name_part[last_colon + 1 :]
        else:
            tag = "latest"

    path_parts = name_part.split("/")
    first = path_parts[0]

    if "." in first or ":" in first or first == "localhost":
        registry = first
        repository = "/".join(path_parts[1:])
    else:
        registry = "docker.io"
        repository = name_part

    if registry == "docker.io" and "/" not in repository:
        repository = f"library/{repository}"

    if not repository:
        return {
            "registry": registry,
            "repository": None,
            "tag": tag,
            "digest": digest,
            "normalized": image,
            "parse_error": "missing repository",
        }

    return {
        "registry": registry,
        "repository": repository,
        "tag": tag,
        "digest": digest,
        "normalized": image,
        "parse_error": None,
    }


def _aws_ecr_describe_image(
    repository: str,
    *,
    region: str,
    registry_id: str | None = None,
    tag: str | None = None,
    digest: str | None = None,
) -> tuple[bool, str]:
    """Validate an ECR image tag/digest via aws ecr describe-images.

    Critical behavior:
    - Uses --registry-id when provided to support cross-account ECR hosts
      like 602401143452.dkr.ecr.us-east-1.amazonaws.com.
    - On DescribeImages access denied, falls back to BatchGetImage because
      pull-oriented roles often allow ecr:BatchGetImage but not DescribeImages.

    Returns:
        (True, reason) when image exists
        (False, reason) when missing/unresolvable/unauthorized
    """
    if not (tag or digest):
        return False, "neither tag nor digest specified"

    cmd = [
        "aws",
        "ecr",
        "describe-images",
        "--repository-name",
        repository,
        "--region",
        region,
        "--output",
        "json",
    ]

    if registry_id:
        cmd.extend(["--registry-id", registry_id])

    image_id = []
    if tag:
        image_id.extend(["imageTag=" + tag])
    if digest:
        image_id.extend(["imageDigest=" + digest])

    cmd.extend(["--image-ids", *image_id])

    logger.debug("Running command: %s", " ".join(cmd))
    proc = subprocess.run(cmd, capture_output=True, text=True, check=False)

    if proc.returncode == 0:
        return True, "image found"

    stderr = (proc.stderr or "").strip()
    if (
        "AccessDeniedException" in stderr
        or "is not authorized to perform: ecr:DescribeImages" in stderr
        or "not authorized to perform: ecr:DescribeImages" in stderr
    ):
        # Critical fallback path: supports environments where repository pull
        # access is granted but explicit describe permission is not.
        return _aws_ecr_batch_get_image(
            repository,
            region=region,
            registry_id=registry_id,
            tag=tag,
            digest=digest,
        )
    if "ImageNotFoundException" in stderr:
        return False, "image tag/digest not found"
    if "RepositoryNotFoundException" in stderr:
        return False, "repository not found"
    return False, f"aws ecr describe-images error: {stderr or 'unknown error'}"


def _aws_ecr_batch_get_image(
    repository: str,
    *,
    region: str,
    registry_id: str | None = None,
    tag: str | None = None,
    digest: str | None = None,
) -> tuple[bool, str]:
    """Fallback verifier using aws ecr batch-get-image.

    Why this exists:
    - Some IAM setups permit pulling image manifests (BatchGetImage) but deny
      image metadata enumeration (DescribeImages).
    - This path helps distinguish true missing images from permission gaps.

    Behavior notes:
    - Non-zero CLI exit usually carries access/repository errors in stderr.
    - Zero CLI exit may still contain semantic failures in payload['failures'].
    """
    if not (tag or digest):
        return False, "neither tag nor digest specified"

    cmd = [
        "aws",
        "ecr",
        "batch-get-image",
        "--repository-name",
        repository,
        "--region",
        region,
        "--output",
        "json",
    ]

    if registry_id:
        cmd.extend(["--registry-id", registry_id])

    image_id = []
    if tag:
        image_id.extend(["imageTag=" + tag])
    if digest:
        image_id.extend(["imageDigest=" + digest])

    cmd.extend(["--image-ids", *image_id])

    logger.debug("Running fallback command: %s", " ".join(cmd))
    proc = subprocess.run(cmd, capture_output=True, text=True, check=False)

    stderr = (proc.stderr or "").strip()
    if proc.returncode != 0:
        if (
            "AccessDeniedException" in stderr
            or "is not authorized to perform: ecr:BatchGetImage" in stderr
            or "not authorized to perform: ecr:BatchGetImage" in stderr
        ):
            return False, "access denied to ECR image checks (requires ecr:DescribeImages or ecr:BatchGetImage, plus cross-account repository policy)"
        if "RepositoryNotFoundException" in stderr:
            return False, "repository not found"
        return False, f"aws ecr batch-get-image error: {stderr or 'unknown error'}"

    stdout = (proc.stdout or "").strip()
    try:
        payload = json.loads(stdout) if stdout else {}
    except json.JSONDecodeError:
        return False, "could not parse aws ecr batch-get-image output"

    images = payload.get("images", []) or []
    failures = payload.get("failures", []) or []

    if images:
        return True, "image found (verified via batch-get-image fallback)"

    if failures:
        # AWS commonly reports ImageNotFound or RepositoryNotFound inside failures[] with 200 response.
        failure_codes = {str(f.get("failureCode", "")) for f in failures}
        if "ImageNotFound" in failure_codes:
            return False, "image tag/digest not found"
        if "RepositoryNotFound" in failure_codes:
            return False, "repository not found"
        if "AccessDenied" in failure_codes:
            return False, "access denied to ECR image checks (requires ecr:DescribeImages or ecr:BatchGetImage, plus cross-account repository policy)"

    return False, "image not returned by batch-get-image"


def _is_allowed_external_registry(registry: str) -> bool:
    """Return True when registry is explicitly allowlisted as external."""
    if not ALLOWED_EXTERNAL_REGISTRIES:
        return False
    return registry.lower() in ALLOWED_EXTERNAL_REGISTRIES


def _short_image_name(image: str) -> str:
    """Return a compact repository:tag/digest form without registry host.

    Examples:
    - registry-1.docker.io/bitnami/postgresql:latest -> bitnami/postgresql:latest
    - 123456789012.dkr.ecr.us-east-1.amazonaws.com/app/api:1.2.3 -> app/api:1.2.3
    """
    image = image.strip()
    if not image:
        return image

    image_no_digest = image.split("@", 1)[0]
    parts = image_no_digest.split("/")
    if len(parts) > 1:
        first = parts[0]
        if "." in first or ":" in first or first == "localhost":
            return "/".join(parts[1:]) + ("@" + image.split("@", 1)[1] if "@" in image else "")
    return image


def _canonical_registry_for_grouping(registry: str) -> str:
    """Normalize equivalent registry hosts for grouped reporting.

    This keeps compact-table counts stable when the same source registry is
    referenced via different host aliases.
    """
    normalized = registry.strip().lower()
    if normalized in {"docker.io", "registry-1.docker.io", "index.docker.io"}:
        return "docker.io"
    return normalized


def _status_rank(status: str) -> int:
    """Return severity rank for registry rollups."""
    normalized = status.strip().lower()
    if normalized == "failed":
        return 3
    if normalized == "warned":
        return 2
    if normalized == "passed":
        return 1
    return 0


def _merge_record_status(record: dict[str, Any], status: str, reason: str | None = None) -> None:
    """Merge one check outcome into a per-image analysis record.

    Status is merged using worst-case precedence: failed > warned > passed.
    """
    current = str(record.get("result_status", "passed"))
    if _status_rank(status) > _status_rank(current):
        record["result_status"] = status

    if reason:
        reasons = record.setdefault("result_reasons", [])
        if isinstance(reasons, list) and reason not in reasons:
            reasons.append(reason)


def _summarize_by_registry(records: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Build grouped registry summary rows from per-image analysis records."""
    grouped: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for record in records:
        grouped[_canonical_registry_for_grouping(str(record["registry"]))].append(record)

    rows: list[dict[str, Any]] = []
    for registry, group in grouped.items():
        location_type = "External"
        if any(str(g.get("location_type", "")) == "ECR" for g in group):
            location_type = "ECR"
        elif any(str(g.get("location_type", "")) == "Unknown" for g in group):
            location_type = "Unknown"

        unique_repos = sorted({str(g.get("repository", "")) for g in group if g.get("repository")})
        mutable_images = sorted(
            {
                _short_image_name(str(g.get("image", "")))
                for g in group
                if bool(g.get("mutable", False))
            }
        )
        examples = ", ".join(unique_repos[:4])
        passed_refs = sum(1 for g in group if str(g.get("result_status", "passed")) == "passed")
        warned_refs = sum(1 for g in group if str(g.get("result_status", "passed")) == "warned")
        failed_refs = sum(1 for g in group if str(g.get("result_status", "passed")) == "failed")
        parse_error_refs = sum(1 for g in group if bool(g.get("parse_error", False)))

        reasons_counter: Counter[str] = Counter()
        for g in group:
            reasons = g.get("result_reasons", [])
            if isinstance(reasons, list):
                for reason in reasons:
                    if reason:
                        reasons_counter[str(reason)] += 1
        top_reasons = [reason for reason, _ in reasons_counter.most_common(3)]

        rows.append(
            {
                "registry": registry,
                "location_type": location_type,
                "image_refs": len(group),
                "unique_repos": len(unique_repos),
                "mutable_refs": sum(1 for g in group if bool(g.get("mutable", False))),
                "mutable_images": mutable_images,
                "passed_refs": passed_refs,
                "warned_refs": warned_refs,
                "failed_refs": failed_refs,
                "parse_error_refs": parse_error_refs,
                "top_reasons": top_reasons,
                "examples": examples,
            }
        )

    rows.sort(
        key=lambda row: (
            -int(row["failed_refs"]),
            -int(row["warned_refs"]),
            row["location_type"] != "ECR",
            -int(row["image_refs"]),
            str(row["registry"]),
        )
    )
    return rows


def _print_registry_compact_table(records: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Print compact registry table after the standard sanity summary.

    Returns the rows so callers can reuse them in JSON output.
    """
    if not records:
        logger.info("| Registry compact table                                                                                                                           -> INFO   [No image records collected.]")
        return []

    rows = _summarize_by_registry(records)

    logger.info("| %s", "-" * 155)
    logger.info("| Registry compact table                                                                                                                           -> INFO   [Grouped by image location + risk]")
    logger.info(
        "| %-42s | %-8s | %5s | %5s | %6s | %5s | %5s | %5s | %-36s",
        "Image location",
        "Type",
        "Refs",
        "Repos",
        "Mut",
        "Pass",
        "Warn",
        "Fail",
        "Top reason",
    )
    logger.info("| %s", "-" * 155)

    for row in rows:
        top_reason = row["top_reasons"][0] if row.get("top_reasons") else "-"
        logger.info(
            "| %-42s | %-8s | %5d | %5d | %6d | %5d | %5d | %5d | %-36s",
            row["registry"][:42],
            row["location_type"],
            int(row["image_refs"]),
            int(row["unique_repos"]),
            int(row["mutable_refs"]),
            int(row["passed_refs"]),
            int(row["warned_refs"]),
            int(row["failed_refs"]),
            str(top_reason)[:36],
        )

    logger.info("| %s", "-" * 155)

    return rows


def _write_outputs(
    *,
    ecr_region: str,
    image_refs_count: int,
    unique_ecr_refs_count: int,
    pull_secret_checks: int,
    inherited_pull_secret_checks: int,
    registry_rows: list[dict[str, Any]],
    analysis_records: list[dict[str, Any]],
    workloads_discovered_total: int,
    workloads_after_filter: int,
    early_exit_reason: str | None,
) -> None:
    """Write summary/table JSON outputs with deterministic schema.

    This helper is used for both normal completion and early-return paths so
    machine consumers always receive consistent payload fields.
    """
    if JSON_OUTPUT:
        payload = results.to_dict()
        payload["env"] = _base.ENVIRONMENT_NAME
        payload["include_namespaces"] = sorted(INCLUDE_NAMESPACES)
        payload["exclude_namespaces"] = sorted(EXCLUDE_NAMESPACES)
        payload["fail_on_non_ecr_image"] = FAIL_ON_NON_ECR_IMAGE
        payload["accept_external_hosted_images"] = ACCEPT_EXTERNAL_HOSTED_IMAGES
        payload["fail_on_mutable_tags"] = FAIL_ON_MUTABLE_TAGS
        payload["allowed_external_registries"] = sorted(ALLOWED_EXTERNAL_REGISTRIES)
        payload["ecr_region"] = ecr_region
        payload["workloads_discovered_total"] = workloads_discovered_total
        payload["workloads_after_filter"] = workloads_after_filter
        payload["image_references_checked"] = image_refs_count
        payload["unique_ecr_references_checked"] = unique_ecr_refs_count
        payload["image_pull_secret_references_checked"] = pull_secret_checks
        payload["inherited_image_pull_secret_references_checked"] = inherited_pull_secret_checks
        payload["early_exit_reason"] = early_exit_reason
        payload["registry_compact_summary"] = registry_rows

        output_path = Path(JSON_OUTPUT)
        if output_path.parent and str(output_path.parent) != ".":
            output_path.parent.mkdir(parents=True, exist_ok=True)

        with open(output_path, "w", encoding="utf-8") as handle:
            json.dump(payload, handle, indent=2)

        logger.info("JSON report written to %s", output_path)

    if TABLE_JSON_OUTPUT:
        table_payload = {
            "component": COMPONENT_NAME,
            "env": _base.ENVIRONMENT_NAME,
            "ecr_region": ecr_region,
            "workloads_discovered_total": workloads_discovered_total,
            "workloads_after_filter": workloads_after_filter,
            "image_references_checked": image_refs_count,
            "unique_ecr_references_checked": unique_ecr_refs_count,
            "image_pull_secret_references_checked": pull_secret_checks,
            "inherited_image_pull_secret_references_checked": inherited_pull_secret_checks,
            "early_exit_reason": early_exit_reason,
            "registry_compact_summary": registry_rows,
            "image_analysis_records": analysis_records,
        }

        TABLE_JSON_OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        with open(TABLE_JSON_OUTPUT, "w", encoding="utf-8") as handle:
            json.dump(table_payload, handle, indent=2)

        logger.info("Table JSON report written to %s", TABLE_JSON_OUTPUT)


def run_checks() -> None:
    """Execute end-to-end ECR registry/image validation checks.

    Flow:
    - T1: discover workloads after namespace filtering
    - T2: discover + parse image references
    - T3: validate ECR image existence (with cross-account + fallback logic)
    - T4: enforce policy around non-ECR registries and mutable tags

    The function is designed to continue on per-image failures so operators get
    a full report from one run instead of failing fast on first error.
    """
    _base.context_info()

    early_exit_reason: str | None = None
    workloads_discovered_total = 0
    workloads_after_filter = 0
    image_refs_count = 0
    unique_ecr_refs_count = 0
    pull_secret_checks = 0
    inherited_pull_secret_checks = 0
    analysis_records: list[dict[str, Any]] = []
    registry_rows: list[dict[str, Any]] = []

    if not _base.has_environment_name():
        results.add_warned(
            "Environment setup",
            "ENVIRONMENT_NAME is not set. Running checks against current kubectl context only.",
            test_case=None,
        )

    ecr_region = (
        os.getenv("ECR_REGION", "").strip()
        or os.getenv("REGION_NAME", "").strip()
        or os.getenv("AWS_REGION", "").strip()
    )
    if not ecr_region:
        results.add_failed(
            "Config: ECR region",
            "ECR_REGION/REGION_NAME/AWS_REGION not set; cannot query ECR.",
            test_case=None,
        )
        results.print_results()
        early_exit_reason = "missing_ecr_region"
        _write_outputs(
            ecr_region=ecr_region,
            image_refs_count=image_refs_count,
            unique_ecr_refs_count=unique_ecr_refs_count,
            pull_secret_checks=pull_secret_checks,
            inherited_pull_secret_checks=inherited_pull_secret_checks,
            registry_rows=registry_rows,
            analysis_records=analysis_records,
            workloads_discovered_total=workloads_discovered_total,
            workloads_after_filter=workloads_after_filter,
            early_exit_reason=early_exit_reason,
        )
        return

    logger.info(
        "External hosted image policy: ACCEPT_EXTERNAL_HOSTED_IMAGES=%s",
        ACCEPT_EXTERNAL_HOSTED_IMAGES,
    )
    logger.info(
        "Allowed external registries: %s",
        ", ".join(sorted(ALLOWED_EXTERNAL_REGISTRIES)) if ALLOWED_EXTERNAL_REGISTRIES else "(none configured)",
    )

    workloads = _kubectl_json("get", "deploy,statefulset,daemonset", "-A", "-o", "json").get("items", [])
    workloads_discovered_total = len(workloads)

    filtered_workloads: list[dict[str, Any]] = []
    for item in workloads:
        _, namespace, _ = _workload_id(item)
        if _namespace_selected(namespace):
            filtered_workloads.append(item)

    workloads_after_filter = len(filtered_workloads)

    if not filtered_workloads:
        results.add_failed(
            "T1: Workloads discovered",
            (
                "No workloads found after namespace filtering; cannot run ECR image checks. "
                f"Discovered={workloads_discovered_total}, after_filter={workloads_after_filter}, "
                f"include={sorted(INCLUDE_NAMESPACES)}, exclude={sorted(EXCLUDE_NAMESPACES)}"
            ),
            test_case=None,
        )
        results.print_results()
        early_exit_reason = "no_workloads_after_filter"
        _write_outputs(
            ecr_region=ecr_region,
            image_refs_count=image_refs_count,
            unique_ecr_refs_count=unique_ecr_refs_count,
            pull_secret_checks=pull_secret_checks,
            inherited_pull_secret_checks=inherited_pull_secret_checks,
            registry_rows=registry_rows,
            analysis_records=analysis_records,
            workloads_discovered_total=workloads_discovered_total,
            workloads_after_filter=workloads_after_filter,
            early_exit_reason=early_exit_reason,
        )
        return

    results.add_passed(
        "T1: Workloads discovered",
        f"Found {len(filtered_workloads)} workloads across selected namespaces.",
        test_case=None,
    )

    image_refs: list[dict[str, str]] = []
    pull_secret_refs: list[dict[str, str]] = []
    workload_sa_refs: list[dict[str, str]] = []
    for item in filtered_workloads:
        kind, namespace, workload_name = _workload_id(item)
        image_refs.extend(_extract_images(item))
        explicit_pull_secrets = _extract_image_pull_secret_refs(item)
        pull_secret_refs.extend(explicit_pull_secrets)
        workload_sa_refs.append(
            {
                "kind": kind,
                "namespace": namespace,
                "workload": workload_name,
                "service_account": _extract_service_account_name(item),
                "has_explicit_pull_secrets": "true" if explicit_pull_secrets else "false",
            }
        )

    if not image_refs:
        results.add_warned(
            "T2: Image references discovered",
            "No container image references found in selected workloads.",
            test_case=None,
        )
        results.print_results()
        early_exit_reason = "no_image_references"
        _write_outputs(
            ecr_region=ecr_region,
            image_refs_count=image_refs_count,
            unique_ecr_refs_count=unique_ecr_refs_count,
            pull_secret_checks=pull_secret_checks,
            inherited_pull_secret_checks=inherited_pull_secret_checks,
            registry_rows=registry_rows,
            analysis_records=analysis_records,
            workloads_discovered_total=workloads_discovered_total,
            workloads_after_filter=workloads_after_filter,
            early_exit_reason=early_exit_reason,
        )
        return

    results.add_passed(
        "T2: Image references discovered",
        f"Found {len(image_refs)} image references in workload specs.",
        test_case=None,
    )

    image_refs_count = len(image_refs)

    # Cache AWS lookups by registry/repository/tag/digest tuple.
    ecr_cache: dict[tuple[str, str, str | None, str | None], tuple[bool, str]] = {}

    for ref in image_refs:
        kind = ref["kind"]
        namespace = ref["namespace"]
        workload = ref["workload"]
        container = ref["container"]
        image = ref["image"]

        test_case = f"{kind}/{namespace}/{workload}"

        parsed = _parse_image_reference(image)
        parse_error = parsed["parse_error"]
        registry = parsed["registry"]
        repository = parsed["repository"]
        tag = parsed["tag"]
        digest = parsed["digest"]

        if parse_error or not registry or not repository:
            analysis_records.append(
                {
                    "registry": str((registry or "unparsed")).lower(),
                    "repository": str(repository or ""),
                    "image": image,
                    "kind": kind,
                    "namespace": namespace,
                    "workload": workload,
                    "container": container,
                    "tag": tag,
                    "digest": digest,
                    "mutable": bool(tag == "latest"),
                    "location_type": "Unknown",
                    "result_status": "failed",
                    "result_reasons": [f"parse error: {parse_error or 'unknown parse error'}"],
                    "parse_error": True,
                }
            )
            results.add_failed(
                f"T2: Parse image reference [{container}]",
                f"Invalid image '{image}': {parse_error or 'unknown parse error'}",
                test_case=test_case,
            )
            continue

        analysis_records.append(
            {
                "registry": registry.lower(),
                "repository": repository,
                "image": image,
                "kind": kind,
                "namespace": namespace,
                "workload": workload,
                "container": container,
                "tag": tag,
                "digest": digest,
                "mutable": tag == "latest",
                "location_type": "External",
                "result_status": "passed",
                "result_reasons": [],
                "parse_error": False,
            }
        )

        if tag == "latest":
            if FAIL_ON_MUTABLE_TAGS:
                _merge_record_status(
                    analysis_records[-1],
                    "failed",
                    "mutable tag 'latest' forbidden by policy",
                )
                results.add_failed(
                    f"T4: Mutable tag policy [{container}]",
                    f"Image '{image}' uses mutable tag 'latest' and policy is fail-on-mutable-tags.",
                    test_case=test_case,
                )
            else:
                _merge_record_status(
                    analysis_records[-1],
                    "warned",
                    "mutable tag 'latest' used",
                )
                results.add_warned(
                    f"T4: Mutable tag policy [{container}]",
                    f"Image '{image}' uses mutable tag 'latest'.",
                    test_case=test_case,
                )

        ecr_match = ECR_REGISTRY_RE.match(registry)
        if not ecr_match:
            # Critical policy branch: non-ECR images do not run AWS lookups,
            # they are evaluated only against configured registry policy.
            if ACCEPT_EXTERNAL_HOSTED_IMAGES:
                _merge_record_status(
                    analysis_records[-1],
                    "passed",
                    "external hosted image accepted by policy",
                )
                results.add_passed(
                    f"T4: Non-ECR registry policy [{container}]",
                    f"Image '{image}' uses non-ECR registry '{registry}' and is accepted by policy.",
                    test_case=test_case,
                )
            elif _is_allowed_external_registry(registry):
                _merge_record_status(
                    analysis_records[-1],
                    "warned",
                    "allowed non-ECR registry",
                )
                results.add_warned(
                    f"T4: Non-ECR registry policy [{container}]",
                    f"Image '{image}' uses allowed external registry '{registry}'.",
                    test_case=test_case,
                )
            elif FAIL_ON_NON_ECR_IMAGE:
                _merge_record_status(
                    analysis_records[-1],
                    "failed",
                    "non-ECR registry forbidden by policy",
                )
                results.add_failed(
                    f"T4: Non-ECR registry policy [{container}]",
                    f"Image '{image}' uses non-ECR registry '{registry}' and policy forbids it.",
                    test_case=test_case,
                )
            else:
                _merge_record_status(
                    analysis_records[-1],
                    "warned",
                    "non-ECR registry used",
                )
                results.add_warned(
                    f"T4: Non-ECR registry policy [{container}]",
                    f"Image '{image}' uses non-ECR registry '{registry}'.",
                    test_case=test_case,
                )
            continue

        analysis_records[-1]["location_type"] = "ECR"

        # Critical T3 path: extract both region and owning account from the
        # image registry host to avoid querying the caller account by accident.
        image_region = ecr_match.group("region") or ecr_region
        image_account = ecr_match.group("account")
        cache_key = (registry, repository, tag, digest)
        if cache_key not in ecr_cache:
            ecr_cache[cache_key] = _aws_ecr_describe_image(
                repository,
                region=image_region,
                registry_id=image_account,
                tag=tag,
                digest=digest,
            )

        exists, reason = ecr_cache[cache_key]
        if exists:
            _merge_record_status(analysis_records[-1], "passed", reason)
            details = f"Image exists in ECR: {registry}/{repository} ({'digest=' + digest if digest else 'tag=' + str(tag)})"
            results.add_passed(
                f"T3: ECR image exists [{container}]",
                details,
                test_case=test_case,
            )
        else:
            _merge_record_status(analysis_records[-1], "failed", reason)
            details = f"Image missing/unresolvable in ECR: {registry}/{repository} ({'digest=' + digest if digest else 'tag=' + str(tag)}): {reason}"
            results.add_failed(
                f"T3: ECR image exists [{container}]",
                details,
                test_case=test_case,
            )

    # T5: Validate imagePullSecrets only for workloads that explicitly set them.
    pull_secret_cache: dict[tuple[str, str], dict[str, Any] | None] = {}
    pull_secret_checks = 0

    for ref in pull_secret_refs:
        kind = ref["kind"]
        namespace = ref["namespace"]
        workload = ref["workload"]
        secret_name = ref["secret_name"]

        test_case = f"{kind}/{namespace}/{workload}"
        pull_secret_checks += 1
        _validate_image_pull_secret_integrity(
            namespace=namespace,
            secret_name=secret_name,
            test_case=test_case,
            check_prefix="T5",
            cache=pull_secret_cache,
        )

    if pull_secret_checks == 0:
        results.add_passed(
            "T5: imagePullSecrets discovered",
            "No workloads with explicit imagePullSecrets found; check skipped by design.",
            test_case=None,
        )
    else:
        results.add_passed(
            "T5: imagePullSecrets discovered",
            f"Checked {pull_secret_checks} explicit imagePullSecret references.",
            test_case=None,
        )

    # T6: Validate inherited imagePullSecrets from ServiceAccounts when configured.
    service_account_cache: dict[tuple[str, str], dict[str, Any] | None] = {}
    inherited_pull_secret_checks = 0

    for workload in workload_sa_refs:
        if workload["has_explicit_pull_secrets"] == "true":
            # T6 only targets workloads relying on inherited ServiceAccount pull secrets.
            continue

        kind = workload["kind"]
        namespace = workload["namespace"]
        workload_name = workload["workload"]
        service_account = workload["service_account"] or "default"
        test_case = f"{kind}/{namespace}/{workload_name}"

        sa_cache_key = (namespace, service_account)
        if sa_cache_key not in service_account_cache:
            sa_payload = _kubectl_json("get", "serviceaccount", service_account, "-n", namespace, "-o", "json")
            service_account_cache[sa_cache_key] = sa_payload or None

        service_account_payload = service_account_cache[sa_cache_key]
        if service_account_payload is None:
            results.add_failed(
                "T6: ServiceAccount exists",
                f"ServiceAccount '{service_account}' not found in namespace '{namespace}'.",
                test_case=test_case,
            )
            continue

        inherited_refs = service_account_payload.get("imagePullSecrets", []) or []
        if not inherited_refs:
            # By design: skip workloads with no inherited pull secrets.
            continue

        for secret_ref in inherited_refs:
            inherited_pull_secret_checks += 1
            inherited_secret_name = str((secret_ref or {}).get("name", "")).strip()
            _validate_image_pull_secret_integrity(
                namespace=namespace,
                secret_name=inherited_secret_name,
                test_case=test_case,
                check_prefix="T6",
                cache=pull_secret_cache,
            )

    if inherited_pull_secret_checks == 0:
        results.add_passed(
            "T6: inherited imagePullSecrets discovered",
            "No workloads with ServiceAccount-inherited imagePullSecrets found; check skipped by design.",
            test_case=None,
        )
    else:
        results.add_passed(
            "T6: inherited imagePullSecrets discovered",
            f"Checked {inherited_pull_secret_checks} inherited imagePullSecret references.",
            test_case=None,
        )

    results.print_results()
    registry_rows = _print_registry_compact_table(analysis_records)
    unique_ecr_refs_count = len(ecr_cache)

    _write_outputs(
        ecr_region=ecr_region,
        image_refs_count=image_refs_count,
        unique_ecr_refs_count=unique_ecr_refs_count,
        pull_secret_checks=pull_secret_checks,
        inherited_pull_secret_checks=inherited_pull_secret_checks,
        registry_rows=registry_rows,
        analysis_records=analysis_records,
        workloads_discovered_total=workloads_discovered_total,
        workloads_after_filter=workloads_after_filter,
        early_exit_reason=early_exit_reason,
    )


if __name__ == "__main__":
    sys.exit(_base.execute(run_checks))
