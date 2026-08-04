"""Unit tests for namespace selection logic.

Run with:
  python -m pytest .github/scripts/diagnostics/tests/test_namespace_selection_logic.py -v
"""

from __future__ import annotations

from functools import lru_cache
import importlib.util
import os
from pathlib import Path


@lru_cache(maxsize=1)
def _load_module():
    os.environ.setdefault("AWS_LAMBDA_FUNCTION_NAME", "pytest")

    module_path = Path(__file__).resolve().parents[1] / "ecr_image_tag_existence_sanity.py"
    module_name = f"ecr_image_tag_existence_sanity_namespace_test_{os.getpid()}_{id(module_path)}"
    spec = importlib.util.spec_from_file_location(module_name, module_path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Could not load module spec from {module_path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def test_namespace_selected_when_not_excluded(monkeypatch):
    module = _load_module()

    monkeypatch.setattr(module, "INCLUDE_NAMESPACES", set())
    monkeypatch.setattr(module, "EXCLUDE_NAMESPACES", {"kube-system"})

    assert module._namespace_selected("default") is True


def test_namespace_rejected_when_not_in_include_set(monkeypatch):
    module = _load_module()

    monkeypatch.setattr(module, "INCLUDE_NAMESPACES", {"app"})
    monkeypatch.setattr(module, "EXCLUDE_NAMESPACES", set())

    assert module._namespace_selected("default") is False


def test_exclude_takes_precedence_over_include(monkeypatch):
    module = _load_module()

    monkeypatch.setattr(module, "INCLUDE_NAMESPACES", {"app"})
    monkeypatch.setattr(module, "EXCLUDE_NAMESPACES", {"app"})

    assert module._namespace_selected("app") is False
