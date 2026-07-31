"""Tests for output contract stability of ECR diagnostics JSON artifacts.

These tests verify that summary/table output payload schemas remain stable across
PASSED, WARNED, and FAILED run outcomes.

Run with:
  python -m pytest .github/scripts/diagnostics/tests/test_output_contract_stability.py -v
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
    module_name = f"ecr_image_tag_existence_sanity_contract_test_{os.getpid()}_{id(module_path)}"
    spec = importlib.util.spec_from_file_location(module_name, module_path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Could not load module spec from {module_path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class _DummyBase:
    ENVIRONMENT_NAME = "test-env"

    def __init__(self) -> None:
        self.logger = logging.getLogger("test-ecr-output-contract")

    def context_info(self) -> None:
        return None

    def has_environment_name(self) -> bool:
        return True


def _prepare_module_for_test(module, tmp_path: Path, monkeypatch):
    summary_path = tmp_path / "summary.json"
    table_path = tmp_path / "table.json"

    monkeypatch.setenv("REGION_NAME", "us-east-1")
    monkeypatch.setattr(module, "_base", _DummyBase())
    monkeypatch.setattr(module, "logger", logging.getLogger("test-ecr-output-contract"))
    monkeypatch.setattr(module, "results", module.TestResult("ecr-image-tag-existence-sanity", "ECR Image Tag/Digest Existence"))
    monkeypatch.setattr(module, "JSON_OUTPUT", str(summary_path))
    monkeypatch.setattr(module, "TABLE_JSON_OUTPUT", table_path)

    return summary_path, table_path


def _workloads_payload(image: str) -> dict:
    return {
        "items": [
            {
                "kind": "Deployment",
                "metadata": {"namespace": "default", "name": "app"},
                "spec": {
                    "template": {
                        "spec": {
                            "containers": [{"name": "app", "image": image}],
                            "initContainers": [],
                        }
                    }
                },
            }
        ]
    }


def _kubectl_stub_for_workloads(workloads_payload: dict):
    def _stub(*args):
        if args == ("get", "deploy,statefulset,daemonset", "-A", "-o", "json"):
            return workloads_payload
        if len(args) >= 2 and args[0] == "get" and args[1] == "serviceaccount":
            return {"metadata": {"name": "default"}, "imagePullSecrets": []}
        return {}

    return _stub


def _assert_summary_contract(payload: dict):
    required_keys = {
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
    missing = required_keys.difference(payload.keys())
    assert not missing, f"Missing summary keys: {sorted(missing)}"



def _assert_table_contract(payload: dict):
    required_keys = {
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
    missing = required_keys.difference(payload.keys())
    assert not missing, f"Missing table keys: {sorted(missing)}"



def _run_and_load_payloads(module, tmp_path: Path, monkeypatch):
    summary_path, table_path = _prepare_module_for_test(module, tmp_path, monkeypatch)
    module.run_checks()

    assert summary_path.exists(), "summary JSON output was not written"
    assert table_path.exists(), "table JSON output was not written"

    summary_payload = json.loads(summary_path.read_text(encoding="utf-8"))
    table_payload = json.loads(table_path.read_text(encoding="utf-8"))
    _assert_summary_contract(summary_payload)
    _assert_table_contract(table_payload)

    assert isinstance(summary_payload["checks"], list)
    assert isinstance(summary_payload["registry_compact_summary"], list)
    assert isinstance(table_payload["registry_compact_summary"], list)
    assert isinstance(table_payload["image_analysis_records"], list)

    return summary_payload, table_payload



def test_output_contract_stable_for_passed_run(tmp_path: Path, monkeypatch):
    module = _load_module()

    monkeypatch.setattr(module, "_kubectl_json", _kubectl_stub_for_workloads(_workloads_payload("123456789012.dkr.ecr.us-east-1.amazonaws.com/app/api:1.2.3")))
    monkeypatch.setattr(module, "_aws_ecr_describe_image", lambda *args, **kwargs: (True, "image found"))

    summary_payload, table_payload = _run_and_load_payloads(module, tmp_path, monkeypatch)

    assert summary_payload["overall_status"] == "PASSED"
    assert summary_payload["return_code"] == 0
    assert summary_payload["early_exit_reason"] is None
    assert summary_payload["image_references_checked"] == 1
    assert summary_payload["unique_ecr_references_checked"] == 1
    assert table_payload["image_references_checked"] == 1



def test_output_contract_stable_for_warned_run(tmp_path: Path, monkeypatch):
    module = _load_module()

    monkeypatch.setattr(module, "ACCEPT_EXTERNAL_HOSTED_IMAGES", False)
    monkeypatch.setattr(module, "_kubectl_json", _kubectl_stub_for_workloads(_workloads_payload("ghcr.io/org/app:1.0.0")))

    summary_payload, table_payload = _run_and_load_payloads(module, tmp_path, monkeypatch)

    assert summary_payload["overall_status"] == "WARNED"
    assert summary_payload["return_code"] == 2
    assert summary_payload["early_exit_reason"] is None
    assert summary_payload["image_references_checked"] == 1
    assert summary_payload["unique_ecr_references_checked"] == 0
    assert table_payload["image_references_checked"] == 1



def test_output_contract_stable_for_failed_run(tmp_path: Path, monkeypatch):
    module = _load_module()

    monkeypatch.setattr(module, "_kubectl_json", _kubectl_stub_for_workloads(_workloads_payload("123456789012.dkr.ecr.us-east-1.amazonaws.com/app/api:9.9.9")))
    monkeypatch.setattr(module, "_aws_ecr_describe_image", lambda *args, **kwargs: (False, "image tag/digest not found"))

    summary_payload, table_payload = _run_and_load_payloads(module, tmp_path, monkeypatch)

    assert summary_payload["overall_status"] == "FAILED"
    assert summary_payload["return_code"] == 1
    assert summary_payload["early_exit_reason"] is None
    assert summary_payload["image_references_checked"] == 1
    assert summary_payload["unique_ecr_references_checked"] == 1
    assert table_payload["image_references_checked"] == 1
