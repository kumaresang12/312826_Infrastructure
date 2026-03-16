"""Minimal Kafka sanity script (smoke test).

Part of the Kafka installation workflow.

This version validates Kafka via the engineering-style KafkaTopic /
TopicOperator path instead of creating topics directly via Kafka CLI.
It still uses Kafka CLI inside the broker pod for runtime verification
(describe / produce / consume), but topic creation itself now goes
through a Strimzi KafkaTopic manifest.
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
import time                         # noqa: E402  # pylint: disable=wrong-import-position
from typing import Callable, Final  # noqa: E402  # pylint: disable=wrong-import-position

from utilities.utility import mask_sensitive_data                           # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.sanity_base import SanityBase                                # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.kubernetes_command_helpers import KubernetesCommandHelpers   # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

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

_base: SanityBase = SanityBase(
    COMPONENT_NAME,
    KAFKA_BOOTSTRAP_SERVERS or "(from SSM)",
    full_log_pattern="%s_smoke_test",
)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results

k8s = KubernetesCommandHelpers(logger)

"""Internal state for sharing data between steps without a more complex structure."""
_state: dict = {
    "namespace": "",
    "bootstrap": "",
    "broker_pod": "",
    "container": None,
    "kafka_bin": "",
    "topics_cmd": "",
    "producer_cmd": "",
    "consumer_cmd": "",
    "inpod_bootstrap": "",
    "shell": "bash",
    "strimzi_cluster": "",
    "broker_count": 1,
    "topic": "",
    "topic_resource_name": "",
    "topic_creation_mode": "",
    "expected_message": "",
}


# ---------------------------------------------------------------------------
# Log test config helper
# ---------------------------------------------------------------------------

def _log_test_config() -> None:
    lines = [
        "=== Used Kafka test configuration ===",
        f"Environment: {ENVIRONMENT_NAME or '(not set)'}",
        f"Region: {REGION_NAME or '(not set)'}",
        f"Namespace: {_state.get('namespace') or '(not resolved)'}",
        f"Bootstrap: {_state.get('bootstrap') or '(not resolved)'}",
        f"In-pod bootstrap: {_state.get('inpod_bootstrap') or '(not resolved)'}",
        f"Broker pod: {_state.get('broker_pod') or '(not resolved)'}",
        f"Container: {_state.get('container') or '(default container)'}",
        f"Shell: {_state.get('shell') or '(not resolved)'}",
        f"Kafka bin: {_state.get('kafka_bin') or '(not resolved)'}",
        f"Strimzi cluster: {_state.get('strimzi_cluster') or '(not resolved)'}",
        f"Topic: {_state.get('topic') or '(not created)'}",
        f"KafkaTopic resource: {_state.get('topic_resource_name') or '(not created)'}",
        f"Topic creation mode: {_state.get('topic_creation_mode') or '(not set)'}",
        f"Expected message: {_state.get('expected_message') or '(not produced)'}",
    ]

    logger.info("\n".join(lines))


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def _exec_in_broker_pod(cmd: str, *, timeout: int = 60, check: bool = True) -> subprocess.CompletedProcess[str]:
    """Execute command inside the selected Kafka broker pod."""
    return k8s.exec_in_pod(
        namespace=_state["namespace"],
        pod=_state["broker_pod"],
        container=_state["container"],
        shell=_state["shell"],
        command=cmd,
        timeout=timeout,
        check=check,
    )


def _dump_diagnostics(namespace: str) -> None:
    """Dump Kubernetes diagnostics similar to the old shell trap."""
    logger.info("Collecting diagnostics for namespace '%s'...", namespace)
    diagnostics = k8s.collect_basic_diagnostics(namespace)

    for section, payload in diagnostics.items():
        logger.info("=== %s ===", section.upper())
        logger.info("Return code: %s", payload.get("returncode"))
        if payload.get("stdout"):
            logger.info("%s", payload["stdout"])
        if payload.get("stderr"):
            logger.info("stderr: %s", payload["stderr"])


def _looks_like_expected_delete_failure(text: str) -> bool:
    """Return True if the delete output indicates the topic is already gone or being removed."""
    lowered = text.lower()
    expected_patterns = [
        "unknown topic or partition",
        "does not exist",
        "not found",
        "marked for deletion",
        "this server does not host this topic-partition",
        "does not exist as expected",
    ]
    return any(pattern in lowered for pattern in expected_patterns)


# ==========================================================================
# Check functions
# ==========================================================================

def check_prerequisites() -> bool:
    """Check that required variables are set and read missing Kafka config from SSM if needed."""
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
            bootstrap = k8s.read_aws_ssm_parameter(SSM_BOOTSTRAP, REGION_NAME)

        if not namespace:
            logger.info("Reading namespace from SSM: %s", SSM_NAMESPACE)
            namespace = k8s.read_aws_ssm_parameter(SSM_NAMESPACE, REGION_NAME)

        if not bootstrap:
            results.add_failed(function_name, "KAFKA_BOOTSTRAP_SERVERS is empty (env and SSM)")
            return False

        if not namespace:
            results.add_failed(function_name, "KAFKA_NAMESPACE is empty (env and SSM)")
            return False

        _state["namespace"] = namespace
        _state["bootstrap"] = bootstrap

        host = bootstrap.split(":")[0]
        svc = host.split(".")[0]

        if svc.endswith("-kafka-bootstrap"):
            cluster = svc[: -len("-kafka-bootstrap")]
        elif svc.endswith("-bootstrap"):
            cluster = svc[: -len("-bootstrap")]
        else:
            cluster = svc

        _state["strimzi_cluster"] = cluster

        logger.debug("Environment: %s", ENVIRONMENT_NAME)
        logger.debug("Kafka namespace: %s", namespace)
        logger.debug("Kafka bootstrap: %s", bootstrap)
        logger.debug("Derived Strimzi cluster: %s", cluster)

        logger.debug("--> %s prerequisites check passed successfully!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(function_name, f"namespace={namespace}, cluster={cluster}")
        return True

    except subprocess.CalledProcessError as exc:
        error_msg = mask_sensitive_data(exc.stderr or str(exc))
        results.add_failed(function_name, f"SSM lookup failed: {error_msg}")
        return False
    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        return False


def check_namespace() -> bool:
    """Check that the specified Kubernetes namespace exists and is accessible."""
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

        logger.debug("--> %s namespace check passed successfully!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(function_name)
        return True

    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        _dump_diagnostics(namespace)
        return False


def check_broker_discovery() -> bool:
    """Check that Kafka broker pods can be discovered in the namespace."""
    function_name: Final[str] = "Broker Discovery"
    namespace = _state["namespace"]
    cluster = _state["strimzi_cluster"]

    logger.info("===> Discovering %s broker pods in namespace '%s' <===", COMPONENT_NAME_FRIENDLY, namespace)

    try:
        all_pods = k8s.list_pods_jsonpath(namespace)

        broker_patterns = [
            rf"^{re.escape(cluster)}-(brokers|kafka-brokers|kafka)-",
        ]
        broker_pods = [pod for pod in all_pods if any(re.search(pattern, pod) for pattern in broker_patterns)]

        if not broker_pods:
            logger.debug("No pods matched broker patterns; falling back to generic 'kafka' search")
            broker_pods = [pod for pod in all_pods if "kafka" in pod.lower() and "operator" not in pod.lower()]

        if not broker_pods:
            results.add_failed(function_name, f"no Kafka pods found in namespace '{namespace}'")
            _dump_diagnostics(namespace)
            return False

        logger.debug("Found broker pods: %s", broker_pods)

        preferred_candidates = [
            f"{cluster}-brokers-0",
            f"{cluster}-kafka-brokers-0",
            f"{cluster}-kafka-0",
        ]

        selected = next((candidate for candidate in preferred_candidates if candidate in broker_pods), broker_pods[0])

        _state["broker_pod"] = selected
        _state["broker_count"] = len(broker_pods)

        logger.debug("Using broker pod: %s", selected)
        logger.debug("--> %s broker discovery passed successfully!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(function_name, f"selected broker pod={selected}")
        return True

    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        _dump_diagnostics(namespace)
        return False


def check_broker_readiness() -> bool:
    """Check that selected broker pod is Ready and determine shell/container context."""
    function_name: Final[str] = "Broker Readiness"
    namespace = _state["namespace"]
    pod = _state["broker_pod"]

    logger.info("===> Waiting for broker pod '%s' to be Ready <===", pod)

    try:
        if not k8s.wait_for_pod_ready(namespace, pod, timeout_seconds=KAFKA_BROKER_READY_TIMEOUT):
            results.add_failed(function_name, f"pod '{pod}' not ready within {KAFKA_BROKER_READY_TIMEOUT}s")
            _dump_diagnostics(namespace)
            return False

        containers = k8s.get_pod_containers(namespace, pod)
        if "kafka" in containers:
            _state["container"] = "kafka"
            logger.debug("Using container 'kafka' inside pod")
        else:
            logger.debug("Available containers: %s (using default container)", containers)

        _state["shell"] = k8s.detect_available_shell(
            namespace=namespace,
            pod=pod,
            container=_state["container"],
        )

        logger.debug("Using shell inside pod: %s", _state["shell"])
        logger.debug("--> %s broker readiness check passed successfully!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(function_name, f"shell={_state['shell']}")
        return True

    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        _dump_diagnostics(namespace)
        return False


def check_kafka_cli() -> bool:
    """Check that Kafka CLI tools are present in the broker pod and resolve their paths."""
    function_name: Final[str] = "Kafka CLI Detection"

    logger.info("===> Detecting Kafka CLI path inside broker pod <===")

    detect_script = (
        "for d in /opt/kafka/bin /opt/bitnami/kafka/bin /usr/bin /bin; do "
        "if [ -x \"$d/kafka-topics.sh\" ] || [ -x \"$d/kafka-topics\" ]; then "
        "echo \"$d\"; exit 0; fi; done; exit 1"
    )

    try:
        result = _exec_in_broker_pod(detect_script, timeout=30, check=False)
        kafka_bin = (result.stdout or "").strip()

        if result.returncode != 0 or not kafka_bin:
            results.add_failed(function_name, "could not find Kafka CLI inside broker pod")
            _dump_diagnostics(_state["namespace"])
            return False

        _state["kafka_bin"] = kafka_bin
        logger.debug("Kafka CLI directory: %s", kafka_bin)

        commands = [
            ("topics_cmd", "kafka-topics"),
            ("producer_cmd", "kafka-console-producer"),
            ("consumer_cmd", "kafka-console-consumer"),
        ]

        for key, name in commands:
            sh_path = f"{kafka_bin}/{name}.sh"
            bare_path = f"{kafka_bin}/{name}"
            check_result = _exec_in_broker_pod(
                f"[ -x '{sh_path}' ] && echo sh || echo bare",
                timeout=10,
                check=False,
            )
            _state[key] = sh_path if "sh" in (check_result.stdout or "") else bare_path
            logger.debug("%s -> %s", key, _state[key])

        logger.debug("--> %s Kafka CLI detection passed successfully!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(function_name, f"cli directory={kafka_bin}")
        return True

    except subprocess.CalledProcessError as exc:
        error_msg = mask_sensitive_data(exc.stderr or str(exc))
        results.add_failed(function_name, f"CLI detection failed: {error_msg}")
        _dump_diagnostics(_state["namespace"])
        return False
    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        _dump_diagnostics(_state["namespace"])
        return False


def check_bootstrap_connectivity() -> bool:
    """Check that a working Kafka bootstrap endpoint can be reached from inside the broker pod."""
    function_name: Final[str] = "Bootstrap Connectivity"
    topics_cmd = _state["topics_cmd"]
    bootstrap_hp = _state["bootstrap"]

    logger.info("===> Selecting a working bootstrap server <===")

    candidates: list[str] = ["localhost:9092", "127.0.0.1:9092"]

    try:
        ip_result = _exec_in_broker_pod("hostname -i | awk '{print $1}'", timeout=10, check=False)
        pod_ip = (ip_result.stdout or "").strip().replace("\r", "")
        if pod_ip:
            candidates.append(f"{pod_ip}:9092")
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
        pass

    candidates.append(bootstrap_hp)

    for candidate in candidates:
        logger.debug("Trying bootstrap candidate: %s", candidate)
        try:
            result = _exec_in_broker_pod(
                f"{topics_cmd} --bootstrap-server '{candidate}' --list >/dev/null 2>&1",
                timeout=30,
                check=False,
            )
            if result.returncode == 0:
                _state["inpod_bootstrap"] = candidate
                logger.debug("Using in-pod bootstrap: %s", candidate)
                logger.debug("--> %s bootstrap connectivity check passed successfully!", COMPONENT_NAME_FRIENDLY)
                results.add_passed(function_name, f"working bootstrap={candidate}")
                return True
        except (subprocess.TimeoutExpired, OSError):
            continue

    results.add_failed(
        function_name,
        f"could not connect with any bootstrap candidate: {candidates}. "
        "This may indicate TLS/SASL-only listeners.",
    )
    return False


def check_kafkatopic_operator_path() -> bool:
    """Create a topic via KafkaTopic manifest and verify TopicOperator reconciliation."""
    function_name: Final[str] = "KafkaTopic / TopicOperator"
    namespace = _state["namespace"]
    cluster = _state["strimzi_cluster"]
    bootstrap = _state["inpod_bootstrap"]
    topics_cmd = _state["topics_cmd"]

    logger.info("===> Validating KafkaTopic / TopicOperator path <===")

    try:
        crd_result = k8s.kubectl(
            "get",
            "crd",
            "kafkatopics.kafka.strimzi.io",
            timeout=30,
            check=False,
        )

        crd_stdout = mask_sensitive_data((crd_result.stdout or "").strip())
        crd_stderr = mask_sensitive_data((crd_result.stderr or "").strip())

        logger.debug("KafkaTopic CRD check return code: %s", crd_result.returncode)
        if crd_stdout:
            logger.debug("KafkaTopic CRD stdout: %s", crd_stdout)
        if crd_stderr:
            logger.debug("KafkaTopic CRD stderr: %s", crd_stderr)

        if crd_result.returncode != 0:
            results.add_failed(function_name, "KafkaTopic CRD 'kafkatopics.kafka.strimzi.io' not found")
            return False

        run_id = os.getenv("GITHUB_RUN_ID", "manual")
        topic = f"smoke-{run_id}-{int(time.time())}"
        resource_name = topic

        _state["topic"] = topic
        _state["topic_resource_name"] = resource_name
        _state["topic_creation_mode"] = "KafkaTopic manifest"

        manifest = f"""apiVersion: kafka.strimzi.io/v1
kind: KafkaTopic
metadata:
  name: {resource_name}
  namespace: {namespace}
  labels:
    strimzi.io/cluster: {cluster}
spec:
  topicName: {topic}
  partitions: 1
  replicas: 1
  config:
    retention.ms: 600000
"""

        logger.debug("KafkaTopic manifest to apply:\n%s", mask_sensitive_data(manifest))

        apply_cmd = f"""cat <<'EOF' | kubectl apply -f -
{manifest}
EOF"""

        apply_result = k8s.run(
            ["bash", "-lc", apply_cmd],
            timeout=60,
            check=False,
        )

        apply_stdout = mask_sensitive_data((apply_result.stdout or "").strip())
        apply_stderr = mask_sensitive_data((apply_result.stderr or "").strip())

        logger.debug("KafkaTopic apply return code: %s", apply_result.returncode)
        if apply_stdout:
            logger.debug("KafkaTopic apply stdout: %s", apply_stdout)
        if apply_stderr:
            logger.debug("KafkaTopic apply stderr: %s", apply_stderr)

        if apply_result.returncode != 0:
            details = apply_stderr or apply_stdout or f"kubectl apply returned code {apply_result.returncode}"
            results.add_failed(function_name, details)
            return False

        logger.info("Waiting for TopicOperator reconciliation for topic '%s'...", topic)

        deadline = time.time() + 120
        last_resource_stdout = ""
        last_resource_stderr = ""
        last_describe_stdout = ""
        last_describe_stderr = ""

        attempt = 0
        while time.time() < deadline:
            attempt += 1
            logger.debug("KafkaTopic reconciliation attempt %d...", attempt)

            resource_result = k8s.kubectl(
                "get",
                "kafkatopic",
                "-n",
                namespace,
                resource_name,
                "-o",
                "yaml",
                timeout=30,
                check=False,
            )

            resource_stdout = mask_sensitive_data((resource_result.stdout or "").strip())
            resource_stderr = mask_sensitive_data((resource_result.stderr or "").strip())

            if resource_stdout:
                last_resource_stdout = resource_stdout
            if resource_stderr:
                last_resource_stderr = resource_stderr

            describe_result = _exec_in_broker_pod(
                f"{topics_cmd} --bootstrap-server '{bootstrap}' --describe --topic '{topic}'",
                timeout=20,
                check=False,
            )

            describe_stdout_raw = (describe_result.stdout or "").strip()
            describe_stderr_raw = (describe_result.stderr or "").strip()

            describe_stdout = mask_sensitive_data(describe_stdout_raw)
            describe_stderr = mask_sensitive_data(describe_stderr_raw)

            if describe_stdout:
                last_describe_stdout = describe_stdout
            if describe_stderr:
                last_describe_stderr = describe_stderr

            logger.debug("Describe return code (attempt %d): %s", attempt, describe_result.returncode)

            if describe_result.returncode == 0 and describe_stdout_raw:
                if last_resource_stdout:
                    logger.debug("KafkaTopic resource after apply:\n%s", last_resource_stdout)
                if last_resource_stderr:
                    logger.debug("KafkaTopic resource stderr after apply:\n%s", last_resource_stderr)
                logger.debug("Runtime topic config after reconciliation:\n%s", describe_stdout)
                logger.debug("--> %s KafkaTopic / TopicOperator check passed successfully!", COMPONENT_NAME_FRIENDLY)
                results.add_passed(
                    function_name,
                    f"topic={topic}, resource={resource_name}, mode=KafkaTopic manifest",
                )
                return True

            time.sleep(10)

        if last_resource_stdout:
            logger.debug("Last KafkaTopic resource state before failure:\n%s", last_resource_stdout)
        if last_resource_stderr:
            logger.debug("Last KafkaTopic resource stderr before failure:\n%s", last_resource_stderr)
        if last_describe_stdout:
            logger.debug("Last topic describe output before failure:\n%s", last_describe_stdout)
        if last_describe_stderr:
            logger.debug("Last topic describe stderr before failure:\n%s", last_describe_stderr)

        results.add_failed(
            function_name,
            f"topic '{topic}' was not reconciled via KafkaTopic within timeout",
        )
        return False

    except subprocess.CalledProcessError as exc:
        error_msg = mask_sensitive_data(exc.stderr or str(exc))
        results.add_failed(function_name, f"KafkaTopic validation failed: {error_msg}")
        return False
    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        return False


def check_produce_message() -> bool:
    """Check that a message can be produced to the temporary topic."""
    function_name: Final[str] = "Produce Message"
    producer_cmd = _state["producer_cmd"]
    bootstrap = _state["inpod_bootstrap"]
    topic = _state["topic"]

    run_id = os.getenv("GITHUB_RUN_ID", "manual")
    message = f"msg-{run_id}-{int(time.time())}"
    _state["expected_message"] = message

    logger.info("===> Producing message '%s' to topic '%s' <===", message, topic)

    exec_cmd = (
        f"printf '%s\\n' '{message}' | {producer_cmd} "
        f"--bootstrap-server '{bootstrap}' --topic '{topic}' "
        f"--command-property acks=1"
    )

    logger.debug("Executing produce command in broker pod: %s", exec_cmd)
    logger.debug(
        "Produce context: namespace=%s, pod=%s, container=%s, bootstrap=%s",
        _state["namespace"],
        _state["broker_pod"],
        _state["container"],
        bootstrap,
    )

    try:
        result = _exec_in_broker_pod(
            exec_cmd,
            timeout=30,
            check=False,
        )

        stdout = mask_sensitive_data((result.stdout or "").strip())
        stderr = mask_sensitive_data((result.stderr or "").strip())

        logger.debug("Produce return code: %s", result.returncode)
        if stdout:
            logger.debug("Producer stdout: %s", stdout)
        if stderr:
            logger.debug("Producer stderr: %s", stderr)

        if result.returncode != 0:
            details = stderr or stdout or f"producer returned code {result.returncode}"
            results.add_failed(function_name, details)
            return False

        logger.debug("Produced message: '%s'", message)
        logger.debug("Expected message stored in state: '%s'", _state["expected_message"])
        logger.debug("--> %s produce message check passed successfully!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(function_name, f"message={message}")
        return True

    except subprocess.CalledProcessError as exc:
        error_msg = mask_sensitive_data(exc.stderr or str(exc))
        results.add_failed(function_name, f"producer failed: {error_msg}")
        return False
    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        return False


def check_consume_and_verify() -> bool:
    """Check that the produced message can be consumed and verified."""
    function_name: Final[str] = "Consume & Verify"
    consumer_cmd = _state["consumer_cmd"]
    bootstrap = _state["inpod_bootstrap"]
    topic = _state["topic"]
    expected = _state["expected_message"]

    logger.info("===> Consuming message from topic '%s' (partition=0, offset=0, timeout 30s) <===", topic)
    logger.debug("Expected message before consume: '%s'", expected)

    exec_cmd = (
        f"{consumer_cmd} --bootstrap-server '{bootstrap}' "
        f"--topic '{topic}' --partition 0 --offset 0 "
        f"--max-messages 1 --timeout-ms 30000"
    )

    logger.debug("Executing consume command in broker pod: %s", exec_cmd)
    logger.debug(
        "Consume context: namespace=%s, pod=%s, container=%s, bootstrap=%s",
        _state["namespace"],
        _state["broker_pod"],
        _state["container"],
        bootstrap,
    )

    try:
        result = _exec_in_broker_pod(
            exec_cmd,
            timeout=45,
            check=False,
        )

        raw_stdout = (result.stdout or "").strip().replace("\r", "")
        raw_stderr = (result.stderr or "").strip()

        masked_stdout = mask_sensitive_data(raw_stdout)
        masked_stderr = mask_sensitive_data(raw_stderr)
        masked_expected = mask_sensitive_data(expected)

        logger.debug("Consume return code: %s", result.returncode)
        if masked_stdout:
            logger.debug("Consumer stdout: %s", masked_stdout)
        if masked_stderr:
            logger.debug("Consumer stderr: %s", masked_stderr)

        if result.returncode != 0:
            details = masked_stderr or masked_stdout or f"consumer returned code {result.returncode}"
            results.add_failed(function_name, details)
            return False

        logger.debug("Consumed message: '%s'", masked_stdout)

        if raw_stdout == expected:
            logger.debug("Consumed message matches expected message.")
            logger.debug("Expected: '%s'", masked_expected)
            logger.debug("Received: '%s'", masked_stdout)
            logger.debug("--> %s consume & verify check passed successfully!", COMPONENT_NAME_FRIENDLY)
            results.add_passed(function_name, "message matched")
            return True

        logger.debug("Consumed message does NOT match expected message.")
        logger.debug("Expected: '%s'", masked_expected)
        logger.debug("Received: '%s'", masked_stdout)
        results.add_failed(function_name, f"expected '{masked_expected}', got '{masked_stdout}'")
        return False

    except subprocess.CalledProcessError as exc:
        error_msg = mask_sensitive_data(exc.stderr or str(exc))
        results.add_failed(function_name, f"consumer failed: {error_msg}")
        return False
    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        return False


def cleanup_topic() -> bool:
    """Best-effort cleanup of temporary KafkaTopic resource and Kafka topic."""
    function_name: Final[str] = "Topic Cleanup"

    namespace = _state.get("namespace")
    topic = _state.get("topic")
    topic_resource_name = _state.get("topic_resource_name")
    bootstrap = _state.get("inpod_bootstrap")
    topics_cmd = _state.get("topics_cmd")

    logger.info("===> Cleaning up Kafka topic resources <===")

    cleanup_ok = True
    cleanup_notes: list[str] = []

    try:
        if topic_resource_name and namespace:
            logger.debug(
                "Deleting KafkaTopic resource '%s' from namespace '%s'...",
                topic_resource_name,
                namespace,
            )
            resource_delete_result = k8s.kubectl(
                "delete",
                "kafkatopic",
                "-n",
                namespace,
                topic_resource_name,
                "--ignore-not-found=true",
                timeout=30,
                check=False,
            )

            resource_delete_stdout = mask_sensitive_data((resource_delete_result.stdout or "").strip())
            resource_delete_stderr = mask_sensitive_data((resource_delete_result.stderr or "").strip())

            logger.debug("KafkaTopic delete return code: %s", resource_delete_result.returncode)
            if resource_delete_stdout:
                logger.debug("KafkaTopic delete stdout: %s", resource_delete_stdout)
            if resource_delete_stderr:
                logger.debug("KafkaTopic delete stderr: %s", resource_delete_stderr)

            if resource_delete_result.returncode == 0:
                cleanup_notes.append(f"kafkatopic={topic_resource_name}")
            else:
                cleanup_ok = False

        if topic and bootstrap and topics_cmd:
            logger.debug("Deleting Kafka topic '%s' via broker CLI...", topic)

            topic_delete_result = _exec_in_broker_pod(
                f"{topics_cmd} --bootstrap-server '{bootstrap}' --delete --topic '{topic}'",
                timeout=30,
                check=False,
            )

            topic_delete_stdout_raw = (topic_delete_result.stdout or "").strip()
            topic_delete_stderr_raw = (topic_delete_result.stderr or "").strip()

            topic_delete_stdout = mask_sensitive_data(topic_delete_stdout_raw)
            topic_delete_stderr = mask_sensitive_data(topic_delete_stderr_raw)

            logger.debug("Kafka topic delete return code: %s", topic_delete_result.returncode)
            if topic_delete_stdout:
                logger.debug("Kafka topic delete stdout: %s", topic_delete_stdout)
            if topic_delete_stderr:
                logger.debug("Kafka topic delete stderr: %s", topic_delete_stderr)

            delete_text = f"{topic_delete_stdout_raw}\n{topic_delete_stderr_raw}".strip()

            if topic_delete_result.returncode == 0 or _looks_like_expected_delete_failure(delete_text):
                cleanup_notes.append(f"topic={topic}")
            else:
                cleanup_ok = False

        if not topic_resource_name and not topic:
            results.add_skipped(function_name, "no temporary Kafka topic resources were created")
            return True

        if cleanup_ok:
            logger.debug("--> %s topic cleanup passed successfully!", COMPONENT_NAME_FRIENDLY)
            results.add_passed(function_name, ", ".join(cleanup_notes) if cleanup_notes else "cleanup completed")
            return True

        results.add_failed(function_name, "one or more cleanup operations failed")
        return False

    except subprocess.CalledProcessError as exc:
        error_msg = mask_sensitive_data(exc.stderr or str(exc))
        results.add_failed(function_name, f"topic cleanup failed: {error_msg}")
        return False
    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        return False


# ==========================================================================
# Main entry point
# ==========================================================================

def kafka_sanity_main() -> None:
    """Main function for Kafka smoke test."""
    _base.context_info()

    steps: list[tuple[str, Callable[[], bool]]] = [
        ("Prerequisites", check_prerequisites),
        ("Namespace Check", check_namespace),
        ("Broker Discovery", check_broker_discovery),
        ("Broker Readiness", check_broker_readiness),
        ("Kafka CLI Detection", check_kafka_cli),
        ("Bootstrap Connectivity", check_bootstrap_connectivity),
        ("KafkaTopic / TopicOperator", check_kafkatopic_operator_path),
        ("Produce Message", check_produce_message),
        ("Consume & Verify", check_consume_and_verify),
    ]

    try:
        for step_name, step_fn in steps:
            if not step_fn():
                remaining = steps[steps.index((step_name, step_fn)) + 1:]
                for skip_name, _ in remaining:
                    results.add_skipped(skip_name, f"Skipped because prerequisite step '{step_name}' failed")
                break
    finally:
        cleanup_topic()
        _log_test_config()
        results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(kafka_sanity_main))