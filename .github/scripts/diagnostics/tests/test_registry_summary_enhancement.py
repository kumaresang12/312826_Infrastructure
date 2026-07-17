"""Tests for enhanced registry compact summary metrics.

Run with:
  python -m pytest .github/scripts/diagnostics/tests/test_registry_summary_enhancement.py -v
"""

from __future__ import annotations

from functools import lru_cache
import importlib.util
import os
from pathlib import Path


@lru_cache(maxsize=1)
def _load_module():
    # Avoid file-handler creation in SanityBase during module import in tests.
    os.environ.setdefault("AWS_LAMBDA_FUNCTION_NAME", "pytest")

    module_path = Path(__file__).resolve().parents[1] / "ecr_image_tag_existence_sanity.py"
    module_name = f"ecr_image_tag_existence_sanity_summary_test_{os.getpid()}_{id(module_path)}"
    spec = importlib.util.spec_from_file_location(module_name, module_path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Could not load module spec from {module_path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def test_registry_summary_canonicalization_and_counts():
    module = _load_module()

    records = [
        {
            "registry": "docker.io",
            "repository": "library/nginx",
            "image": "docker.io/library/nginx:latest",
            "mutable": True,
            "location_type": "External",
            "result_status": "warned",
            "result_reasons": ["mutable tag 'latest' used"],
            "parse_error": False,
        },
        {
            "registry": "registry-1.docker.io",
            "repository": "library/nginx",
            "image": "registry-1.docker.io/library/nginx:latest",
            "mutable": True,
            "location_type": "External",
            "result_status": "warned",
            "result_reasons": ["mutable tag 'latest' used"],
            "parse_error": False,
        },
        {
            "registry": "index.docker.io",
            "repository": "bitnami/postgresql",
            "image": "index.docker.io/bitnami/postgresql:16.0",
            "mutable": False,
            "location_type": "External",
            "result_status": "passed",
            "result_reasons": ["allowed non-ECR registry"],
            "parse_error": False,
        },
        {
            "registry": "123456789012.dkr.ecr.us-east-1.amazonaws.com",
            "repository": "app/api",
            "image": "123456789012.dkr.ecr.us-east-1.amazonaws.com/app/api:1.2.3",
            "mutable": False,
            "location_type": "ECR",
            "result_status": "failed",
            "result_reasons": ["image tag/digest not found"],
            "parse_error": False,
        },
        {
            "registry": "123456789012.dkr.ecr.us-east-1.amazonaws.com",
            "repository": "app/worker",
            "image": "123456789012.dkr.ecr.us-east-1.amazonaws.com/app/worker:2.0.0",
            "mutable": False,
            "location_type": "ECR",
            "result_status": "passed",
            "result_reasons": ["image found"],
            "parse_error": False,
        },
    ]

    rows = module._summarize_by_registry(records)

    assert len(rows) == 2

    by_registry = {row["registry"]: row for row in rows}
    docker = by_registry["docker.io"]
    ecr = by_registry["123456789012.dkr.ecr.us-east-1.amazonaws.com"]

    assert docker["image_refs"] == 3
    assert docker["unique_repos"] == 2
    assert docker["mutable_refs"] == 2
    assert docker["passed_refs"] == 1
    assert docker["warned_refs"] == 2
    assert docker["failed_refs"] == 0
    assert docker["parse_error_refs"] == 0
    assert docker["top_reasons"][0] == "mutable tag 'latest' used"

    assert ecr["image_refs"] == 2
    assert ecr["passed_refs"] == 1
    assert ecr["warned_refs"] == 0
    assert ecr["failed_refs"] == 1
    assert ecr["top_reasons"][0] == "image tag/digest not found"


def test_registry_summary_sorted_by_risk_then_refs():
    module = _load_module()

    rows = module._summarize_by_registry(
        [
            {
                "registry": "ghcr.io",
                "repository": "org/app",
                "image": "ghcr.io/org/app:1.0",
                "mutable": False,
                "location_type": "External",
                "result_status": "warned",
                "result_reasons": ["non-ECR registry used"],
                "parse_error": False,
            },
            {
                "registry": "123456789012.dkr.ecr.us-east-1.amazonaws.com",
                "repository": "app/api",
                "image": "123456789012.dkr.ecr.us-east-1.amazonaws.com/app/api:1.2.3",
                "mutable": False,
                "location_type": "ECR",
                "result_status": "failed",
                "result_reasons": ["repository not found"],
                "parse_error": False,
            },
            {
                "registry": "quay.io",
                "repository": "org/tool",
                "image": "quay.io/org/tool:1.0",
                "mutable": False,
                "location_type": "External",
                "result_status": "passed",
                "result_reasons": ["allowed non-ECR registry"],
                "parse_error": False,
            },
        ]
    )

    assert rows[0]["registry"] == "123456789012.dkr.ecr.us-east-1.amazonaws.com"
    assert rows[1]["registry"] == "ghcr.io"
    assert rows[2]["registry"] == "quay.io"
