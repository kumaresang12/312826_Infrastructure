"""Kubernetes prerequisite checks for MinIO.

Validates the shared MinIO Kubernetes prerequisites before the runtime sanity
flow starts in GitHub Actions.

Checks performed:
  - required environment variables are present
  - namespace exists
  - MinIO API service exists, exposes port 9000, and has endpoints
  - MinIO Console service exists, exposes port 9001, and has endpoints
"""

# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import os
import subprocess
from typing import Final

# Local imports (resolved via sys.path above)
from utilities.k8s_prerequisite_checks import KubernetesPrerequisiteChecks  # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# Environment-driven configuration
MINIO_NAMESPACE: Final[str] = os.getenv("MINIO_NAMESPACE", "minio")
MINIO_SERVICE_NAME: Final[str] = os.getenv("MINIO_SERVICE_NAME", "minio")
MINIO_SERVICE_PORT: Final[str] = os.getenv("MINIO_SERVICE_PORT", "9000")
MINIO_CONSOLE_SERVICE_NAME: Final[str] = os.getenv("MINIO_CONSOLE_SERVICE_NAME", "minio-console")
MINIO_CONSOLE_SERVICE_PORT: Final[str] = os.getenv("MINIO_CONSOLE_SERVICE_PORT", "9001")

COMPONENT_NAME: Final[str] = "minio"
ENDPOINT: Final[str] = f"k8s://{MINIO_NAMESPACE}/{MINIO_SERVICE_NAME}"

_base = KubernetesPrerequisiteChecks(
    component_name=COMPONENT_NAME,
    endpoint=ENDPOINT,
    full_log_pattern="%s_k8s_prerequisites",
)

logger = _base.logger
results = _base.results


def _skip_steps(step_names: list[str], reason: str) -> None:
    """Mark a list of steps as skipped with the same reason."""
    for step_name in step_names:
        results.add_skipped(step_name, reason)


def _check_service_exists(step_name: str, namespace: str, service_name: str) -> bool:
    """Verify that a Kubernetes service exists."""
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
            results.add_passed(step_name, service_ref)
            return True

        note = (result.stderr or result.stdout or "service not found").strip()
        results.add_failed(step_name, note)
        _base.dump_diagnostics(namespace, service_name)
        return False

    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(step_name, f"{type(exc).__name__}: {exc}")
        _base.dump_diagnostics(namespace, service_name)
        return False


def _check_service_port(step_name: str, namespace: str, service_name: str, expected_port: str) -> bool:
    """Verify that a service exposes the expected port."""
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
            results.add_failed(step_name, note)
            _base.dump_diagnostics(namespace, service_name)
            return False

        ports = [item.strip() for item in (result.stdout or "").splitlines() if item.strip()]
        if expected_port in ports:
            results.add_passed(step_name, f"expected port {expected_port} found")
            return True

        results.add_failed(
            step_name,
            f"expected port {expected_port} not found; actual ports: {', '.join(ports) or '(none)'}",
        )
        _base.dump_diagnostics(namespace, service_name)
        return False

    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(step_name, f"{type(exc).__name__}: {exc}")
        _base.dump_diagnostics(namespace, service_name)
        return False


def _check_service_endpoints(step_name: str, namespace: str, service_name: str) -> bool:
    """Verify that a service has at least one backing endpoint."""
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
            results.add_failed(step_name, note)
            _base.dump_diagnostics(namespace, service_name)
            return False

        endpoints = [item.strip() for item in (result.stdout or "").splitlines() if item.strip()]
        if endpoints:
            results.add_passed(step_name, f"endpoint count={len(endpoints)}")
            return True

        results.add_failed(step_name, "service has no endpoint addresses")
        _base.dump_diagnostics(namespace, service_name)
        return False

    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(step_name, f"{type(exc).__name__}: {exc}")
        _base.dump_diagnostics(namespace, service_name)
        return False


def _run_named_service_checks(
    *,
    service_label: str,
    namespace: str,
    service_name: str,
    service_port: str,
) -> bool:
    """Run service/port/endpoints checks for one MinIO service."""
    step_service = f"{service_label} Service Check"
    step_port = f"{service_label} Service Port Check"
    step_endpoints = f"{service_label} Endpoints Check"

    if not _check_service_exists(step_service, namespace, service_name):
        _skip_steps(
            [step_port, step_endpoints],
            f"Skipped because prerequisite step '{step_service}' failed",
        )
        return False

    if not _check_service_port(step_port, namespace, service_name, service_port):
        _skip_steps(
            [step_endpoints],
            f"Skipped because prerequisite step '{step_port}' failed",
        )
        return False

    return _check_service_endpoints(step_endpoints, namespace, service_name)


def minio_k8s_prerequisites_main() -> None:
    """Run MinIO Kubernetes prerequisite checks."""
    _base.context_info()

    env_values = {
        "MINIO_NAMESPACE": MINIO_NAMESPACE,
        "MINIO_SERVICE_NAME": MINIO_SERVICE_NAME,
        "MINIO_SERVICE_PORT": MINIO_SERVICE_PORT,
        "MINIO_CONSOLE_SERVICE_NAME": MINIO_CONSOLE_SERVICE_NAME,
        "MINIO_CONSOLE_SERVICE_PORT": MINIO_CONSOLE_SERVICE_PORT,
    }

    if not _base.check_required_env_vars(env_values):
        _skip_steps(
            [
                "Namespace Check",
                "API Service Check",
                "API Service Port Check",
                "API Endpoints Check",
                "Console Service Check",
                "Console Service Port Check",
                "Console Endpoints Check",
            ],
            "Skipped because prerequisite step 'Prerequisites' failed",
        )
        results.print_results()
        return

    if not _base.check_namespace_exists(MINIO_NAMESPACE):
        _skip_steps(
            [
                "API Service Check",
                "API Service Port Check",
                "API Endpoints Check",
                "Console Service Check",
                "Console Service Port Check",
                "Console Endpoints Check",
            ],
            "Skipped because prerequisite step 'Namespace Check' failed",
        )
        results.print_results()
        return

    api_ok = _run_named_service_checks(
        service_label="API",
        namespace=MINIO_NAMESPACE,
        service_name=MINIO_SERVICE_NAME,
        service_port=MINIO_SERVICE_PORT,
    )

    if not api_ok:
        _skip_steps(
            [
                "Console Service Check",
                "Console Service Port Check",
                "Console Endpoints Check",
            ],
            "Skipped because API service prerequisites failed",
        )
        results.print_results()
        return

    _run_named_service_checks(
        service_label="Console",
        namespace=MINIO_NAMESPACE,
        service_name=MINIO_CONSOLE_SERVICE_NAME,
        service_port=MINIO_CONSOLE_SERVICE_PORT,
    )

    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(minio_k8s_prerequisites_main))