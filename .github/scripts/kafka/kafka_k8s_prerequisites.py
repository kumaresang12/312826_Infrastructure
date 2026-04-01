"""Kafka Kubernetes prerequisites check.

This script validates Kafka Kubernetes-level readiness before the existing
Kafka smoke/sanity flow starts.

Validated prerequisites:
1. Required env/SSM config can be resolved
2. Kafka namespace exists
3. Kafka bootstrap service exists
4. Kafka bootstrap service exposes port 9092
5. Kafka bootstrap service has endpoints
6. At least one Kafka broker pod is discoverable
7. Selected broker pod is Ready

The script is intentionally Kubernetes-focused only.
It does not create topics, produce/consume messages, or validate TopicOperator.
"""

# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import os                           # noqa: E402  # pylint: disable=wrong-import-position
import re                           # noqa: E402  # pylint: disable=wrong-import-position
import subprocess                   # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final            # noqa: E402  # pylint: disable=wrong-import-position

from utilities.utility import mask_sensitive_data   # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.sanity_base import SanityBase        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error


# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
ENVIRONMENT_NAME: Final[str] = os.getenv("ENVIRONMENT_NAME", "")
REGION_NAME: Final[str] = os.getenv("REGION_NAME", "")

KAFKA_BOOTSTRAP_SERVERS: Final[str] = os.getenv("KAFKA_BOOTSTRAP_SERVERS", "")
KAFKA_NAMESPACE: Final[str] = os.getenv("KAFKA_NAMESPACE", "")
KAFKA_BROKER_READY_TIMEOUT: Final[int] = int(os.getenv("KAFKA_BROKER_READY_TIMEOUT", "900"))

SSM_PREFIX: Final[str] = f"/{ENVIRONMENT_NAME}/riai/kafka"
SSM_BOOTSTRAP: Final[str] = f"{SSM_PREFIX}/bootstrap_servers"
SSM_NAMESPACE: Final[str] = f"{SSM_PREFIX}/namespace"

COMPONENT_NAME: Final[str] = "kafka"

DEFAULT_TIMEOUT_SECONDS: Final[int] = 30

_base: SanityBase = SanityBase(
    COMPONENT_NAME,
    KAFKA_BOOTSTRAP_SERVERS or "(from SSM)",
    full_log_pattern="%s_k8s_prerequisites",
)

COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results
k8s = _base.k8s

_state: dict = {
    "namespace": "",
    "bootstrap": "",
    "bootstrap_service": "",
    "strimzi_cluster": "",
    "broker_pods": [],
    "selected_broker_pod": "",
}


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
def _derive_bootstrap_service_name(bootstrap: str) -> str:
    host = bootstrap.split(":")[0]
    return host.split(".")[0]


def _derive_cluster_name(bootstrap: str) -> str:
    svc = _derive_bootstrap_service_name(bootstrap)

    if svc.endswith("-kafka-bootstrap"):
        return svc[: -len("-kafka-bootstrap")]
    if svc.endswith("-bootstrap"):
        return svc[: -len("-bootstrap")]
    return svc


def _dump_diagnostics(namespace: str) -> None:
    """Dump Kubernetes diagnostics similar to other sanity scripts."""
    logger.info("Collecting diagnostics for namespace '%s'...", namespace)
    diagnostics = k8s.collect_basic_diagnostics(namespace)

    for section, payload in diagnostics.items():
        logger.info("=== %s ===", section.upper())
        logger.info("Return code: %s", payload.get("returncode"))
        if payload.get("stdout"):
            logger.info("%s", payload["stdout"])
        if payload.get("stderr"):
            logger.info("stderr: %s", payload["stderr"])


def _split_non_empty_lines(text: str) -> list[str]:
    return [line.strip() for line in (text or "").splitlines() if line.strip()]


def _kubectl_jsonpath(*args: str) -> subprocess.CompletedProcess[str]:
    return k8s.kubectl(*args, timeout=DEFAULT_TIMEOUT_SECONDS, check=False)


def _get_service_ports(namespace: str, service_name: str) -> list[str]:
    result = _kubectl_jsonpath(
        "get",
        "svc",
        "-n",
        namespace,
        service_name,
        "-o",
        'jsonpath={range .spec.ports[*]}{.port}{"\\n"}{end}',
    )

    if result.returncode != 0:
        return []

    return _split_non_empty_lines(result.stdout or "")


def _get_service_endpoints(namespace: str, service_name: str) -> tuple[list[str], list[str]]:
    """Return endpoint addresses and ports for a service.

    First tries Endpoints, then falls back to EndpointSlices.
    """
    addresses: list[str] = []
    ports: list[str] = []

    endpoints_addr = _kubectl_jsonpath(
        "get",
        "endpoints",
        "-n",
        namespace,
        service_name,
        "-o",
        'jsonpath={range .subsets[*].addresses[*]}{.ip}{"\\n"}{end}',
    )
    endpoints_ports = _kubectl_jsonpath(
        "get",
        "endpoints",
        "-n",
        namespace,
        service_name,
        "-o",
        'jsonpath={range .subsets[*].ports[*]}{.port}{"\\n"}{end}',
    )

    if endpoints_addr.returncode == 0:
        addresses = _split_non_empty_lines(endpoints_addr.stdout or "")
    if endpoints_ports.returncode == 0:
        ports = _split_non_empty_lines(endpoints_ports.stdout or "")

    if addresses and ports:
        return addresses, ports

    slice_addr = _kubectl_jsonpath(
        "get",
        "endpointslice",
        "-n",
        namespace,
        "-l",
        f"kubernetes.io/service-name={service_name}",
        "-o",
        'jsonpath={range .items[*].endpoints[*].addresses[*]}{.}{"\\n"}{end}',
    )
    slice_ports = _kubectl_jsonpath(
        "get",
        "endpointslice",
        "-n",
        namespace,
        "-l",
        f"kubernetes.io/service-name={service_name}",
        "-o",
        'jsonpath={range .items[*].ports[*]}{.port}{"\\n"}{end}',
    )

    if not addresses and slice_addr.returncode == 0:
        addresses = _split_non_empty_lines(slice_addr.stdout or "")
    if not ports and slice_ports.returncode == 0:
        ports = _split_non_empty_lines(slice_ports.stdout or "")

    return addresses, ports


def _log_test_config() -> None:
    lines = [
        "=== Used Kafka Kubernetes prerequisites configuration ===",
        f"Environment: {ENVIRONMENT_NAME or '(not set)'}",
        f"Region: {REGION_NAME or '(not set)'}",
        f"Namespace: {_state.get('namespace') or '(not resolved)'}",
        f"Bootstrap: {_state.get('bootstrap') or '(not resolved)'}",
        f"Bootstrap service: {_state.get('bootstrap_service') or '(not resolved)'}",
        f"Strimzi cluster: {_state.get('strimzi_cluster') or '(not resolved)'}",
        f"Broker pods: {', '.join(_state.get('broker_pods') or []) or '(none found)'}",
        f"Selected broker pod: {_state.get('selected_broker_pod') or '(not selected)'}",
    ]
    logger.info("\n".join(lines))


# ---------------------------------------------------------------------------
# Check functions
# ---------------------------------------------------------------------------
def check_prerequisites() -> bool:
    """Resolve required Kafka config from env/SSM."""
    function_name: Final[str] = "Prerequisites"

    logger.info("===> Checking %s prerequisites <===", COMPONENT_NAME_FRIENDLY)

    if not ENVIRONMENT_NAME:
        results.add_failed(function_name, "ENVIRONMENT_NAME is required but not set")
        return False

    if not REGION_NAME:
        results.add_failed(function_name, "REGION_NAME is required but not set")
        return False

    try:
        bootstrap = KAFKA_BOOTSTRAP_SERVERS
        namespace = KAFKA_NAMESPACE

        if not bootstrap:
            logger.info("Reading bootstrap servers from SSM: %s", SSM_BOOTSTRAP)
            bootstrap = k8s.read_env_parameter(SSM_BOOTSTRAP, REGION_NAME)

        if not namespace:
            logger.info("Reading namespace from SSM: %s", SSM_NAMESPACE)
            namespace = k8s.read_env_parameter(SSM_NAMESPACE, REGION_NAME)

        if not bootstrap:
            results.add_failed(function_name, "KAFKA_BOOTSTRAP_SERVERS is empty (env and SSM)")
            return False

        if not namespace:
            results.add_failed(function_name, "KAFKA_NAMESPACE is empty (env and SSM)")
            return False

        bootstrap_service = _derive_bootstrap_service_name(bootstrap)
        cluster = _derive_cluster_name(bootstrap)

        _state["namespace"] = namespace
        _state["bootstrap"] = bootstrap
        _state["bootstrap_service"] = bootstrap_service
        _state["strimzi_cluster"] = cluster

        logger.debug("Environment: %s", ENVIRONMENT_NAME)
        logger.debug("Kafka namespace: %s", namespace)
        logger.debug("Kafka bootstrap: %s", bootstrap)
        logger.debug("Bootstrap service: %s", bootstrap_service)
        logger.debug("Derived Strimzi cluster: %s", cluster)

        results.add_passed(
            function_name,
            f"namespace={namespace}, bootstrap_service={bootstrap_service}, cluster={cluster}",
        )
        return True

    except subprocess.CalledProcessError as exc:
        error_msg = mask_sensitive_data(exc.stderr or str(exc))
        results.add_failed(function_name, f"SSM lookup failed: {error_msg}")
        return False
    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        return False


def check_namespace() -> bool:
    function_name: Final[str] = "Namespace Check"
    namespace = _state["namespace"]

    logger.info("===> Checking namespace '%s' exists <===", namespace)

    try:
        if not k8s.namespace_exists(namespace):
            results.add_failed(function_name, f"namespace '{namespace}' not found")
            _dump_diagnostics(namespace)
            return False

        services_text = k8s.list_services_text(namespace)
        if services_text:
            logger.debug("Services in namespace '%s':\n%s", namespace, services_text)

        results.add_passed(function_name)
        return True

    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        _dump_diagnostics(namespace)
        return False


def check_bootstrap_service() -> bool:
    function_name: Final[str] = "Bootstrap Service Check"
    namespace = _state["namespace"]
    service_name = _state["bootstrap_service"]

    logger.info("===> Checking bootstrap service '%s' exists <===", service_name)

    try:
        svc_result = _kubectl_jsonpath(
            "get",
            "svc",
            "-n",
            namespace,
            service_name,
            "-o",
            "jsonpath={.metadata.name}",
        )

        if svc_result.returncode != 0 or (svc_result.stdout or "").strip() != service_name:
            stderr = (svc_result.stderr or "").strip()
            stdout = (svc_result.stdout or "").strip()
            details = stderr or stdout or f"service '{service_name}' not found"
            results.add_failed(function_name, details)
            _dump_diagnostics(namespace)
            return False

        ports = _get_service_ports(namespace, service_name)
        logger.debug("Bootstrap service ports: %s", ports)

        if not ports:
            results.add_failed(function_name, f"service '{service_name}' has no ports")
            _dump_diagnostics(namespace)
            return False

        if "9092" not in ports:
            results.add_failed(
                function_name,
                f"service '{service_name}' does not expose port 9092 (ports={ports})",
            )
            _dump_diagnostics(namespace)
            return False

        results.add_passed(function_name, f"service={service_name}, ports={ports}")
        return True

    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        _dump_diagnostics(namespace)
        return False


def check_bootstrap_endpoints() -> bool:
    function_name: Final[str] = "Bootstrap Endpoints Check"
    namespace = _state["namespace"]
    service_name = _state["bootstrap_service"]

    logger.info("===> Checking bootstrap service '%s' has endpoints <===", service_name)

    try:
        addresses, ports = _get_service_endpoints(namespace, service_name)

        logger.debug("Bootstrap service endpoints addresses: %s", addresses)
        logger.debug("Bootstrap service endpoints ports: %s", ports)

        if not addresses:
            results.add_failed(function_name, f"service '{service_name}' has no endpoint addresses")
            _dump_diagnostics(namespace)
            return False

        if not ports:
            results.add_failed(function_name, f"service '{service_name}' has no endpoint ports")
            _dump_diagnostics(namespace)
            return False

        if "9092" not in ports:
            results.add_failed(
                function_name,
                f"service '{service_name}' endpoints do not expose port 9092 (ports={ports})",
            )
            _dump_diagnostics(namespace)
            return False

        results.add_passed(
            function_name,
            f"service={service_name}, endpoint_count={len(addresses)}, ports={ports}",
        )
        return True

    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        _dump_diagnostics(namespace)
        return False


def check_broker_discovery() -> bool:
    function_name: Final[str] = "Broker Discovery"
    namespace = _state["namespace"]
    cluster = _state["strimzi_cluster"]

    logger.info("===> Discovering %s broker pods in namespace '%s' <===", COMPONENT_NAME_FRIENDLY, namespace)

    try:
        all_pods = k8s.list_pods_jsonpath(namespace)

        broker_patterns = [rf"^{re.escape(cluster)}-(brokers|kafka-brokers|kafka)-"]
        broker_pods = [pod for pod in all_pods if any(re.search(pattern, pod) for pattern in broker_patterns)]

        if not broker_pods:
            logger.debug("No pods matched broker patterns; falling back to generic 'kafka' search")
            broker_pods = [pod for pod in all_pods if "kafka" in pod.lower() and "operator" not in pod.lower()]

        if not broker_pods:
            results.add_failed(function_name, f"no Kafka broker pods found in namespace '{namespace}'")
            _dump_diagnostics(namespace)
            return False

        preferred_candidates = [
            f"{cluster}-brokers-0",
            f"{cluster}-kafka-brokers-0",
            f"{cluster}-kafka-0",
        ]
        selected = next((candidate for candidate in preferred_candidates if candidate in broker_pods), broker_pods[0])

        _state["broker_pods"] = broker_pods
        _state["selected_broker_pod"] = selected

        logger.debug("Found broker pods: %s", broker_pods)
        logger.debug("Selected broker pod: %s", selected)

        results.add_passed(
            function_name,
            f"broker_count={len(broker_pods)}, selected_broker={selected}",
        )
        return True

    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        _dump_diagnostics(namespace)
        return False


def check_broker_readiness() -> bool:
    function_name: Final[str] = "Broker Readiness"
    namespace = _state["namespace"]
    pod = _state["selected_broker_pod"]

    logger.info("===> Waiting for broker pod '%s' to be Ready <===", pod)

    try:
        if not k8s.wait_for_pod_ready(namespace, pod, timeout_seconds=KAFKA_BROKER_READY_TIMEOUT):
            results.add_failed(function_name, f"pod '{pod}' not ready within {KAFKA_BROKER_READY_TIMEOUT}s")
            _dump_diagnostics(namespace)
            return False

        results.add_passed(function_name, f"selected_broker={pod}")
        return True

    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        _dump_diagnostics(namespace)
        return False


# ---------------------------------------------------------------------------
# Main entry point
# ---------------------------------------------------------------------------
def kafka_k8s_prerequisites_main() -> None:
    _base.context_info()

    steps = [
        ("Prerequisites", check_prerequisites),
        ("Namespace Check", check_namespace),
        ("Bootstrap Service Check", check_bootstrap_service),
        ("Bootstrap Endpoints Check", check_bootstrap_endpoints),
        ("Broker Discovery", check_broker_discovery),
        ("Broker Readiness", check_broker_readiness),
    ]

    try:
        for idx, (step_name, step_fn) in enumerate(steps):
            if not step_fn():
                for skip_name, _ in steps[idx + 1:]:
                    results.add_skipped(skip_name, f"Skipped because prerequisite step '{step_name}' failed")
                return
    finally:
        _log_test_config()
        results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(kafka_k8s_prerequisites_main))