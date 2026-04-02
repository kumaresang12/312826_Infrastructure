"""Check runner engine with read-only kubectl safety guard.

Provides a thin wrapper around KubernetesCommandHelpers that:
  - blocks any non-read-only kubectl verb at the runner level
  - records every command executed so findings can reference them
  - exposes helpers used by individual check modules
"""

from __future__ import annotations

import json
import logging
import subprocess
from typing import Any, Final

from utilities.k8s_command_helpers import KubernetesCommandHelpers, KUBECTL_TIMEOUT_SHORT

# --- Read-only safety guard ---------------------------------------------------

ALLOWED_KUBECTL_VERBS: Final[frozenset[str]] = frozenset({
    "get", "describe", "logs", "top", "events", "auth",
    "api-resources", "api-versions", "version", "cluster-info",
    "config",
})

ALLOWED_INPOD_READONLY_COMMANDS: Final[frozenset[str]] = frozenset({
    "printenv",
    "env",
    "cat",
})

ALLOWED_AWS_READ_ACTIONS: Final[frozenset[str]] = frozenset({
    "describe-load-balancers",
    "describe-target-groups",
    "describe-target-health",
    "list-target-groups",
    "get-metric-statistics",
    "list-metrics",
})

FORBIDDEN_KUBECTL_VERBS: Final[frozenset[str]] = frozenset({
    "apply", "create", "delete", "edit", "patch", "replace",
    "scale", "rollout", "set", "label", "annotate", "taint",
    "cordon", "uncordon", "drain", "run", "expose",
})


class ReadOnlyKubectl:
    """Safety wrapper: only allows read-only kubectl operations."""

    def __init__(self, k8s: KubernetesCommandHelpers, logger: logging.Logger) -> None:
        self._k8s = k8s
        self._logger = logger
        self.commands_log: list[str] = []

    def kubectl(
        self,
        *args: str,
        timeout: int = KUBECTL_TIMEOUT_SHORT,
    ) -> subprocess.CompletedProcess[str]:
        """Execute a kubectl command after verifying it is read-only."""
        if not args:
            raise PermissionError("Diagnostics safety guard: empty kubectl command is not allowed")

        verb = (args[0] or "").strip().lower()
        if verb in FORBIDDEN_KUBECTL_VERBS:
            raise PermissionError(
                f"Diagnostics safety guard: kubectl verb '{verb}' is forbidden (read-only mode)"
            )
        if verb not in ALLOWED_KUBECTL_VERBS:
            raise PermissionError(
                f"Diagnostics safety guard: kubectl verb '{verb}' is not in allow-list (fail-closed)"
            )

        cmd_str = f"kubectl {' '.join(args)}"
        self.commands_log.append(cmd_str)
        try:
            return self._k8s.kubectl(*args, timeout=timeout, check=False)
        except subprocess.TimeoutExpired:
            self._logger.warning("kubectl command timed out after %ds: %s", timeout, cmd_str)
            return subprocess.CompletedProcess(
                args=["kubectl", *args], returncode=124,
                stdout="", stderr=f"Command timed out after {timeout}s",
            )

    def get_json(self, *args: str, timeout: int = KUBECTL_TIMEOUT_SHORT) -> Any:
        """Run 'kubectl get ... -o json' and return parsed JSON, or None on failure."""
        full_args = ("get", *args, "-o", "json")
        result = self.kubectl(*full_args, timeout=timeout)
        if result.returncode != 0 or not result.stdout:
            return None
        try:
            return json.loads(result.stdout)
        except json.JSONDecodeError:
            self._logger.warning("Failed to parse JSON from: kubectl %s", " ".join(full_args))
            return None

    def exec_readonly(
        self,
        *,
        namespace: str,
        pod: str,
        container: str | None = None,
        command: tuple[str, ...] | list[str],
        timeout: int = KUBECTL_TIMEOUT_SHORT,
    ) -> subprocess.CompletedProcess[str]:
        """Execute an allow-listed read-only command inside a pod without a shell."""
        if not command:
            raise PermissionError("Diagnostics safety guard: empty in-pod command is not allowed")

        command_list = [str(part) for part in command]
        executable = command_list[0].strip().lower()
        if executable not in ALLOWED_INPOD_READONLY_COMMANDS:
            raise PermissionError(
                "Diagnostics safety guard: in-pod command "
                f"'{executable}' is not in allow-list (read-only mode)"
            )

        cmd_parts = ["exec", "-n", namespace]
        if container:
            cmd_parts.extend(["-c", container])
        cmd_parts.extend([pod, "--", *command_list])

        cmd_str = f"kubectl {' '.join(cmd_parts)}"
        self.commands_log.append(cmd_str)
        try:
            return self._k8s.kubectl(*cmd_parts, timeout=timeout, check=False)
        except subprocess.TimeoutExpired:
            self._logger.warning("kubectl exec timed out after %ds: %s", timeout, cmd_str)
            return subprocess.CompletedProcess(
                args=["kubectl", *cmd_parts], returncode=124,
                stdout="", stderr=f"Command timed out after {timeout}s",
            )

    def aws_cli(
        self,
        service: str,
        action: str,
        *args: str,
        timeout: int = KUBECTL_TIMEOUT_SHORT,
    ) -> subprocess.CompletedProcess[str]:
        """Execute a read-only AWS CLI command after verifying it is allow-listed."""
        action_lower = action.strip().lower()
        if action_lower not in ALLOWED_AWS_READ_ACTIONS:
            raise PermissionError(
                f"Diagnostics safety guard: AWS CLI action '{action}' is not in allow-list (read-only mode)"
            )

        cmd = ["aws", service, action, *args]
        cmd_str = " ".join(cmd)
        self.commands_log.append(cmd_str)
        try:
            return self._k8s.run(cmd, timeout=timeout, check=False)
        except subprocess.TimeoutExpired:
            self._logger.warning("AWS CLI command timed out after %ds: %s", timeout, cmd_str)
            return subprocess.CompletedProcess(
                args=cmd, returncode=124,
                stdout="", stderr=f"Command timed out after {timeout}s",
            )

    def drain_commands_log(self) -> list[str]:
        """Return and clear the accumulated commands log."""
        log = list(self.commands_log)
        self.commands_log.clear()
        return log
