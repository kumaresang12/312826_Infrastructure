"""Unit tests for kubectl JSON parsing resilience.

These tests verify the diagnostics helper handles kubectl failures,
empty output, malformed JSON, and unexpected payload shapes gracefully.

Run with:
  python -m pytest .github/scripts/diagnostics/tests/test_kubectl_json_resilience.py -v
"""

from __future__ import annotations

from dataclasses import dataclass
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
    module_name = f"ecr_image_tag_existence_sanity_kubectl_resilience_test_{os.getpid()}_{id(module_path)}"
    spec = importlib.util.spec_from_file_location(module_name, module_path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Could not load module spec from {module_path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


@dataclass
class _ProcResult:
    returncode: int
    stdout: str = ""
    stderr: str = ""


class _DummyBase:
    ENVIRONMENT_NAME = "test-env"

    def __init__(self) -> None:
        self.logger = logging.getLogger("test-kubectl-json-resilience")

    def context_info(self) -> None:
        return None

    def has_environment_name(self) -> bool:
        return True


def _prepare_module_for_run(module, tmp_path: Path, monkeypatch):
    summary_path = tmp_path / "summary.json"
    table_path = tmp_path / "table.json"

    monkeypatch.setenv("REGION_NAME", "us-east-1")
    monkeypatch.setattr(module, "_base", _DummyBase())
    monkeypatch.setattr(module, "logger", logging.getLogger("test-kubectl-json-resilience"))
    monkeypatch.setattr(module, "results", module.TestResult("ecr-image-tag-existence-sanity", "ECR Image Tag/Digest Existence"))
    monkeypatch.setattr(module, "JSON_OUTPUT", str(summary_path))
    monkeypatch.setattr(module, "TABLE_JSON_OUTPUT", table_path)

    return summary_path, table_path


def test_kubectl_json_returns_empty_dict_on_kubectl_failure(monkeypatch):
    module = _load_module()

    monkeypatch.setattr(
        module._base.k8s,
        "kubectl",
        lambda *args, **kwargs: _ProcResult(returncode=1, stdout="{\"items\": []}", stderr="forbidden"),
    )

    payload = module._kubectl_json("get", "deploy", "-A", "-o", "json")
    assert payload == {}


def test_kubectl_json_returns_empty_dict_on_empty_stdout(monkeypatch):
    module = _load_module()

    monkeypatch.setattr(
        module._base.k8s,
        "kubectl",
        lambda *args, **kwargs: _ProcResult(returncode=0, stdout="   ", stderr=""),
    )

    payload = module._kubectl_json("get", "deploy", "-A", "-o", "json")
    assert payload == {}


def test_kubectl_json_returns_empty_dict_on_invalid_json(monkeypatch):
    module = _load_module()

    monkeypatch.setattr(
        module._base.k8s,
        "kubectl",
        lambda *args, **kwargs: _ProcResult(returncode=0, stdout="{not-json}", stderr=""),
    )

    payload = module._kubectl_json("get", "deploy", "-A", "-o", "json")
    assert payload == {}


def test_run_checks_handles_missing_items_payload_shape(tmp_path: Path, monkeypatch):
    module = _load_module()
    summary_path, table_path = _prepare_module_for_run(module, tmp_path, monkeypatch)

    # Simulate unexpected payload shape from kubectl helper.
    monkeypatch.setattr(module, "_kubectl_json", lambda *args: {})

    module.run_checks()

    summary_payload = json.loads(summary_path.read_text(encoding="utf-8"))
    table_payload = json.loads(table_path.read_text(encoding="utf-8"))

    assert summary_payload["overall_status"] == "FAILED"
    assert summary_payload["return_code"] == 1
    assert summary_payload["early_exit_reason"] == "no_workloads_after_filter"
    assert summary_payload["workloads_discovered_total"] == 0
    assert summary_payload["workloads_after_filter"] == 0

    assert table_payload["early_exit_reason"] == "no_workloads_after_filter"
    assert table_payload["workloads_discovered_total"] == 0
    assert table_payload["workloads_after_filter"] == 0
