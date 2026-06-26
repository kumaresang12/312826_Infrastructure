"""Reusable Kubernetes prerequisite checks for component sanity scripts.

This module provides a shared high-level helper for common Kubernetes-backed
technical prerequisite checks before running component-specific sanity logic.

KubernetesPrerequisiteChecks extends SanityBase, so it provides the same
logging, results, and Kubernetes helper infrastructure out of the box.
"""

from __future__ import annotations

import json
import re
import subprocess
from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Final

from utilities.sanity_base import SanityBase    # noqa: E402  # pylint: disable=import-error


DEFAULT_TIMEOUT_SECONDS: Final[int] = 30


@dataclass(frozen=True)
class ServiceCheckConfig:
    """Configuration for a standard Kubernetes service prerequisite check."""

    namespace: str
    service_name: str
    service_port: str | None = None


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

    def check_service_port(self, namespace: str, service_name: str, expected_port: str | None, *, check_name_prefix: str = "") -> bool:
        """Verify that the service exposes the expected port.

        When *expected_port* is ``None`` or empty, available ports are listed as
        an informational PASS without requiring any specific port.
        """
        function_name = self._prefixed_check_name(check_name_prefix, "Service Port Check")

        if not expected_port:
            self.logger.info(
                "===> Listing service ports for '%s' (no expected port configured) <===",
                service_name,
            )
            try:
                result = self.k8s.kubectl(
                    "get", "svc", service_name, "-n", namespace,
                    "-o", r"jsonpath={range .spec.ports[*]}{.port}{'\n'}{end}",
                    timeout=self.timeout_seconds, check=False,
                )
                if result.returncode != 0:
                    note = (result.stderr or result.stdout or "failed to read service ports").strip()
                    self.results.add_warned(function_name, f"could not list ports: {note}")
                    return True
                ports = [p.strip() for p in (result.stdout or "").splitlines() if p.strip()]
                self.results.add_passed(function_name, f"available ports: {', '.join(ports) or '(none)'}")
            except (subprocess.TimeoutExpired, OSError) as exc:
                self.results.add_warned(function_name, f"could not list ports: {type(exc).__name__}: {exc}")
            return True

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

    # -----------------------------------------------------------------------
    # Extended component validation checks
    # -----------------------------------------------------------------------

    def get_service_selector(self, namespace: str, service_name: str) -> str | None:
        """Retrieve the label selector string from a Service's ``spec.selector``.

        Returns a comma-separated ``key=value`` string suitable for the
        ``-l`` flag, or *None* if the selector could not be read.
        """
        try:
            result = self.k8s.kubectl(
                "get", "svc", service_name, "-n", namespace,
                "-o", "json",
                timeout=self.timeout_seconds,
                check=False,
            )
            if result.returncode != 0 or not result.stdout:
                return None
            data = json.loads(result.stdout)
            selector = data.get("spec", {}).get("selector", {})
            if not selector:
                return None
            return ",".join(f"{k}={v}" for k, v in selector.items())
        except (subprocess.TimeoutExpired, OSError, json.JSONDecodeError):
            return None

    def check_deployment(
        self,
        namespace: str,
        deployment_name: str,
        *,
        check_name_prefix: str = "",
    ) -> bool:
        """Check that a Deployment exists and has the expected number of ready replicas."""
        function_name = self._prefixed_check_name(check_name_prefix, "Deployment Check")
        self.logger.info(
            "===> Checking deployment '%s' in namespace '%s' <===",
            deployment_name,
            namespace,
        )

        try:
            result = self.k8s.kubectl(
                "get", "deployment", deployment_name, "-n", namespace,
                "-o", "json",
                timeout=self.timeout_seconds,
                check=False,
            )

            if result.returncode != 0:
                note = (result.stderr or result.stdout or "deployment not found").strip()
                self.results.add_failed(function_name, note)
                return False

            data = json.loads(result.stdout or "{}")
            spec_replicas = data.get("spec", {}).get("replicas", 0)
            status = data.get("status", {})
            ready_replicas = status.get("readyReplicas", 0) or 0
            available_replicas = status.get("availableReplicas", 0) or 0

            if spec_replicas == 0:
                self.results.add_warned(
                    function_name,
                    f"deployment '{deployment_name}' has 0 desired replicas",
                )
                return True

            if ready_replicas >= spec_replicas:
                self.results.add_passed(
                    function_name,
                    f"replicas: {ready_replicas}/{spec_replicas} ready, "
                    f"{available_replicas} available",
                )
                return True

            self.results.add_failed(
                function_name,
                f"replicas: {ready_replicas}/{spec_replicas} ready "
                f"(expected {spec_replicas})",
            )
            return False

        except (subprocess.TimeoutExpired, OSError, json.JSONDecodeError, ValueError) as exc:
            self.results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
            return False

    # Pods stuck in Terminating for longer than this are surfaced as a warning.
    _STUCK_TERMINATING_WARN_MINUTES: int = 30

    def check_pod_health(
        self,
        namespace: str,
        *,
        label_selector: str | None = None,
        restart_warn_threshold: int = 5,
        check_name_prefix: str = "",
    ) -> bool:
        """Check that pods are Running and Ready; warn on high restart counts.

        Pods that are being terminated (``deletionTimestamp`` set) are excluded
        from the active health count.  If such a pod has been stuck terminating
        for longer than ``_STUCK_TERMINATING_WARN_MINUTES`` a warning is emitted
        rather than a failure, because the deployment replicas themselves may be
        fully healthy.  Pods with ``phase=Succeeded`` and no ``deletionTimestamp``
        (e.g. completed Job pods sharing labels) are skipped silently.

        Returns ``True`` when all *active* pods are healthy.
        """
        function_name = self._prefixed_check_name(check_name_prefix, "Pod Health Check")
        self.logger.info("===> Checking pod health in namespace '%s' <===", namespace)

        cmd: list[str] = ["get", "pods", "-n", namespace, "-o", "json"]
        if label_selector:
            cmd.extend(["-l", label_selector])

        try:
            result = self.k8s.kubectl(*cmd, timeout=self.timeout_seconds, check=False)
            if result.returncode != 0:
                self.results.add_failed(
                    function_name,
                    (result.stderr or "failed to list pods").strip(),
                )
                return False

            data = json.loads(result.stdout or "{}")
            pods = data.get("items", [])

            if not pods:
                selector_info = f" (selector: {label_selector})" if label_selector else ""
                self.results.add_failed(function_name, f"no pods found{selector_info}")
                return False

            issues: list[str] = []
            restart_warnings: list[str] = []
            stuck_terminating_warnings: list[str] = []
            running_count = 0
            ready_count = 0
            active_total = 0

            now = datetime.now(timezone.utc)

            for pod in pods:
                metadata = pod.get("metadata", {})
                pod_name = metadata.get("name", "unknown")
                phase = pod.get("status", {}).get("phase", "Unknown")
                deletion_timestamp = metadata.get("deletionTimestamp")

                # --- Terminating pods (deletionTimestamp set) ---
                # Exclude from the active health count; they belong to an old
                # ReplicaSet being cleaned up during a rolling update.
                if deletion_timestamp:
                    try:
                        # Kubernetes RFC3339 timestamps may have nanosecond
                        # precision (>6 fractional digits). fromisoformat()
                        # only handles up to microseconds, so truncate first.
                        ts = re.sub(r"(\.\d{6})\d+", r"\1", deletion_timestamp.rstrip("Z"))
                        deletion_dt = datetime.fromisoformat(ts).replace(tzinfo=timezone.utc)
                        stuck_minutes = int((now - deletion_dt).total_seconds() / 60)
                        if stuck_minutes > self._STUCK_TERMINATING_WARN_MINUTES:
                            stuck_terminating_warnings.append(
                                f"{pod_name}: stuck terminating for {stuck_minutes}m"
                                f" (phase={phase})"
                            )
                    except (ValueError, AttributeError):
                        pass
                    continue

                # --- Succeeded pods without a deletionTimestamp ---
                # These are completed Job pods that share the same labels;
                # they are not part of the active deployment.
                if phase == "Succeeded":
                    continue

                active_total += 1

                if phase == "Running":
                    running_count += 1
                else:
                    issues.append(f"{pod_name}: phase={phase}")

                container_statuses = pod.get("status", {}).get("containerStatuses", [])
                all_ready = True
                for cs in container_statuses:
                    if not cs.get("ready", False):
                        all_ready = False
                        issues.append(f"{pod_name}/{cs.get('name', '?')}: not ready")

                    restarts = cs.get("restartCount", 0)
                    if restarts >= restart_warn_threshold:
                        restart_warnings.append(
                            f"{pod_name}/{cs.get('name', '?')}: {restarts} restarts"
                        )

                if all_ready and container_statuses:
                    ready_count += 1

            # Report stuck-terminating warning (separate check entry)
            if stuck_terminating_warnings:
                warn_fn = self._prefixed_check_name(check_name_prefix, "Pod Stuck Terminating")
                self.results.add_warned(warn_fn, "; ".join(stuck_terminating_warnings))

            # Report aggregate restart warning (single entry)
            if restart_warnings:
                warn_fn = self._prefixed_check_name(check_name_prefix, "Pod Restart Warning")
                self.results.add_warned(warn_fn, "; ".join(restart_warnings))

            if active_total == 0:
                selector_info = f" (selector: {label_selector})" if label_selector else ""
                self.results.add_failed(function_name, f"no active pods found{selector_info}")
                return False

            if issues:
                truncated = issues[:5]
                detail = (
                    f"{running_count}/{active_total} running,"
                    f" {ready_count}/{active_total} ready; "
                    f"issues: {'; '.join(truncated)}"
                )
                if len(issues) > 5:
                    detail += f" (+{len(issues) - 5} more)"
                self.results.add_failed(function_name, detail)
                return False

            self.results.add_passed(
                function_name,
                f"{running_count}/{active_total} running, {ready_count}/{active_total} ready",
            )
            return True

        except (subprocess.TimeoutExpired, OSError, json.JSONDecodeError) as exc:
            self.results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
            return False

    def check_ingress(
        self,
        namespace: str,
        *,
        expected_host: str | None = None,
        expected_path: str | None = None,
        check_name_prefix: str = "",
    ) -> bool:
        """List ingress resources and optionally validate expected host/path.

        This check never causes a hard FAIL — mismatches are reported as WARN.
        Returns ``True`` always (informational check).
        """
        function_name = self._prefixed_check_name(check_name_prefix, "Ingress Check")
        self.logger.info("===> Checking ingress resources in namespace '%s' <===", namespace)

        try:
            result = self.k8s.kubectl(
                "get", "ingress", "-n", namespace, "-o", "json",
                timeout=self.timeout_seconds,
                check=False,
            )

            if result.returncode != 0:
                note = (result.stderr or "failed to list ingress resources").strip()
                self.results.add_warned(function_name, f"cannot query ingress: {note}")
                return True

            data = json.loads(result.stdout or "{}")
            items = data.get("items", [])

            if not items:
                if expected_host:
                    self.results.add_warned(
                        function_name,
                        f"no ingress found but expected host '{expected_host}'",
                    )
                else:
                    self.results.add_passed(function_name, "no ingress resources (none expected)")
                return True

            found_hosts: list[str] = []
            found_paths: list[str] = []
            for ing in items:
                for rule in ing.get("spec", {}).get("rules", []):
                    host = rule.get("host", "")
                    if host:
                        found_hosts.append(host)
                    for path_entry in rule.get("http", {}).get("paths", []):
                        p = path_entry.get("path", "")
                        if p:
                            found_paths.append(p)

            ingress_summary = f"hosts={found_hosts}; paths={found_paths}"

            warnings: list[str] = []
            if expected_host and expected_host not in found_hosts:
                warnings.append(f"expected host '{expected_host}' not in {found_hosts}")
            if expected_path and expected_path not in found_paths:
                warnings.append(f"expected path '{expected_path}' not in {found_paths}")

            if warnings:
                self.results.add_warned(
                    function_name,
                    f"{ingress_summary}; {'; '.join(warnings)}",
                )
            else:
                self.results.add_passed(function_name, ingress_summary)

            return True

        except (subprocess.TimeoutExpired, OSError, json.JSONDecodeError) as exc:
            if expected_host:
                self.results.add_warned(function_name, f"{type(exc).__name__}: {exc}")
            else:
                self.results.add_passed(function_name, f"ingress check skipped ({type(exc).__name__})")
            return True

    def check_configmap(
        self,
        namespace: str,
        configmap_name: str,
        *,
        check_name_prefix: str = "",
    ) -> bool:
        """Check that a ConfigMap exists and list its key names.

        **Security:** Only key names are reported — values are never printed.
        """
        function_name = self._prefixed_check_name(
            check_name_prefix, f"ConfigMap '{configmap_name}'"
        )
        self.logger.info(
            "===> Checking ConfigMap '%s' in namespace '%s' <===",
            configmap_name,
            namespace,
        )

        try:
            result = self.k8s.kubectl(
                "get", "configmap", configmap_name, "-n", namespace,
                "-o", "json",
                timeout=self.timeout_seconds,
                check=False,
            )

            if result.returncode != 0:
                note = (result.stderr or "configmap not found").strip()
                self.results.add_failed(function_name, note)
                return False

            data = json.loads(result.stdout or "{}")
            key_names = sorted(data.get("data", {}).keys())

            self.results.add_passed(
                function_name,
                f"keys=[{', '.join(key_names)}]" if key_names else "exists (no data keys)",
            )
            return True

        except (subprocess.TimeoutExpired, OSError, json.JSONDecodeError) as exc:
            self.results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
            return False

    def check_secrets_exist(
        self,
        namespace: str,
        secret_names: list[str],
        *,
        check_name_prefix: str = "",
    ) -> bool:
        """Verify that referenced Secrets exist by name only.

        **Security:** Never decodes or prints secret values.
        """
        all_ok = True
        for name in secret_names:
            function_name = self._prefixed_check_name(
                check_name_prefix, f"Secret '{name}'"
            )
            self.logger.info(
                "===> Checking Secret '%s' exists in namespace '%s' <===",
                name,
                namespace,
            )

            try:
                result = self.k8s.kubectl(
                    "get", "secret", name, "-n", namespace,
                    "-o", "name",
                    timeout=self.timeout_seconds,
                    check=False,
                )
                if result.returncode == 0 and (result.stdout or "").strip():
                    self.results.add_passed(function_name, "exists")
                else:
                    self.results.add_failed(function_name, "not found")
                    all_ok = False
            except (subprocess.TimeoutExpired, OSError) as exc:
                self.results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
                all_ok = False

        return all_ok

    def collect_recent_logs(
        self,
        namespace: str,
        *,
        label_selector: str | None = None,
        tail_lines: int = 50,
    ) -> None:
        """Collect recent pod logs for troubleshooting.  Masks sensitive values.

        This is a **diagnostic helper** — it writes to the logger only and does
        not add PASS/FAIL/WARN results.
        """
        self.logger.info("===> Collecting recent logs (tail=%d) <===", tail_lines)

        try:
            if label_selector:
                result = self.k8s.kubectl(
                    "logs", "-n", namespace,
                    "-l", label_selector,
                    "--tail", str(tail_lines),
                    "--all-containers=true",
                    timeout=self.timeout_seconds,
                    check=False,
                )
                self._log_masked_output(result, tail_lines)
            else:
                pods = self.k8s.list_pods_jsonpath(namespace)
                if not pods:
                    self.logger.info(
                        "No pods found in namespace '%s'; skipping log collection",
                        namespace,
                    )
                    return
                for pod_name in pods[:3]:
                    self._collect_single_pod_logs(namespace, pod_name, tail_lines)
        except (subprocess.TimeoutExpired, OSError) as exc:
            self.logger.warning("Failed to collect logs: %s", exc)

    # -----------------------------------------------------------------------
    # Private helpers for log collection
    # -----------------------------------------------------------------------

    def _collect_single_pod_logs(
        self,
        namespace: str,
        pod_name: str,
        tail_lines: int,
    ) -> None:
        """Collect and log the last *tail_lines* lines from a single pod."""
        try:
            result = self.k8s.kubectl(
                "logs", pod_name, "-n", namespace,
                "--tail", str(tail_lines),
                "--all-containers=true",
                timeout=self.timeout_seconds,
                check=False,
            )
            self._log_masked_output(result, tail_lines, pod_name=pod_name)
        except (subprocess.TimeoutExpired, OSError) as exc:
            self.logger.warning("Failed to collect logs for pod '%s': %s", pod_name, exc)

    def _log_masked_output(
        self,
        result: subprocess.CompletedProcess[str],
        tail_lines: int,
        *,
        pod_name: str | None = None,
    ) -> None:
        """Write *result.stdout* to the logger after masking sensitive values."""
        stdout = (result.stdout or "").strip()
        if stdout:
            from utilities.utility import mask_sensitive_data  # noqa: E402  # pylint: disable=import-outside-toplevel

            masked = mask_sensitive_data(stdout)
            header = (
                f"Logs: {pod_name} (last {tail_lines} lines)"
                if pod_name
                else f"Recent Logs (last {tail_lines} lines)"
            )
            self.logger.info("=== %s ===", header)
            self.logger.info("%s", masked)
        if result.stderr:
            self.logger.debug("log stderr: %s", result.stderr.strip())