"""Focused tests for early-exit behavior in ecr_image_tag_existence_sanity.

Run with:
  python -m pytest .github/scripts/diagnostics/tests/test_ecr_image_tag_existence_sanity.py -v
"""

from __future__ import annotations

from functools import lru_cache
import importlib.util
import json
import logging
import os
from pathlib import Path


@lru_cache(maxsize=1)
def _load_module():
    # Avoid file-handler creation in SanityBase during module import in tests.
    os.environ.setdefault("AWS_LAMBDA_FUNCTION_NAME", "pytest")

    module_path = Path(__file__).resolve().parents[1] / "ecr_image_tag_existence_sanity.py"
    module_name = f"ecr_image_tag_existence_sanity_test_{os.getpid()}_{id(module_path)}"
    spec = importlib.util.spec_from_file_location(module_name, module_path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Could not load module spec from {module_path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class _DummyBase:
    ENVIRONMENT_NAME = "test-env"

    def __init__(self) -> None:
        self.logger = logging.getLogger("test-ecr-image-tag-existence-sanity")

    def context_info(self) -> None:
        return None

    def has_environment_name(self) -> bool:
        return True


def _prepare_module_for_test(module, tmp_path: Path, monkeypatch):
    summary_path = tmp_path / "summary.json"
    table_path = tmp_path / "table.json"

    monkeypatch.setenv("REGION_NAME", "us-east-1")
    monkeypatch.setattr(module, "_base", _DummyBase())
    monkeypatch.setattr(module, "logger", logging.getLogger("test-ecr-image-tag-existence-sanity"))
    monkeypatch.setattr(module, "results", module.TestResult("ecr-image-tag-existence-sanity", "ECR Image Tag/Digest Existence"))
    monkeypatch.setattr(module, "JSON_OUTPUT", str(summary_path))
    monkeypatch.setattr(module, "TABLE_JSON_OUTPUT", table_path)

    return summary_path, table_path


def _assert_common_summary_keys(payload: dict):
    expected = {
        "component_name",
        "component_name_friendly",
        "overall_status",
        "return_code",
        "checks",
        "env",
        "include_namespaces",
        "exclude_namespaces",
        "fail_on_non_ecr_image",
        "accept_external_hosted_images",
        "fail_on_mutable_tags",
        "allowed_external_registries",
        "ecr_region",
        "workloads_discovered_total",
        "workloads_after_filter",
        "image_references_checked",
        "unique_ecr_references_checked",
        "image_pull_secret_references_checked",
        "inherited_image_pull_secret_references_checked",
        "early_exit_reason",
        "registry_compact_summary",
    }
    missing = expected.difference(payload.keys())
    assert not missing, f"Missing summary keys: {sorted(missing)}"


def _assert_common_table_keys(payload: dict):
    expected = {
        "component",
        "env",
        "ecr_region",
        "workloads_discovered_total",
        "workloads_after_filter",
        "image_references_checked",
        "unique_ecr_references_checked",
        "image_pull_secret_references_checked",
        "inherited_image_pull_secret_references_checked",
        "early_exit_reason",
        "registry_compact_summary",
        "image_analysis_records",
    }
    missing = expected.difference(payload.keys())
    assert not missing, f"Missing table keys: {sorted(missing)}"


def test_writes_outputs_when_no_workloads_after_filter(tmp_path: Path, monkeypatch):
    module = _load_module()
    summary_path, table_path = _prepare_module_for_test(module, tmp_path, monkeypatch)

    monkeypatch.setattr(module, "_kubectl_json", lambda *args: {"items": []})

    module.run_checks()

    assert summary_path.exists()
    assert table_path.exists()

    summary_payload = json.loads(summary_path.read_text(encoding="utf-8"))
    table_payload = json.loads(table_path.read_text(encoding="utf-8"))

    _assert_common_summary_keys(summary_payload)
    _assert_common_table_keys(table_payload)

    assert summary_payload["early_exit_reason"] == "no_workloads_after_filter"
    assert summary_payload["workloads_discovered_total"] == 0
    assert summary_payload["workloads_after_filter"] == 0
    assert summary_payload["image_references_checked"] == 0
    assert summary_payload["unique_ecr_references_checked"] == 0
    assert summary_payload["registry_compact_summary"] == []

    assert table_payload["early_exit_reason"] == "no_workloads_after_filter"
    assert table_payload["workloads_discovered_total"] == 0
    assert table_payload["workloads_after_filter"] == 0
    assert table_payload["image_references_checked"] == 0
    assert table_payload["unique_ecr_references_checked"] == 0
    assert table_payload["registry_compact_summary"] == []
    assert table_payload["image_analysis_records"] == []


def test_writes_outputs_when_no_image_references(tmp_path: Path, monkeypatch):
    module = _load_module()
    summary_path, table_path = _prepare_module_for_test(module, tmp_path, monkeypatch)

    workloads_payload = {
        "items": [
            {
                "kind": "Deployment",
                "metadata": {"namespace": "default", "name": "app"},
                "spec": {"template": {"spec": {"containers": [], "initContainers": []}}},
            }
        ]
    }
    monkeypatch.setattr(module, "_kubectl_json", lambda *args: workloads_payload)

    module.run_checks()

    assert summary_path.exists()
    assert table_path.exists()

    summary_payload = json.loads(summary_path.read_text(encoding="utf-8"))
    table_payload = json.loads(table_path.read_text(encoding="utf-8"))

    _assert_common_summary_keys(summary_payload)
    _assert_common_table_keys(table_payload)

    assert summary_payload["early_exit_reason"] == "no_image_references"
    assert summary_payload["workloads_discovered_total"] == 1
    assert summary_payload["workloads_after_filter"] == 1
    assert summary_payload["image_references_checked"] == 0
    assert summary_payload["unique_ecr_references_checked"] == 0
    assert summary_payload["registry_compact_summary"] == []

    assert table_payload["early_exit_reason"] == "no_image_references"
    assert table_payload["workloads_discovered_total"] == 1
    assert table_payload["workloads_after_filter"] == 1
    assert table_payload["image_references_checked"] == 0
    assert table_payload["unique_ecr_references_checked"] == 0
    assert table_payload["registry_compact_summary"] == []
    assert table_payload["image_analysis_records"] == []
