"""Unit tests for workload discovery robustness with partial workload objects.

Run with:
  python -m pytest .github/scripts/diagnostics/tests/test_workload_discovery_robustness.py -v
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
    module_name = f"ecr_image_tag_existence_sanity_workload_test_{os.getpid()}_{id(module_path)}"
    spec = importlib.util.spec_from_file_location(module_name, module_path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Could not load module spec from {module_path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class _DummyBase:
    ENVIRONMENT_NAME = "test-env"

    def __init__(self) -> None:
        self.logger = logging.getLogger("test-workload-discovery-robustness")

    def context_info(self) -> None:
        return None

    def has_environment_name(self) -> bool:
        return True


def test_partial_workload_objects_do_not_crash_run_checks(tmp_path: Path, monkeypatch):
    module = _load_module()

    monkeypatch.setenv("REGION_NAME", "us-east-1")
    monkeypatch.setattr(module, "_base", _DummyBase())
    monkeypatch.setattr(module, "logger", logging.getLogger("test-workload-discovery-robustness"))
    monkeypatch.setattr(module, "results", module.TestResult("ecr-image-tag-existence-sanity", "ECR Image Tag/Digest Existence"))
    monkeypatch.setattr(module, "JSON_OUTPUT", str(tmp_path / "summary.json"))
    monkeypatch.setattr(module, "TABLE_JSON_OUTPUT", tmp_path / "table.json")
    monkeypatch.setattr(module, "ACCEPT_EXTERNAL_HOSTED_IMAGES", False)

    workloads_payload = {
        "items": [
            {
                "kind": "Deployment",
                "metadata": {"name": "partial-no-spec", "namespace": "default"},
            },
            {
                "kind": "StatefulSet",
                "metadata": {"name": "valid", "namespace": "default"},
                "spec": {
                    "template": {
                        "spec": {
                            "containers": [{"name": "app", "image": "ghcr.io/org/app:1.0.0"}],
                            "initContainers": [],
                        }
                    }
                },
            },
        ]
    }

    def _kubectl_stub(*args):
        if args == ("get", "deploy,statefulset,daemonset", "-A", "-o", "json"):
            return workloads_payload
        if len(args) >= 2 and args[0] == "get" and args[1] == "serviceaccount":
            return {"metadata": {"name": "default"}, "imagePullSecrets": []}
        return {}

    monkeypatch.setattr(module, "_kubectl_json", _kubectl_stub)

    module.run_checks()
    payload = module.results.to_dict()

    # Non-ECR policy warning from the valid workload should be present,
    # and missing fields in partial workload must not crash execution.
    assert payload["overall_status"] == "WARNED"
    assert payload["return_code"] == 2
