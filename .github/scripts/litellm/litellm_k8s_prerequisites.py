"""LiteLLM Kubernetes prerequisite checks.

Reusable Kubernetes-backed prerequisite validation for the LiteLLM flow in the
'All AWS Check Availability Workflow'.

Checks:
  - required environment variables are present
  - namespace exists
  - service 'litellm' exists, exposes port 4000, and has endpoints
  - service 'litellm-postgresql' exists, exposes port 5432, and has endpoints
"""

from __future__ import annotations

import os
import sys
import subprocess
from pathlib import Path
from typing import Final

# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from utilities.k8s_prerequisite_checks import KubernetesPrerequisiteChecks  # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.k8s_prerequisite_checks import ServiceCheckConfig            # noqa: E402  # pylint: disable=wrong-import-position disable=import-error


# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
COMPONENT_NAME: Final[str] = "litellm"

LITELLM_NAMESPACE: Final[str] = os.getenv("LITELLM_NAMESPACE", "litellm")
LITELLM_SERVICE_NAME: Final[str] = os.getenv("LITELLM_SERVICE_NAME", "litellm")
LITELLM_SERVICE_PORT: Final[str] = os.getenv("LITELLM_SERVICE_PORT", "4000")

LITELLM_DB_SERVICE_NAME: Final[str] = os.getenv("LITELLM_DB_SERVICE_NAME", "litellm-postgresql")
LITELLM_DB_SERVICE_PORT: Final[str] = os.getenv("LITELLM_DB_SERVICE_PORT", "5432")

PRIMARY_ENDPOINT: Final[str] = (
    f"http://{LITELLM_SERVICE_NAME}.{LITELLM_NAMESPACE}.svc.cluster.local:{LITELLM_SERVICE_PORT}"
)

_base = KubernetesPrerequisiteChecks(COMPONENT_NAME, PRIMARY_ENDPOINT)
logger = _base.logger
results = _base.results


def _run_named_service_prerequisites(config: ServiceCheckConfig, service_label: str) -> bool:
    """Run prerequisite checks for one named Kubernetes service.

    This wraps the shared helper behavior, but uses service-specific result names
    so that LiteLLM can validate both the proxy service and PostgreSQL service
    in one script without overwriting step labels.
    """
    service_name = config.service_name
    namespace = config.namespace
    service_port = config.service_port

    steps: list[tuple[str, callable]] = [
        (
            f"Service Check [{service_label}]",
            lambda: _check_service_exists(namespace, service_name, service_label),
        ),
        (
            f"Service Port Check [{service_label}]",
            lambda: _check_service_port(namespace, service_name, service_port, service_label),
        ),
        (
            f"Endpoints Check [{service_label}]",
            lambda: _check_service_endpoints(namespace, service_name, service_label),
        ),
    ]

    for index, (step_name, step_fn) in enumerate(steps):
        if not step_fn():
            for skip_name, _ in steps[index + 1:]:
                results.add_skipped(skip_name, f"Skipped because prerequisite step '{step_name}' failed")
            return False

    return True


def _check_service_exists(namespace: str, service_name: str, service_label: str) -> bool:
    function_name = f"Service Check [{service_label}]"
    logger.info(
        "===> Checking if service '%s' exists in namespace '%s' <===",
        service_name,
        namespace,
    )

    try:
        result = _base.k8s.kubectl(
            "get",
            "svc",
            service_name,
            "-n",
            namespace,
            "-o",
            "name",
            timeout=_base.timeout_seconds,
            check=False,
        )

        service_ref = (result.stdout or "").strip()
        if result.returncode == 0 and service_ref:
            results.add_passed(function_name, service_ref)
            return True

        note = (result.stderr or result.stdout or "service not found").strip()
        results.add_failed(function_name, note)
        _base.dump_diagnostics(namespace, service_name)
        return False

    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        _base.dump_diagnostics(namespace, service_name)
        return False


def _check_service_port(namespace: str, service_name: str, expected_port: str, service_label: str) -> bool:
    function_name = f"Service Port Check [{service_label}]"
    logger.info(
        "===> Checking if service '%s' exposes port '%s' <===",
        service_name,
        expected_port,
    )

    try:
        result = _base.k8s.kubectl(
            "get",
            "svc",
            service_name,
            "-n",
            namespace,
            "-o",
            r"jsonpath={range .spec.ports[*]}{.port}{'\n'}{end}",
            timeout=_base.timeout_seconds,
            check=False,
        )

        if result.returncode != 0:
            note = (result.stderr or result.stdout or "failed to read service ports").strip()
            results.add_failed(function_name, note)
            _base.dump_diagnostics(namespace, service_name)
            return False

        ports = [item.strip() for item in (result.stdout or "").splitlines() if item.strip()]
        if expected_port in ports:
            results.add_passed(function_name, f"expected port {expected_port} found")
            return True

        results.add_failed(
            function_name,
            f"expected port {expected_port} not found; actual ports: {', '.join(ports) or '(none)'}",
        )
        _base.dump_diagnostics(namespace, service_name)
        return False

    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        _base.dump_diagnostics(namespace, service_name)
        return False


def _check_service_endpoints(namespace: str, service_name: str, service_label: str) -> bool:
    function_name = f"Endpoints Check [{service_label}]"
    logger.info("===> Checking if service '%s' has backing endpoints <===", service_name)

    try:
        result = _base.k8s.kubectl(
            "get",
            "endpoints",
            service_name,
            "-n",
            namespace,
            "-o",
            r"jsonpath={range .subsets[*].addresses[*]}{.ip}{'\n'}{end}",
            timeout=_base.timeout_seconds,
            check=False,
        )

        if result.returncode != 0:
            note = (result.stderr or result.stdout or "failed to read service endpoints").strip()
            results.add_failed(function_name, note)
            _base.dump_diagnostics(namespace, service_name)
            return False

        endpoints = [item.strip() for item in (result.stdout or "").splitlines() if item.strip()]
        if endpoints:
            results.add_passed(function_name, f"endpoint count={len(endpoints)}")
            return True

        results.add_failed(function_name, "service has no endpoint addresses")
        _base.dump_diagnostics(namespace, service_name)
        return False

    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        _base.dump_diagnostics(namespace, service_name)
        return False


def litellm_k8s_prerequisites_main() -> None:
    """Run LiteLLM Kubernetes prerequisite checks."""
    _base.context_info()

    env_values = {
        "REGION_NAME": os.getenv("REGION_NAME", ""),
        "ENVIRONMENT_NAME": os.getenv("ENVIRONMENT_NAME", ""),
        "LITELLM_NAMESPACE": LITELLM_NAMESPACE,
        "LITELLM_SERVICE_NAME": LITELLM_SERVICE_NAME,
        "LITELLM_SERVICE_PORT": LITELLM_SERVICE_PORT,
        "LITELLM_DB_SERVICE_NAME": LITELLM_DB_SERVICE_NAME,
        "LITELLM_DB_SERVICE_PORT": LITELLM_DB_SERVICE_PORT,
    }

    if not _base.check_required_env_vars(env_values):
        results.add_skipped("Namespace Check", "Skipped because prerequisite step 'Prerequisites' failed")
        results.add_skipped(
            f"Service Check [{LITELLM_SERVICE_NAME}]",
            "Skipped because prerequisite step 'Prerequisites' failed",
        )
        results.add_skipped(
            f"Service Port Check [{LITELLM_SERVICE_NAME}]",
            "Skipped because prerequisite step 'Prerequisites' failed",
        )
        results.add_skipped(
            f"Endpoints Check [{LITELLM_SERVICE_NAME}]",
            "Skipped because prerequisite step 'Prerequisites' failed",
        )
        results.add_skipped(
            f"Service Check [{LITELLM_DB_SERVICE_NAME}]",
            "Skipped because prerequisite step 'Prerequisites' failed",
        )
        results.add_skipped(
            f"Service Port Check [{LITELLM_DB_SERVICE_NAME}]",
            "Skipped because prerequisite step 'Prerequisites' failed",
        )
        results.add_skipped(
            f"Endpoints Check [{LITELLM_DB_SERVICE_NAME}]",
            "Skipped because prerequisite step 'Prerequisites' failed",
        )
        results.print_results()
        return

    if not _base.check_namespace_exists(LITELLM_NAMESPACE):
        results.add_skipped(
            f"Service Check [{LITELLM_SERVICE_NAME}]",
            "Skipped because prerequisite step 'Namespace Check' failed",
        )
        results.add_skipped(
            f"Service Port Check [{LITELLM_SERVICE_NAME}]",
            "Skipped because prerequisite step 'Namespace Check' failed",
        )
        results.add_skipped(
            f"Endpoints Check [{LITELLM_SERVICE_NAME}]",
            "Skipped because prerequisite step 'Namespace Check' failed",
        )
        results.add_skipped(
            f"Service Check [{LITELLM_DB_SERVICE_NAME}]",
            "Skipped because prerequisite step 'Namespace Check' failed",
        )
        results.add_skipped(
            f"Service Port Check [{LITELLM_DB_SERVICE_NAME}]",
            "Skipped because prerequisite step 'Namespace Check' failed",
        )
        results.add_skipped(
            f"Endpoints Check [{LITELLM_DB_SERVICE_NAME}]",
            "Skipped because prerequisite step 'Namespace Check' failed",
        )
        results.print_results()
        return

    proxy_config = ServiceCheckConfig(
        namespace=LITELLM_NAMESPACE,
        service_name=LITELLM_SERVICE_NAME,
        service_port=LITELLM_SERVICE_PORT,
    )
    db_config = ServiceCheckConfig(
        namespace=LITELLM_NAMESPACE,
        service_name=LITELLM_DB_SERVICE_NAME,
        service_port=LITELLM_DB_SERVICE_PORT,
    )

    _run_named_service_prerequisites(proxy_config, LITELLM_SERVICE_NAME)
    _run_named_service_prerequisites(db_config, LITELLM_DB_SERVICE_NAME)

    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(litellm_k8s_prerequisites_main))