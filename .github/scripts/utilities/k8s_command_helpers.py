"""Reusable low-level Kubernetes command helpers.

This module is intentionally generic and can later be reused by Kafka, OPA,
Milvus and other technical availability checks.
"""

from __future__ import annotations

import subprocess
from enum import Enum
from typing import Any, Final

KUBECTL_DEFAULT_TIMEOUT: Final[int] = 60
KUBECTL_TIMEOUT_SHORT: Final[int] = 30


class CloudProvider(Enum):
    """Supported cloud providers for Kubernetes cluster detection."""
    AWS = "AWS"
    AZURE = "AZURE"
    GCP = "GCP"
    UNKNOWN = "UNKNOWN"


class KubernetesCommandHelpers:
    """Wrapper around kubectl / kubectl exec operations with structured logging."""

    def __init__(self, logger, cloud_provider: CloudProvider | None = None) -> None:
        """Initialize the helper with a logger instance."""
        self.logger = logger
        
        # Cache detected cloud provider for potential future use in env var reading or other logic.
        # Detection is intentionally lazy to avoid forcing kubectl availability for non-K8s checks.
        self.__cloud_provider: CloudProvider | None = cloud_provider

    def run(
        self,
        cmd: list[str],
        *,
        timeout: int = KUBECTL_DEFAULT_TIMEOUT,
        capture: bool = True,
        check: bool = True,
        log_command: bool = True,
    ) -> subprocess.CompletedProcess[str]:
        """This is a thin wrapper around subprocess.run to centralize logging and error handling for all command executions in this module."""
        if log_command:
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
        check: bool = True,
        log_command: bool = True,
    ) -> subprocess.CompletedProcess[str]:
        """Run a kubectl command with the given arguments."""
        return self.run(["kubectl", *args], timeout=timeout, check=check, log_command=log_command)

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
        log_command: bool = True,
    ) -> subprocess.CompletedProcess[str]:
        """Execute a command inside a Kubernetes pod using kubectl exec."""
        kubectl_cmd = ["kubectl", "exec", "-n", namespace]
        if container:
            kubectl_cmd.extend(["-c", container])
        kubectl_cmd.extend([pod, "--", shell, "-lc", command])
        return self.run(kubectl_cmd, timeout=timeout, check=check, log_command=log_command)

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

    def get_cloud_provider(self, detect_if_missing: bool = True) -> CloudProvider:
        """Return cloud provider from cache, optionally triggering lazy detection when missing."""
        if self.__cloud_provider is not None:
            return self.__cloud_provider

        if not detect_if_missing:
            return CloudProvider.UNKNOWN

        return self.detect_cloud_provider()
    
    def detect_cloud_provider(self) -> CloudProvider:
        """Detect the cloud provider by inspecting well-known labels on the first cluster node.

        Uses ``kubectl get nodes`` with a JSONPath query to read the labels of the first
        available node, then matches against provider-specific label prefixes:

        - AWS EKS:   ``eks.amazonaws.com/nodegroup`` or ``k8s.io/cloud-provider-aws``
        - Azure AKS: ``kubernetes.azure.com/agentpool``
        - GCP GKE:   ``cloud.google.com/gke-nodepool``

        Returns:
            A :class:`CloudProvider` enum member: ``AWS``, ``AZURE``, ``GCP``, or ``UNKNOWN``.
        """
        if self.__cloud_provider is not None:
            self.logger.debug("detect_cloud_provider(): returning cached provider: %s", self.__cloud_provider)
            return self.__cloud_provider

        try:
            result = self.kubectl(
                "get", "nodes",
                "-o", r"jsonpath={.items[0].metadata.labels}",
                timeout=KUBECTL_TIMEOUT_SHORT,
                check=False,
            )
        except (FileNotFoundError, OSError, subprocess.SubprocessError) as exc:
            self.__cloud_provider = CloudProvider.UNKNOWN
            self.logger.warning(
                "detect_cloud_provider(): Unable to execute kubectl (%s: %s); returning UNKNOWN as cloud provider",
                type(exc).__name__,
                exc,
            )
            return self.__cloud_provider

        if result.returncode != 0 or not result.stdout:
            self.__cloud_provider = CloudProvider.UNKNOWN
            self.logger.warning("detect_cloud_provider(): kubectl call failed or returned no output")
            return self.__cloud_provider

        labels_raw = result.stdout

        cloud_label_map: list[tuple[str, CloudProvider]] = [
            ("eks.amazonaws.com/",        CloudProvider.AWS),
            ("k8s.io/cloud-provider-aws", CloudProvider.AWS),
            ("kubernetes.azure.com/",     CloudProvider.AZURE),
            ("cloud.google.com/gke-",     CloudProvider.GCP),
        ]

        for label_prefix, provider in cloud_label_map:
            if label_prefix in labels_raw:
                self.__cloud_provider = provider
                self.logger.debug("detect_cloud_provider(): matched label '%s' -> %s", label_prefix, self.__cloud_provider)
                return self.__cloud_provider

        self.__cloud_provider = CloudProvider.UNKNOWN
        self.logger.warning("detect_cloud_provider(): no known cloud labels found in: %s", labels_raw)

        return self.__cloud_provider

    def read_env_parameter(self, name: str, region: str) -> str:
        """Read a configuration parameter from the cloud provider's native parameter store.

        Ensures the cloud provider is detected before dispatching to the
        provider-specific implementation:

        - **AWS**:     delegates to :meth:`__read_aws_ssm_parameter` (AWS SSM Parameter Store)
        - **Azure**:   raises :exc:`NotImplementedError` (not yet implemented)
        - **GCP**:     raises :exc:`NotImplementedError` (not yet implemented)
        - **UNKNOWN**: raises :exc:`RuntimeError` — cloud provider detection failed

        Args:
            name:   Parameter name / path (e.g. ``/devops15/riai/kafka/namespace``).
            region: Cloud region (used by AWS SSM; reserved for future providers).

        Returns:
            The parameter value as a plain string.
        """
        cloud_provider: CloudProvider = self.get_cloud_provider(detect_if_missing=True)

        match cloud_provider:
            case CloudProvider.AWS:
                return self.__read_aws_ssm_parameter(name, region)
            case CloudProvider.AZURE:
                raise NotImplementedError(
                    f"read_env_parameter: Azure parameter store is not yet implemented (parameter: '{name}')"
                )
            case CloudProvider.GCP:
                raise NotImplementedError(
                    f"read_env_parameter: GCP Secret Manager is not yet implemented (parameter: '{name}')"
                )
            case CloudProvider.UNKNOWN:
                raise RuntimeError(
                    f"read_env_parameter: cannot retrieve parameter '{name}' — "
                    "cloud provider detection failed (UNKNOWN)"
                )

    def __read_aws_ssm_parameter(self, name: str, region: str,) -> str:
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


if __name__ == "__main__":
    # Basic smoke test to verify that the helpers work (requires kubectl access to a cluster)
    import logging

    logger = logging.getLogger("KubernetesCommandHelpersTest")
    logger.setLevel(logging.DEBUG)
    logger.addHandler(logging.StreamHandler())

    k8s_helpers = KubernetesCommandHelpers(logger)

    logger.info("Detecting cloud provider...")
    provider: CloudProvider = k8s_helpers.detect_cloud_provider()
    logger.info("Detected cloud provider: %s", provider)

    test_param_name: Final[str] = "/devops15/riai/environment/name"
    region: Final[str] = "eu-west-1"

    logger.info("Reading test parameter '%s' from environment-specific parameter store...", test_param_name)
    try:
        test_param_value = k8s_helpers.read_env_parameter(test_param_name, region)
        logger.info("Retrieved '%s' value: %s", test_param_name, test_param_value)
    except Exception as e:
        logger.error("Error reading '%s': %s", test_param_name, e)
