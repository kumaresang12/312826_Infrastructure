"""Aurora Kubernetes prerequisites check.

Validates only Kubernetes-level readiness for the Aurora flow in
'All AWS Check Availability Workflow'.

Scope:
1. Required environment variables are present
2. Target namespace exists
3. At least one Ready node exists
4. Required RBAC permissions for tunnel workflow are available
5. No conflicting tunnel pod name already exists

This script intentionally does NOT fetch AWS/SSM values and does NOT run
database connectivity checks. Those remain in the existing Aurora flow.
"""

# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import os                                       # noqa: E402  # pylint: disable=wrong-import-position
import subprocess                               # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                        # noqa: E402  # pylint: disable=wrong-import-position

# Local imports
from utilities.k8s_prerequisite_checks import KubernetesPrerequisiteChecks  # noqa: E402  # pylint: disable=wrong-import-position disable=import-error


ENVIRONMENT_NAME: Final[str] = os.getenv("ENVIRONMENT_NAME", "")
REGION_NAME: Final[str] = os.getenv("REGION_NAME", "")

AURORA_TUNNEL_NAMESPACE: Final[str] = os.getenv("AURORA_TUNNEL_NAMESPACE", "default")
AURORA_TUNNEL_POD_NAME: Final[str] = os.getenv("AURORA_TUNNEL_POD_NAME", "pg-tunnel")

COMPONENT_NAME: Final[str] = "aurora"

_prereq = KubernetesPrerequisiteChecks(
    COMPONENT_NAME,
    f"{AURORA_TUNNEL_POD_NAME}.{AURORA_TUNNEL_NAMESPACE}.svc:5432",
    full_log_pattern="%s_k8s_prerequisites",
)

logger = _prereq.logger
results = _prereq.results


def check_required_env_vars() -> bool:
    """Validate required env vars for Kubernetes-level Aurora checks."""
    return _prereq.check_required_env_vars(
        {
            "ENVIRONMENT_NAME": ENVIRONMENT_NAME,
            "REGION_NAME": REGION_NAME,
            "AURORA_TUNNEL_NAMESPACE": AURORA_TUNNEL_NAMESPACE,
            "AURORA_TUNNEL_POD_NAME": AURORA_TUNNEL_POD_NAME,
        }
    )


def check_ready_nodes() -> bool:
    """Ensure at least one node in the cluster is Ready."""
    function_name: Final[str] = "Node Readiness"
    logger.info("===> Checking cluster has Ready nodes <===")

    try:
        result = _prereq.k8s.kubectl(
            "get",
            "nodes",
            "-o",
            r"jsonpath={range .items[*]}{.metadata.name}{'|'}{range .status.conditions[?(@.type=='Ready')]}{.status}{end}{'\n'}{end}",
            timeout=_prereq.timeout_seconds,
            check=False,
        )

        if result.returncode != 0:
            note = (result.stderr or result.stdout or "failed to read cluster nodes").strip()
            results.add_failed(function_name, note)
            return False

        ready_nodes = [
            line.split("|", 1)[0]
            for line in (result.stdout or "").splitlines()
            if "|True" in line
        ]

        if not ready_nodes:
            results.add_failed(function_name, "no Ready nodes found")
            return False

        results.add_passed(function_name, f"ready_nodes={len(ready_nodes)}")
        return True

    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        return False


def check_rbac_permissions() -> bool:
    """Validate required RBAC for tunnel pod + port-forward operations."""
    function_name: Final[str] = "RBAC Check"
    logger.info("===> Checking required RBAC permissions in namespace '%s' <===", AURORA_TUNNEL_NAMESPACE)

    required_permissions = [
        ("create", "pods"),
        ("get", "pods"),
        ("watch", "pods"),
        ("delete", "pods"),
        ("create", "pods/portforward"),
    ]
    missing: list[str] = []

    for verb, resource in required_permissions:
        result = _prereq.k8s.kubectl(
            "auth",
            "can-i",
            verb,
            resource,
            "-n",
            AURORA_TUNNEL_NAMESPACE,
            timeout=_prereq.timeout_seconds,
            check=False,
        )

        answer = (result.stdout or "").strip().lower()
        if answer != "yes":
            missing.append(f"{verb} {resource}")

    if missing:
        results.add_failed(
            function_name,
            f"insufficient permissions: {', '.join(missing)}",
        )
        return False

    results.add_passed(function_name, "pod and port-forward permissions verified")
    return True


def check_tunnel_pod_conflict() -> bool:
    """Fail early when a conflicting tunnel pod with the same name already exists."""
    function_name: Final[str] = "Tunnel Pod Conflict Check"
    logger.info(
        "===> Checking if tunnel pod '%s' already exists in namespace '%s' <===",
        AURORA_TUNNEL_POD_NAME,
        AURORA_TUNNEL_NAMESPACE,
    )

    try:
        result = _prereq.k8s.kubectl(
            "get",
            "pod",
            AURORA_TUNNEL_POD_NAME,
            "-n",
            AURORA_TUNNEL_NAMESPACE,
            "-o",
            "jsonpath={.status.phase}",
            timeout=_prereq.timeout_seconds,
            check=False,
        )

        if result.returncode == 0:
            phase = (result.stdout or "").strip() or "Unknown"
            results.add_failed(
                function_name,
                f"pod '{AURORA_TUNNEL_POD_NAME}' already exists (phase={phase}); cleanup or use unique name",
            )
            return False

        stdout_text = (result.stdout or "")
        stderr_text = (result.stderr or "")
        combined_lower = f"{stdout_text} {stderr_text}".lower()

        if "not found" in combined_lower or "notfound" in combined_lower:
            results.add_passed(function_name, "no existing tunnel pod")
            return True

        results.add_failed(
            function_name,
            "kubectl get pod error "
            f"(returncode={result.returncode}): "
            f"stdout='{stdout_text.strip()}', stderr='{stderr_text.strip()}'",
        )
        return False

    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        return False


def aurora_k8s_prerequisites_main() -> None:
    """Run Aurora Kubernetes prerequisite checks."""
    _prereq.context_info()

    steps = [
        ("Prerequisites", check_required_env_vars),
        ("Namespace Check", lambda: _prereq.check_namespace_exists(AURORA_TUNNEL_NAMESPACE)),
        ("Node Readiness", check_ready_nodes),
        ("RBAC Check", check_rbac_permissions),
        ("Tunnel Pod Conflict Check", check_tunnel_pod_conflict),
    ]

    for index, (step_name, step_fn) in enumerate(steps):
        if not step_fn():
            for skip_name, _ in steps[index + 1:]:
                results.add_skipped(skip_name, f"Skipped because prerequisite step '{step_name}' failed")
            break

    results.print_results()


if __name__ == "__main__":
    sys.exit(_prereq.execute(aurora_k8s_prerequisites_main))