"""Unit tests for policy flag behavior in ECR image diagnostics.

These tests validate runtime policy flags:
- FAIL_ON_NON_ECR_IMAGE
- ACCEPT_EXTERNAL_HOSTED_IMAGES
- FAIL_ON_MUTABLE_TAGS
- ALLOWED_EXTERNAL_REGISTRIES

Run with:
  python -m pytest .github/scripts/diagnostics/tests/test_policy_flag_behavior.py -v
"""

from __future__ import annotations

from functools import lru_cache
import importlib.util
import logging
import os
from pathlib import Path


@lru_cache(maxsize=1)
def _load_module():
    # Avoid file-handler creation in SanityBase during module import in tests.
    os.environ.setdefault("AWS_LAMBDA_FUNCTION_NAME", "pytest")

    module_path = Path(__file__).resolve().parents[1] / "ecr_image_tag_existence_sanity.py"
    module_name = f"ecr_image_tag_existence_sanity_policy_test_{os.getpid()}_{id(module_path)}"
    spec = importlib.util.spec_from_file_location(module_name, module_path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Could not load module spec from {module_path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class _DummyBase:
    ENVIRONMENT_NAME = "test-env"

    def __init__(self) -> None:
        self.logger = logging.getLogger("test-policy-flag-behavior")

    def context_info(self) -> None:
        return None

    def has_environment_name(self) -> bool:
        return True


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


def _prepare_module(module, tmp_path: Path, monkeypatch):
    monkeypatch.setenv("REGION_NAME", "us-east-1")
    monkeypatch.setattr(module, "_base", _DummyBase())
    monkeypatch.setattr(module, "logger", logging.getLogger("test-policy-flag-behavior"))
    monkeypatch.setattr(module, "results", module.TestResult("ecr-image-tag-existence-sanity", "ECR Image Tag/Digest Existence"))

    # Keep output side effects isolated to temporary files.
    monkeypatch.setattr(module, "JSON_OUTPUT", str(tmp_path / "summary.json"))
    monkeypatch.setattr(module, "TABLE_JSON_OUTPUT", tmp_path / "table.json")


def _run_and_get_result(module):
    module.run_checks()
    return module.results.to_dict()


def _details_contain(result_payload: dict, needle: str) -> bool:
    for check in result_payload.get("checks", []):
        details = str(check.get("details") or "")
        if needle in details:
            return True
    return False


def test_non_ecr_is_passed_when_external_hosted_images_accepted(tmp_path: Path, monkeypatch):
    module = _load_module()
    _prepare_module(module, tmp_path, monkeypatch)

    monkeypatch.setattr(module, "FAIL_ON_NON_ECR_IMAGE", False)
    monkeypatch.setattr(module, "ACCEPT_EXTERNAL_HOSTED_IMAGES", True)
    monkeypatch.setattr(module, "ALLOWED_EXTERNAL_REGISTRIES", set())
    monkeypatch.setattr(module, "_kubectl_json", _kubectl_stub_for_workloads(_workloads_payload("ghcr.io/org/app:1.0.0")))

    payload = _run_and_get_result(module)

    assert payload["overall_status"] == "PASSED"
    assert payload["return_code"] == 0
    assert _details_contain(payload, "is accepted by policy")


def test_non_ecr_is_failure_when_fail_flag_enabled(tmp_path: Path, monkeypatch):
    module = _load_module()
    _prepare_module(module, tmp_path, monkeypatch)

    monkeypatch.setattr(module, "FAIL_ON_NON_ECR_IMAGE", True)
    monkeypatch.setattr(module, "ACCEPT_EXTERNAL_HOSTED_IMAGES", False)
    monkeypatch.setattr(module, "ALLOWED_EXTERNAL_REGISTRIES", set())
    monkeypatch.setattr(module, "_kubectl_json", _kubectl_stub_for_workloads(_workloads_payload("ghcr.io/org/app:1.0.0")))

    payload = _run_and_get_result(module)

    assert payload["overall_status"] == "FAILED"
    assert payload["return_code"] == 1
    assert _details_contain(payload, "policy forbids it")


def test_latest_tag_is_warning_when_mutable_flag_disabled(tmp_path: Path, monkeypatch):
    module = _load_module()
    _prepare_module(module, tmp_path, monkeypatch)

    monkeypatch.setattr(module, "FAIL_ON_MUTABLE_TAGS", False)
    monkeypatch.setattr(module, "_kubectl_json", _kubectl_stub_for_workloads(_workloads_payload("123456789012.dkr.ecr.us-east-1.amazonaws.com/app/api:latest")))
    monkeypatch.setattr(module, "_aws_ecr_describe_image", lambda *args, **kwargs: (True, "image found"))

    payload = _run_and_get_result(module)

    assert payload["overall_status"] == "WARNED"
    assert payload["return_code"] == 2
    assert _details_contain(payload, "uses mutable tag 'latest'")


def test_latest_tag_is_failure_when_mutable_flag_enabled(tmp_path: Path, monkeypatch):
    module = _load_module()
    _prepare_module(module, tmp_path, monkeypatch)

    monkeypatch.setattr(module, "FAIL_ON_MUTABLE_TAGS", True)
    monkeypatch.setattr(module, "_kubectl_json", _kubectl_stub_for_workloads(_workloads_payload("123456789012.dkr.ecr.us-east-1.amazonaws.com/app/api:latest")))
    monkeypatch.setattr(module, "_aws_ecr_describe_image", lambda *args, **kwargs: (True, "image found"))

    payload = _run_and_get_result(module)

    assert payload["overall_status"] == "FAILED"
    assert payload["return_code"] == 1
    assert _details_contain(payload, "fail-on-mutable-tags")


def test_allowlisted_external_registry_uses_allowlist_message(tmp_path: Path, monkeypatch):
    module = _load_module()
    _prepare_module(module, tmp_path, monkeypatch)

    monkeypatch.setattr(module, "FAIL_ON_NON_ECR_IMAGE", True)
    monkeypatch.setattr(module, "ACCEPT_EXTERNAL_HOSTED_IMAGES", False)
    monkeypatch.setattr(module, "ALLOWED_EXTERNAL_REGISTRIES", {"ghcr.io"})
    monkeypatch.setattr(module, "_kubectl_json", _kubectl_stub_for_workloads(_workloads_payload("ghcr.io/org/app:1.0.0")))

    payload = _run_and_get_result(module)

    # Allowlist path is warning-oriented and should not fail the run by itself.
    assert payload["overall_status"] == "WARNED"
    assert payload["return_code"] == 2
    assert _details_contain(payload, "uses allowed external registry 'ghcr.io'")
