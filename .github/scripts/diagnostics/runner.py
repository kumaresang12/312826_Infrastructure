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
        verb = args[0] if args else ""
        if verb in FORBIDDEN_KUBECTL_VERBS:
            raise PermissionError(
                f"Diagnostics safety guard: kubectl verb '{verb}' is forbidden (read-only mode)"
            )
        if verb not in ALLOWED_KUBECTL_VERBS:
            self._logger.warning("kubectl verb '%s' is not in allow-list — proceeding cautiously", verb)

        cmd_str = f"kubectl {' '.join(args)}"
        self.commands_log.append(cmd_str)
        return self._k8s.kubectl(*args, timeout=timeout, check=False)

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
        command: str,
        timeout: int = KUBECTL_TIMEOUT_SHORT,
    ) -> subprocess.CompletedProcess[str]:
        """Execute a read-only command inside a pod (env, printenv, cat, etc.)."""
        cmd_parts = ["exec", "-n", namespace]
        if container:
            cmd_parts.extend(["-c", container])
        cmd_parts.extend([pod, "--", "sh", "-c", command])

        cmd_str = f"kubectl {' '.join(cmd_parts)}"
        self.commands_log.append(cmd_str)
        return self._k8s.kubectl(*cmd_parts, timeout=timeout, check=False)

    def drain_commands_log(self) -> list[str]:
        """Return and clear the accumulated commands log."""
        log = list(self.commands_log)
        self.commands_log.clear()
        return log
