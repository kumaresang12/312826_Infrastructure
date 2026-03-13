"""Reusable low-level Kubernetes command helpers.

This module is intentionally generic and can later be reused by Kafka, OPA,
Milvus and other technical availability checks.
"""

from __future__ import annotations

import subprocess
from typing import Any, Final

KUBECTL_DEFAULT_TIMEOUT: Final[int] = 60
KUBECTL_TIMEOUT_SHORT: Final[int] = 30

class KubernetesCommandHelpers:
    """Wrapper around kubectl / kubectl exec operations with structured logging."""

    def __init__(self, logger) -> None:
        """Initialize the helper with a logger instance."""
        self.logger = logger

    def run(
        self,
        cmd: list[str],
        *,
        timeout: int = KUBECTL_DEFAULT_TIMEOUT,
        capture: bool = True,
        check: bool = True
    ) -> subprocess.CompletedProcess[str]:
        """This is a thin wrapper around subprocess.run to centralize logging and error handling for all command executions in this module."""
        self.logger.debug("Running command: %s", " ".join(cmd))
        return subprocess.run(  # noqa: S603
            cmd,
            capture_output=capture,
            text=True,
            timeout=timeout,
            check=check,
        )

    def kubectl(
        self,
        *args: str,
        timeout: int = KUBECTL_DEFAULT_TIMEOUT,
        check: bool = True
    ) -> subprocess.CompletedProcess[str]:
        """Run a kubectl command with the given arguments."""
        return self.run(["kubectl", *args], timeout=timeout, check=check)

    def exec_in_pod(
        self,
        *,
        namespace: str,
        pod: str,
        command: str,
        container: str | None = None,
        shell: str = "bash",
        timeout: int = KUBECTL_DEFAULT_TIMEOUT,
        check: bool = True,
    ) -> subprocess.CompletedProcess[str]:
        """Execute a command inside a Kubernetes pod using kubectl exec."""
        kubectl_cmd = ["kubectl", "exec", "-n", namespace]
        if container:
            kubectl_cmd.extend(["-c", container])
        kubectl_cmd.extend([pod, "--", shell, "-lc", command])
        return self.run(kubectl_cmd, timeout=timeout, check=check)

    def namespace_exists(self, namespace: str) -> bool:
        """Check if a Kubernetes namespace exists."""
        result = self.kubectl("get", "ns", namespace, timeout=KUBECTL_TIMEOUT_SHORT, check=False)
        return result.returncode == 0

    def list_services_text(self, namespace: str) -> str:
        """List services in a Kubernetes namespace as plain text."""
        result = self.kubectl("get", "svc", "-n", namespace, timeout=KUBECTL_TIMEOUT_SHORT, check=False)
        return (result.stdout or "").strip()

    def list_pods_jsonpath(self, namespace: str) -> list[str]:
        """List pods in a Kubernetes namespace using a JSONPath expression."""
        result = self.kubectl(
            "get",
            "pods",
            "-n",
            namespace,
            "-o",
            r"jsonpath={range .items[*]}{.metadata.name}{'\n'}{end}",
            timeout=KUBECTL_TIMEOUT_SHORT,
            check=False
        )
        if result.returncode != 0:
            return []
        return [pod.strip() for pod in (result.stdout or "").splitlines() if pod.strip()]

    def get_pod_containers(self, namespace: str, pod: str) -> list[str]:
        """Get the list of container names in a specific pod."""
        result = self.kubectl(
            "get",
            "pod",
            "-n",
            namespace,
            pod,
            "-o",
            "jsonpath={.spec.containers[*].name}",
            timeout=KUBECTL_TIMEOUT_SHORT,
            check=False
        )
        if result.returncode != 0:
            return []
        return (result.stdout or "").strip().split()

    def wait_for_pod_ready(
        self,
        namespace: str,
        pod: str,
        *,
        timeout_seconds: int = 900
    ) -> bool:
        """Wait for a specific pod to be in Ready condition."""
        result = self.kubectl(
            "wait",
            "-n",
            namespace,
            "--for=condition=Ready",
            f"pod/{pod}",
            f"--timeout={timeout_seconds}s",
            timeout=timeout_seconds + 30,
            check=False
        )
        return result.returncode == 0

    def detect_available_shell(
        self,
        *,
        namespace: str,
        pod: str,
        container: str | None = None
    ) -> str:
        """Detect whether 'bash' or 'sh' is available in the target container by trying to execute a simple command with each shell."""
        bash_result = self.exec_in_pod(
            namespace=namespace,
            pod=pod,
            container=container,
            shell="bash",
            command="true",
            timeout=KUBECTL_TIMEOUT_SHORT,
            check=False
        )
        if bash_result.returncode == 0:
            return "bash"
        return "sh"

    def collect_basic_diagnostics(self, namespace: str) -> dict[str, Any]:
        """Collect basic diagnostics information about the Kubernetes namespace, including lists of namespaces, services, pods, and recent events. This can be used for debugging failed checks."""
        diagnostics: dict[str, Any] = {}

        commands = {
            "namespaces": ["get", "ns"],
            "services": ["get", "svc", "-n", namespace, "-o", "wide"],
            "pods": ["get", "pods", "-n", namespace, "-o", "wide"],
            "events": ["get", "events", "-n", namespace, "--sort-by=.metadata.creationTimestamp"],
        }

        for section, args in commands.items():
            result = self.kubectl(*args, timeout=KUBECTL_TIMEOUT_SHORT, check=False)
            diagnostics[section] = {
                "returncode": result.returncode,
                "stdout": (result.stdout or "").strip(),
                "stderr": (result.stderr or "").strip(),
            }

        return diagnostics
    
    def read_aws_ssm_parameter(self, name: str, region: str,) -> str:
        """Read one SSM parameter value via AWS CLI."""
        result = self.run(
            [
                "aws",
                "ssm",
                "get-parameter",
                "--name",
                name,
                "--region",
                region,
                "--query",
                "Parameter.Value",
                "--output",
                "text",
            ],
            timeout=KUBECTL_TIMEOUT_SHORT,
        )
        return result.stdout.strip()