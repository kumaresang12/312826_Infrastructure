"""Reusable Kubernetes prerequisite checks for component sanity scripts.

This module provides a shared high-level helper for common Kubernetes-backed
technical prerequisite checks before running component-specific sanity logic.

KubernetesPrerequisiteChecks extends SanityBase, so it provides the same
logging, results, and Kubernetes helper infrastructure out of the box.
"""

from __future__ import annotations

import subprocess
from dataclasses import dataclass
from typing import Final

from utilities.sanity_base import SanityBase    # noqa: E402  # pylint: disable=import-error


DEFAULT_TIMEOUT_SECONDS: Final[int] = 30


@dataclass(frozen=True)
class ServiceCheckConfig:
    """Configuration for a standard Kubernetes service prerequisite check."""

    namespace: str
    service_name: str
    service_port: str


class KubernetesPrerequisiteChecks(SanityBase):
    """Reusable prerequisite checks built on top of SanityBase.

    Inherits logger, results, and k8s from SanityBase. All constructor
    parameters are forwarded to the parent class.
    """

    def __init__(
        self,
        component_name: str,
        endpoint: str,
        full_log_pattern: str = "%s_k8s_prerequisites",
        *,
        timeout_seconds: int = DEFAULT_TIMEOUT_SECONDS,
    ) -> None:
        super().__init__(component_name, endpoint, full_log_pattern=full_log_pattern)
        self.timeout_seconds = timeout_seconds

    def dump_diagnostics(self, namespace: str, service_name: str | None = None) -> None:
        """Collect and log common diagnostics for a namespace/service."""
        self.logger.info("Collecting Kubernetes diagnostics for namespace '%s'...", namespace)

        diagnostics = self.k8s.collect_basic_diagnostics(namespace)
        for section, payload in diagnostics.items():
            self.logger.info("=== %s ===", section.upper())
            self.logger.info("Return code: %s", payload.get("returncode"))

            stdout = (payload.get("stdout") or "").strip()
            stderr = (payload.get("stderr") or "").strip()

            if stdout:
                self.logger.info("%s", stdout)
            if stderr:
                self.logger.info("stderr: %s", stderr)

        if service_name:
            service_desc = self.k8s.kubectl(
                "describe",
                "svc",
                service_name,
                "-n",
                namespace,
                timeout=self.timeout_seconds,
                check=False,
            )

            if service_desc.stdout:
                self.logger.info("=== SERVICE DESCRIPTION ===")
                self.logger.info("%s", service_desc.stdout.strip())

            if service_desc.stderr:
                self.logger.info("service describe stderr: %s", service_desc.stderr.strip())

    @staticmethod
    def _prefixed_check_name(check_name_prefix: str, base_name: str) -> str:
        """Build a stable check label, optionally prefixed for multi-service checks."""
        return f"{check_name_prefix} {base_name}" if check_name_prefix else base_name

    def check_required_env_vars(self, env_values: dict[str, str], *, check_name_prefix: str = "") -> bool:
        """Validate that all required environment variables are non-empty."""
        function_name = self._prefixed_check_name(check_name_prefix, "Prerequisites")
        missing = [key for key, value in env_values.items() if not value]

        if missing:
            self.results.add_failed(function_name, f"Missing required env vars: {', '.join(missing)}")
            return False

        formatted = ", ".join(f"{key}={value}" for key, value in env_values.items())
        self.results.add_passed(function_name, formatted)
        return True

    def check_namespace_exists(self, namespace: str, *, check_name_prefix: str = "") -> bool:
        """Verify that a namespace exists."""
        function_name = self._prefixed_check_name(check_name_prefix, "Namespace Check")
        self.logger.info("===> Checking if namespace '%s' exists <===", namespace)

        try:
            if self.k8s.namespace_exists(namespace):
                self.results.add_passed(function_name, f"namespace '{namespace}' exists")
                return True

            self.results.add_failed(function_name, f"namespace '{namespace}' not found")
            self.dump_diagnostics(namespace)
            return False

        except (subprocess.TimeoutExpired, OSError) as exc:
            self.results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
            self.dump_diagnostics(namespace)
            return False

    def check_service_exists(self, namespace: str, service_name: str, *, check_name_prefix: str = "") -> bool:
        """Verify that a service exists."""
        function_name = self._prefixed_check_name(check_name_prefix, "Service Check")
        self.logger.info(
            "===> Checking if service '%s' exists in namespace '%s' <===",
            service_name,
            namespace,
        )

        try:
            result = self.k8s.kubectl(
                "get",
                "svc",
                service_name,
                "-n",
                namespace,
                "-o",
                "name",
                timeout=self.timeout_seconds,
                check=False,
            )

            service_ref = (result.stdout or "").strip()
            if result.returncode == 0 and service_ref:
                self.results.add_passed(function_name, service_ref)
                return True

            note = (result.stderr or result.stdout or "service not found").strip()
            self.results.add_failed(function_name, note)
            self.dump_diagnostics(namespace, service_name)
            return False

        except (subprocess.TimeoutExpired, OSError) as exc:
            self.results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
            self.dump_diagnostics(namespace, service_name)
            return False

    def check_service_port(self, namespace: str, service_name: str, expected_port: str, *, check_name_prefix: str = "") -> bool:
        """Verify that the service exposes the expected port."""
        function_name = self._prefixed_check_name(check_name_prefix, "Service Port Check")
        self.logger.info(
            "===> Checking if service '%s' exposes port '%s' <===",
            service_name,
            expected_port,
        )

        try:
            result = self.k8s.kubectl(
                "get",
                "svc",
                service_name,
                "-n",
                namespace,
                "-o",
                r"jsonpath={range .spec.ports[*]}{.port}{'\n'}{end}",
                timeout=self.timeout_seconds,
                check=False,
            )

            if result.returncode != 0:
                note = (result.stderr or result.stdout or "failed to read service ports").strip()
                self.results.add_failed(function_name, note)
                self.dump_diagnostics(namespace, service_name)
                return False

            ports = [item.strip() for item in (result.stdout or "").splitlines() if item.strip()]
            if expected_port in ports:
                self.results.add_passed(function_name, f"expected port {expected_port} found")
                return True

            self.results.add_failed(
                function_name,
                f"expected port {expected_port} not found; actual ports: {', '.join(ports) or '(none)'}",
            )
            self.dump_diagnostics(namespace, service_name)
            return False

        except (subprocess.TimeoutExpired, OSError) as exc:
            self.results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
            self.dump_diagnostics(namespace, service_name)
            return False

    def check_service_endpoints(self, namespace: str, service_name: str, *, check_name_prefix: str = "") -> bool:
        """Verify that the service has at least one backing endpoint."""
        function_name = self._prefixed_check_name(check_name_prefix, "Endpoints Check")
        self.logger.info("===> Checking if service '%s' has backing endpoints <===", service_name)

        try:
            result = self.k8s.kubectl(
                "get",
                "endpoints",
                service_name,
                "-n",
                namespace,
                "-o",
                r"jsonpath={range .subsets[*].addresses[*]}{.ip}{'\n'}{end}",
                timeout=self.timeout_seconds,
                check=False,
            )

            if result.returncode != 0:
                note = (result.stderr or result.stdout or "failed to read service endpoints").strip()
                self.results.add_failed(function_name, note)
                self.dump_diagnostics(namespace, service_name)
                return False

            endpoints = [item.strip() for item in (result.stdout or "").splitlines() if item.strip()]
            if endpoints:
                self.results.add_passed(function_name, f"endpoint count={len(endpoints)}")
                return True

            self.results.add_failed(function_name, "service has no endpoint addresses")
            self.dump_diagnostics(namespace, service_name)
            return False

        except (subprocess.TimeoutExpired, OSError) as exc:
            self.results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
            self.dump_diagnostics(namespace, service_name)
            return False

    def run_standard_service_prerequisites(
        self,
        *,
        env_values: dict[str, str],
        config: ServiceCheckConfig,
        check_name_prefix: str = "",
    ) -> None:
        """Run the standard prerequisite sequence for a Kubernetes-backed service."""
        steps = [
            (
                self._prefixed_check_name(check_name_prefix, "Prerequisites"),
                lambda: self.check_required_env_vars(env_values, check_name_prefix=check_name_prefix),
            ),
            (
                self._prefixed_check_name(check_name_prefix, "Namespace Check"),
                lambda: self.check_namespace_exists(config.namespace, check_name_prefix=check_name_prefix),
            ),
            (
                self._prefixed_check_name(check_name_prefix, "Service Check"),
                lambda: self.check_service_exists(config.namespace, config.service_name, check_name_prefix=check_name_prefix),
            ),
            (
                self._prefixed_check_name(check_name_prefix, "Service Port Check"),
                lambda: self.check_service_port(
                    config.namespace,
                    config.service_name,
                    config.service_port,
                    check_name_prefix=check_name_prefix,
                ),
            ),
            (
                self._prefixed_check_name(check_name_prefix, "Endpoints Check"),
                lambda: self.check_service_endpoints(config.namespace, config.service_name, check_name_prefix=check_name_prefix),
            ),
        ]

        for index, (step_name, step_fn) in enumerate(steps):
            if not step_fn():
                for skip_name, _ in steps[index + 1:]:
                    self.results.add_skipped(skip_name, f"Skipped because prerequisite step '{step_name}' failed")
                break