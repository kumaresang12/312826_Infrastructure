"""EKS Runtime Diagnostics — standalone entrypoint.

Runs read-only Kubernetes checks for known runtime issues and outputs
a structured diagnostics report (console + optional JSON).

Usage (local / CI):
    python eks_runtime_diagnostics.py --environment devops11 --region eu-west-1 \
        --namespaces ingress-nginx milvus default --output json --include-events

Exit codes:
    0 — all findings are info or warn only
    1 — at least one CRITICAL finding
    2 — script-level error (missing env, kubectl unavailable, etc.)
"""
# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

_SCRIPTS_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(_SCRIPTS_DIR))

# Standard-library imports
import argparse                                  # noqa: E402
import logging                                   # noqa: E402
import os                                        # noqa: E402
import traceback                                 # noqa: E402
from typing import Final                         # noqa: E402

# Local imports (resolved via sys.path)
from utilities.sanity_base import SanityBase                       # noqa: E402  # pylint: disable=import-error
from utilities.k8s_command_helpers import KubernetesCommandHelpers  # noqa: E402  # pylint: disable=import-error

from diagnostics.models import DiagnosticsReport, Finding, Severity, Status  # noqa: E402  # pylint: disable=import-error
from diagnostics.runner import ReadOnlyKubectl                     # noqa: E402  # pylint: disable=import-error
from diagnostics.renderers import ConsoleRenderer, JsonRenderer    # noqa: E402  # pylint: disable=import-error
from diagnostics.checks import ingress_nginx, milvus_pulsar, pod_health, cluster_autoscaler  # noqa: E402  # pylint: disable=import-error
from diagnostics.checks import alb_health, node_capacity, scheduling_constraints, endpoint_compare  # noqa: E402  # pylint: disable=import-error

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------
COMPONENT_NAME: Final[str] = "eks-diagnostics"

DEFAULT_NAMESPACES: Final[list[str]] = [
    "ingress-nginx",
    "milvus",
    "default",
    "kube-system",
]


# ---------------------------------------------------------------------------
# CLI argument parsing
# ---------------------------------------------------------------------------


def _parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="EKS Runtime Diagnostics — read-only cluster health checks",
    )
    parser.add_argument(
        "--environment",
        default=os.getenv("ENVIRONMENT_NAME", "unknown"),
        help="Target environment name (default: $ENVIRONMENT_NAME or 'unknown')",
    )
    parser.add_argument(
        "--region",
        default=os.getenv("REGION_NAME", "unknown"),
        help="AWS region (default: $REGION_NAME or 'unknown')",
    )
    parser.add_argument(
        "--namespaces",
        nargs="+",
        default=None,
        help="Kubernetes namespaces to scan (default: ingress-nginx milvus default kube-system)",
    )
    parser.add_argument(
        "--output",
        choices=["console", "json", "both"],
        default="both",
        help="Output format (default: both)",
    )
    parser.add_argument(
        "--json-path",
        default=None,
        help="Path to write JSON report file (default: auto-generated in script dir)",
    )
    parser.add_argument(
        "--include-events",
        action="store_true",
        default=False,
        help="Include recent Warning events summary (can be noisy)",
    )
    parser.add_argument(
        "--extra-urls",
        nargs="*",
        default=None,
        help="Additional URLs to probe for endpoint health checks",
    )
    parser.add_argument(
        "--reference-urls",
        nargs="*",
        default=None,
        help="Reference environment URLs for endpoint comparison (positional match with --extra-urls)",
    )
    return parser.parse_args()


# ---------------------------------------------------------------------------
# Main diagnostics logic
# ---------------------------------------------------------------------------


def run_diagnostics(
    args: argparse.Namespace,
    base: SanityBase,
    kctl: ReadOnlyKubectl,
    logger: logging.Logger,
) -> DiagnosticsReport:
    """Execute all diagnostic check modules and aggregate findings."""
    namespaces = args.namespaces or DEFAULT_NAMESPACES
    report = DiagnosticsReport(
        environment=args.environment,
        region=args.region,
        namespaces=namespaces,
    )

    logger.info("Starting EKS runtime diagnostics for %s (%s)", args.environment, args.region)
    logger.info("Target namespaces: %s", ", ".join(namespaces))

    def _safe_run(module_name: str, check_fn):
        """Run a check function, catch any exception and log it as a finding."""
        try:
            for f in check_fn():
                report.add(f)
        except Exception:
            logger.error("Check module '%s' failed:\n%s", module_name, traceback.format_exc())
            report.add(Finding(
                id=f"{module_name.upper()}-ERR",
                component=module_name,
                severity=Severity.WARN,
                status=Status.UNKNOWN,
                summary=f"Check module '{module_name}' failed with an unexpected error",
                evidence=traceback.format_exc()[-500:],
                recommendation="Review the diagnostics logs for the full traceback",
                commands_run=kctl.drain_commands_log(),
            ))

    # --- 1. Ingress-NGINX checks ----------------------------------------------
    nginx_ns = "ingress-nginx" if "ingress-nginx" in namespaces else None
    if nginx_ns:
        logger.info("Running ingress-nginx checks ...")
        _safe_run("ingress-nginx", lambda: ingress_nginx.run_checks(kctl, logger, namespace=nginx_ns))

    # --- 2. Milvus / Pulsar checks --------------------------------------------
    milvus_ns = "milvus" if "milvus" in namespaces else None
    if milvus_ns:
        logger.info("Running Milvus/Pulsar checks ...")
        _safe_run("milvus-pulsar", lambda: milvus_pulsar.run_checks(kctl, logger, namespace=milvus_ns))

    # --- 3. Generic pod-health across all namespaces --------------------------
    logger.info("Running pod-health checks across %d namespace(s) ...", len(namespaces))
    _safe_run("pod-health", lambda: pod_health.run_checks(kctl, logger, namespaces=namespaces, include_events=args.include_events))

    # --- 4. Cluster Autoscaler checks (kube-system) --------------------------
    if "kube-system" in namespaces:
        logger.info("Running cluster-autoscaler checks ...")
        _safe_run("cluster-autoscaler", lambda: cluster_autoscaler.run_checks(kctl, logger, namespace="kube-system"))

    # --- 5. ALB / NLB target health + CloudWatch metrics ----------------------
    logger.info("Running ALB/NLB health checks ...")
    _safe_run("alb-health", lambda: alb_health.run_checks(kctl, logger, namespaces=namespaces, region=args.region))

    # --- 6. Node capacity, conditions and pod distribution --------------------
    logger.info("Running node capacity checks ...")
    _safe_run("node-capacity", lambda: node_capacity.run_checks(kctl, logger, namespaces=namespaces))

    # --- 7. Scheduling constraints / MCP dependency analysis ------------------
    logger.info("Running scheduling constraints analysis ...")
    _safe_run("scheduling-constraints", lambda: scheduling_constraints.run_checks(kctl, logger, namespaces=namespaces))

    # --- 8. Public endpoint health probes -------------------------------------
    logger.info("Running endpoint health probes ...")
    _safe_run("endpoint-health", lambda: endpoint_compare.run_checks(
        kctl, logger,
        namespaces=namespaces,
        extra_urls=getattr(args, "extra_urls", None),
        reference_urls=getattr(args, "reference_urls", None),
    ))

    return report


# ---------------------------------------------------------------------------
# Entrypoint
# ---------------------------------------------------------------------------


def main() -> None:
    args = _parse_args()

    # Initialise SanityBase for logging infrastructure
    base = SanityBase(
        COMPONENT_NAME,
        endpoint="n/a",
        full_log_pattern="%s_diagnostics_details",
    )
    logger = base.logger
    k8s = base.k8s
    kctl = ReadOnlyKubectl(k8s, logger)

    base.context_info()

    try:
        report = run_diagnostics(args, base, kctl, logger)
    except Exception:
        logger.error("Diagnostics script failed:\n%s", traceback.format_exc())
        sys.exit(2)

    # --- Render output --------------------------------------------------------
    output_mode = args.output

    if output_mode in ("console", "both"):
        ConsoleRenderer(logger).render(report)

    if output_mode in ("json", "both"):
        json_path = args.json_path or str(
            _SCRIPTS_DIR / f"eks_diagnostics_{args.environment}.json"
        )
        payload = JsonRenderer().render(report, path=json_path)
        logger.info("JSON report written to: %s", json_path)
        if output_mode == "json":
            print(payload)

    # --- Exit code policy -----------------------------------------------------
    exit_code = report.exit_code()
    logger.info(
        "Diagnostics complete — %d finding(s): %d critical, %d warn, %d info — exit code %d",
        len(report.findings),
        report.critical_count(),
        report.warn_count(),
        report.info_count(),
        exit_code,
    )
    sys.exit(exit_code)


if __name__ == "__main__":
    main()
