"""Unit tests for T6 inherited ServiceAccount imagePullSecrets checks.

Run with:
  python -m pytest .github/scripts/diagnostics/tests/test_t6_inherited_serviceaccount_secrets.py -v
"""

from __future__ import annotations

from functools import lru_cache
import importlib.util
import logging
import os
from pathlib import Path


@lru_cache(maxsize=1)
def _load_module():
    os.environ.setdefault("AWS_LAMBDA_FUNCTION_NAME", "pytest")

    module_path = Path(__file__).resolve().parents[1] / "ecr_image_tag_existence_sanity.py"
    module_name = f"ecr_image_tag_existence_sanity_t6_test_{os.getpid()}_{id(module_path)}"
    spec = importlib.util.spec_from_file_location(module_name, module_path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Could not load module spec from {module_path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class _DummyBase:
    ENVIRONMENT_NAME = "test-env"

    def __init__(self) -> None:
        self.logger = logging.getLogger("test-t6-inherited-secrets")

    def context_info(self) -> None:
        return None

    def has_environment_name(self) -> bool:
        return True


def _details_contain(payload: dict, needle: str) -> bool:
    for check in payload.get("checks", []):
        details = str(check.get("details") or "")
        if needle in details:
            return True
    return False


def test_t6_fails_when_serviceaccount_inherited_secret_is_missing(tmp_path: Path, monkeypatch):
    module = _load_module()

    monkeypatch.setenv("REGION_NAME", "us-east-1")
    monkeypatch.setattr(module, "_base", _DummyBase())
    monkeypatch.setattr(module, "logger", logging.getLogger("test-t6-inherited-secrets"))
    monkeypatch.setattr(module, "results", module.TestResult("ecr-image-tag-existence-sanity", "ECR Image Tag/Digest Existence"))
    monkeypatch.setattr(module, "JSON_OUTPUT", str(tmp_path / "summary.json"))
    monkeypatch.setattr(module, "TABLE_JSON_OUTPUT", tmp_path / "table.json")

    workloads_payload = {
        "items": [
            {
                "kind": "Deployment",
                "metadata": {"name": "app", "namespace": "default"},
                "spec": {
                    "template": {
                        "spec": {
                            "containers": [{"name": "app", "image": "123456789012.dkr.ecr.us-east-1.amazonaws.com/app/api:1.0.0"}],
                            "initContainers": [],
                            # No explicit imagePullSecrets => T6 path should run.
                            "serviceAccountName": "app-sa",
                        }
                    }
                },
            }
        ]
    }

    def _kubectl_stub(*args):
        if args == ("get", "deploy,statefulset,daemonset", "-A", "-o", "json"):
            return workloads_payload
        if args[:2] == ("get", "serviceaccount"):
            return {
                "metadata": {"name": "app-sa"},
                "imagePullSecrets": [{"name": "missing-inherited-secret"}],
            }
        if args[:2] == ("get", "secret"):
            return {}
        return {}

    monkeypatch.setattr(module, "_kubectl_json", _kubectl_stub)
    monkeypatch.setattr(module, "_aws_ecr_describe_image", lambda *args, **kwargs: (True, "image found"))

    module.run_checks()
    payload = module.results.to_dict()

    assert payload["overall_status"] == "FAILED"
    assert payload["return_code"] == 1
    assert _details_contain(payload, "imagePullSecret 'missing-inherited-secret' not found")
