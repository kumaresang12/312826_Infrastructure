"""Kafka smoke test.

This version covers two paths in one run:
1. CLI path:
   - create topic via kafka-topics CLI inside broker pod
   - produce via CLI
   - consume via CLI
2. TopicOperator path:
   - create topic via KafkaTopic manifest
   - produce via CLI
   - consume via CLI

TopicOperator availability is a required precondition for the TopicOperator path.
If TopicOperator is missing or unreachable, the "TopicOperator Availability"
check is marked as FAILED, and dependent TopicOperator steps are marked as
SKIPPED because their prerequisite failed.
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
SHORT_TIMEOUT_SECONDS: Final[int] = 10
EXEC_IN_BROKER_POD_TIMEOUT_SECONDS: Final[int] = 60
TOPIC_OPERATOR_APPLY_TIMEOUT_SECONDS: Final[int] = 60
TOPIC_OPERATOR_RECONCILIATION_TIMEOUT_SECONDS: Final[int] = 4 * DEFAULT_TIMEOUT_SECONDS
TOPIC_OPERATOR_DELETION_WAIT_TIMEOUT_SECONDS: Final[int] = DEFAULT_TIMEOUT_SECONDS
CONSUMER_TIMEOUT_MS: Final[int] = 30_000
CONSUMER_EXEC_TIMEOUT_SECONDS: Final[int] = 45
TOPIC_RETENTION_MS: Final[int] = 600_000
TOPIC_RETENTION_LOG: Final[str] = f"{TOPIC_RETENTION_MS // 60_000}min"
SAFE_SMOKE_TOKEN_SUFFIX: Final[str] = r"[A-Za-z0-9_-]+"

_base: SanityBase = SanityBase(
    COMPONENT_NAME,
    KAFKA_BOOTSTRAP_SERVERS or "(from SSM)",
    full_log_pattern="%s_smoke_test",
)
ENVIRONMENT_TYPE: Final[str] = _base.ENVIRONMENT_TYPE
IS_PRODUCTION: Final[bool] = _base.is_production()
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results
k8s = _base.k8s


SAFE_SMOKE_PREFIXES: Final[tuple[str, ...]] = (
    "cli-topic-",
    "cli-msg-",
    "topicoperator-topic-",
    "topicoperator-msg-",
)
SAFE_SMOKE_PATTERN: Final[re.Pattern[str]] = re.compile(
    "|".join(
        rf"{re.escape(prefix)}{SAFE_SMOKE_TOKEN_SUFFIX}"
        for prefix in SAFE_SMOKE_PREFIXES
    )
)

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
    "topicoperator_available": False,
    "topicoperator_reason": "",
    "cli_topic": "",
    "cli_expected_message": "",
    "to_topic": "",
    "to_topic_resource_name": "",
    "to_expected_message": "",
    "sasl_required": False,
    "sasl_user_found": False,
    "sasl_user_created": False,
    "sasl_username": "",
    "command_config_path": "",
    "preflight_failed": False,
}


# ---------------------------------------------------------------------------
# Log test config helper
# ---------------------------------------------------------------------------

def _log_test_config() -> None:
    lines = [
        "=== Used Kafka test configuration ===",
        f"Environment: {ENVIRONMENT_NAME or '(not set)'}",
        f"Environment type: {ENVIRONMENT_TYPE or '(not set)'}",
        f"Production mode: {IS_PRODUCTION}",
        f"Region: {REGION_NAME or '(not set)'}",
        f"Namespace: {_state.get('namespace') or '(not resolved)'}",
        f"Bootstrap: {_state.get('bootstrap') or '(not resolved)'}",
        f"In-pod bootstrap: {_state.get('inpod_bootstrap') or '(not resolved)'}",
        f"Broker pod: {_state.get('broker_pod') or '(not resolved)'}",
        f"Container: {_state.get('container') or '(default container)'}",
        f"Shell: {_state.get('shell') or '(not resolved)'}",
        f"Kafka bin: {_state.get('kafka_bin') or '(not resolved)'}",
        f"Strimzi cluster: {_state.get('strimzi_cluster') or '(not resolved)'}",
        "",
        "CLI path:",
        f"  topic: {_state.get('cli_topic') or '(not created)'}",
        f"  expected message: {_state.get('cli_expected_message') or '(not produced)'}",
        "",
        "TopicOperator path:",
        f"  available: {_state.get('topicoperator_available')}",
        f"  reason: {_state.get('topicoperator_reason') or '(n/a)'}",
        f"  topic: {_state.get('to_topic') or '(not created)'}",
        f"  KafkaTopic resource: {_state.get('to_topic_resource_name') or '(not created)'}",
        f"  expected message: {_state.get('to_expected_message') or '(not produced)'}",
    ]

    logger.info("\n".join(lines))


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def _exec_in_broker_pod(
    cmd: str,
    *,
    timeout: int = EXEC_IN_BROKER_POD_TIMEOUT_SECONDS,
    check: bool = True,
    log_command: bool = True,
) -> subprocess.CompletedProcess[str]:
    """Execute command inside the selected Kafka broker pod."""
    return k8s.exec_in_pod(
        namespace=_state["namespace"],
        pod=_state["broker_pod"],
        container=_state["container"],
        shell=_state["shell"],
        command=cmd,
        timeout=timeout,
        check=check,
        log_command=log_command,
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


def _set_topicoperator_available(is_available: bool, reason: str = "") -> None:
    _state["topicoperator_available"] = is_available
    _state["topicoperator_reason"] = reason


def _derive_cluster_name(bootstrap: str) -> str:
    host = bootstrap.split(":")[0]
    svc = host.split(".")[0]

    if svc.endswith("-kafka-bootstrap"):
        return svc[: -len("-kafka-bootstrap")]
    if svc.endswith("-bootstrap"):
        return svc[: -len("-bootstrap")]
    return svc


def _safe_log_text(text: str) -> str:
    """Keep generated smoke topics/messages visible, but still mask everything else."""
    if not text:
        return ""

    parts: list[str] = []
    last_idx = 0

    for match in SAFE_SMOKE_PATTERN.finditer(text):
        if match.start() > last_idx:
            parts.append(mask_sensitive_data(text[last_idx:match.start()]))
        parts.append(match.group(0))
        last_idx = match.end()

    if last_idx < len(text):
        parts.append(mask_sensitive_data(text[last_idx:]))

    return "".join(parts)


def _command_config_arg() -> str:
    """Return '--command-config <path>' if SASL is configured, else empty string."""
    path = _state.get("command_config_path", "")
    return f"--command-config '{path}'" if path else ""


def _detect_and_setup_sasl() -> None:
    """Detect SASL on the PLAIN-9092 listener and write a client properties file if needed.

    Reads the broker's server.config to check if port 9092 requires SASL.
    If so, discovers a KafkaUser secret and writes SCRAM credentials to a
    temporary properties file inside the broker pod for use with --command-config.
    """
    namespace = _state["namespace"]

    # Step 1: Check listener.security.protocol.map from broker config
    try:
        config_result = _exec_in_broker_pod(
            "cat /opt/kafka/custom-config/server.config 2>/dev/null || cat /opt/kafka/config/server.properties 2>/dev/null || echo ''",
            timeout=SHORT_TIMEOUT_SECONDS,
            check=False,
        )
        config_text = (config_result.stdout or "")
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
        logger.debug("Could not read broker config for SASL detection; assuming PLAINTEXT")
        return

    # Parse the protocol map to see if PLAIN-9092 uses SASL
    protocol_map_match = re.search(r"listener\.security\.protocol\.map\s*=\s*(.+)", config_text)
    if not protocol_map_match:
        logger.debug("No listener.security.protocol.map found; assuming PLAINTEXT")
        return

    protocol_map = protocol_map_match.group(1).strip()
    logger.debug("Detected listener.security.protocol.map: %s", protocol_map)

    # Check if PLAIN-9092 maps to a SASL protocol
    plain_sasl = False
    sasl_mechanism = ""
    for entry in protocol_map.split(","):
        entry = entry.strip()
        if entry.upper().startswith("PLAIN-9092:"):
            protocol = entry.split(":", 1)[1].strip().upper()
            if "SASL" in protocol:
                plain_sasl = True
                break

    if not plain_sasl:
        logger.debug("PLAIN-9092 listener uses PLAINTEXT; no SASL setup needed")
        return

    _state["sasl_required"] = True
    logger.info("SASL detected on PLAIN-9092 listener; configuring credentials for smoke test")

    # Step 2: Detect SASL mechanism from broker config
    mechanism_match = re.search(
        r"listener\.name\.plain-9092\.sasl\.enabled\.mechanisms\s*=\s*(\S+)",
        config_text,
        re.IGNORECASE,
    )
    if mechanism_match:
        sasl_mechanism = mechanism_match.group(1).strip().upper()
    else:
        # Default for Strimzi SCRAM-based setups
        sasl_mechanism = "SCRAM-SHA-512"

    logger.debug("SASL mechanism: %s", sasl_mechanism)

    # Step 3.1 "IS_PRODUCTION": We must stay read-only: do not create KafkaUser resources.
    # Use an existing KafkaUser if one can be found with a readable password secret, otherwise log an error and skip SASL tests.
    if IS_PRODUCTION:
        logger.info("Production mode detected: trying to reuse an existing KafkaUser for SASL authentication")

        try:
            users_result = k8s.kubectl(
                "get", "kafkauser", "-n", namespace,
                "-o", "jsonpath={range .items[*]}{.metadata.name}{'\\n'}{end}",
                timeout=DEFAULT_TIMEOUT_SECONDS,
                check=False,
            )
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError) as exc:
            logger.error("SASL is REQUIRED but KafkaUser discovery failed in production: %s", exc)
            return

        user_lines = (users_result.stdout or "").splitlines()
        candidates = [u.strip() for u in user_lines if u.strip()]
        if users_result.returncode != 0 or not candidates:
            logger.error(
                "SASL is REQUIRED but no existing KafkaUser was found in namespace '%s'. "
                "Production mode does not allow creating a new user.",
                namespace,
            )
            return

        chosen_user = ""
        password_b64 = ""
        for candidate in candidates:
            try:
                pwd_result = k8s.kubectl(
                    "get", "secret", candidate, "-n", namespace,
                    "-o", "jsonpath={.data.password}",
                    timeout=DEFAULT_TIMEOUT_SECONDS,
                    check=False,
                )
            except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
                continue

            candidate_password = (pwd_result.stdout or "").strip()
            if pwd_result.returncode == 0 and candidate_password:
                chosen_user = candidate
                password_b64 = candidate_password
                break

        if not chosen_user or not password_b64:
            logger.error(
                "SASL is REQUIRED but no existing KafkaUser with a readable password secret was found in namespace '%s'.",
                namespace,
            )
            return

        # Decode base64 password
        import base64 as _b64
        try:
            password = _b64.b64decode(password_b64).decode("utf-8").strip()
        except Exception:  # pylint: disable=broad-exception-caught
            logger.error("Failed to decode password from secret for existing KafkaUser '%s'", chosen_user)
            return

        props_path = "/tmp/smoke-client.properties"
        if "SCRAM" in sasl_mechanism:
            jaas_module = "org.apache.kafka.common.security.scram.ScramLoginModule"
        else:
            jaas_module = "org.apache.kafka.common.security.plain.PlainLoginModule"

        props_content = (
            f"security.protocol=SASL_PLAINTEXT\\n"
            f"sasl.mechanism={sasl_mechanism}\\n"
            f"sasl.jaas.config={jaas_module} required username=\\\"{chosen_user}\\\" password=\\\"{password}\\\";\\n"
        )

        import shlex as _shlex
        props_content_quoted = _shlex.quote(props_content)
        props_path_quoted = _shlex.quote(props_path)

        try:
            write_result = _exec_in_broker_pod(
                f"printf %b {props_content_quoted} > {props_path_quoted}",
                timeout=SHORT_TIMEOUT_SECONDS,
                check=False,
                log_command=False,
            )
            if write_result.returncode != 0:
                logger.warning("Failed to write SASL properties file inside broker pod")
                return
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
            logger.warning("Exception writing SASL properties file inside broker pod")
            return

        _state["sasl_user_found"] = True
        _state["sasl_username"] = chosen_user
        _state["sasl_mechanism"] = sasl_mechanism
        _state["command_config_path"] = props_path
        _state["sasl_user_created"] = False
        logger.debug(
            "SASL client config written to %s using existing KafkaUser '%s' (production read-only mode)",
            props_path,
            chosen_user,
        )
        return

    # Step 3.2 "NOT IS_PRODUCTION": Create a dedicated ephemeral KafkaUser with smoke-test ACLs
    # This avoids relying on any pre-existing users and ensures the test has the necessary permissions.
    # This is only done if SASL is required, since without SASL we can just use the unauthenticated access for testing.
    # The user will be cleaned up at the end of the test run.
    cluster = _state.get("strimzi_cluster", "kafka-cluster")
    smoke_user = "kafka-smoke-test"

    kafkauser_manifest = (
        "apiVersion: kafka.strimzi.io/v1beta2\n"
        "kind: KafkaUser\n"
        "metadata:\n"
        f"  name: {smoke_user}\n"
        f"  namespace: {namespace}\n"
        "  labels:\n"
        f"    strimzi.io/cluster: {cluster}\n"
        "spec:\n"
        "  authentication:\n"
        "    type: scram-sha-512\n"
        "  authorization:\n"
        "    type: simple\n"
        "    acls:\n"
        "      - resource:\n"
        "          type: topic\n"
        "          name: cli-topic-\n"
        "          patternType: prefix\n"
        "        operations: [Create, Describe, Read, Write, Delete, Alter, DescribeConfigs]\n"
        "        host: \"*\"\n"
        "      - resource:\n"
        "          type: topic\n"
        "          name: topicoperator-topic-\n"
        "          patternType: prefix\n"
        "        operations: [Create, Describe, Read, Write, Delete, Alter, DescribeConfigs]\n"
        "        host: \"*\"\n"
        "      - resource:\n"
        "          type: group\n"
        "          name: console-consumer-\n"
        "          patternType: prefix\n"
        "        operations: [Read, Describe]\n"
        "        host: \"*\"\n"
        "      - resource:\n"
        "          type: cluster\n"
        f"          name: {cluster}\n"
        "          patternType: literal\n"
        "        operations: [Create, Describe]\n"
        "        host: \"*\"\n"
    )

    logger.info("Creating ephemeral KafkaUser '%s' with smoke-test ACLs...", smoke_user)
    logger.debug("KafkaUser manifest:\n%s", kafkauser_manifest)

    apply_cmd = f"cat <<'EOF' | kubectl apply -f -\n{kafkauser_manifest}EOF"

    try:
        apply_result = k8s.run(
            ["bash", "-c", apply_cmd],
            timeout=DEFAULT_TIMEOUT_SECONDS,
            check=False,
        )
        if apply_result.returncode != 0:
            stderr = (apply_result.stderr or "").strip()
            logger.error(
                "Failed to create KafkaUser '%s': %s. "
                "The test runner may lack RBAC permissions to create KafkaUser resources.",
                smoke_user, stderr,
            )
            return
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError) as exc:
        logger.error("Exception creating KafkaUser '%s': %s", smoke_user, exc)
        return

    _state["sasl_user_created"] = True
    logger.debug("KafkaUser '%s' applied; waiting for Strimzi to reconcile the secret...", smoke_user)

    # Step 4: Wait for the secret to be created by the Strimzi User Operator
    secret_deadline = time.time() + TOPIC_OPERATOR_RECONCILIATION_TIMEOUT_SECONDS
    password_b64 = ""
    while time.time() < secret_deadline:
        try:
            password_result = k8s.kubectl(
                "get", "secret", smoke_user, "-n", namespace,
                "-o", "jsonpath={.data.password}",
                timeout=DEFAULT_TIMEOUT_SECONDS,
                check=False,
            )
            password_b64 = (password_result.stdout or "").strip()
            if password_b64:
                break
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
            pass
        time.sleep(5)

    if not password_b64:
        logger.error(
            "SASL is REQUIRED but secret for KafkaUser '%s' was not created within timeout. "
            "Check that the Strimzi Entity/User Operator is running.",
            smoke_user,
        )
        return

    # Decode base64 password
    import base64 as _b64
    try:
        password = _b64.b64decode(password_b64).decode("utf-8").strip()
    except Exception:  # pylint: disable=broad-exception-caught
        logger.error("Failed to decode password from secret '%s'", smoke_user)
        return

    chosen_user = smoke_user
    logger.debug("KafkaUser '%s' secret is ready; configuring SASL credentials", chosen_user)

    # Step 5: Write command.properties file inside the broker pod
    props_path = "/tmp/smoke-client.properties"

    # Determine the JAAS login module based on mechanism
    if "SCRAM" in sasl_mechanism:
        jaas_module = "org.apache.kafka.common.security.scram.ScramLoginModule"
    else:
        jaas_module = "org.apache.kafka.common.security.plain.PlainLoginModule"

    props_content = (
        f"security.protocol=SASL_PLAINTEXT\\n"
        f"sasl.mechanism={sasl_mechanism}\\n"
        f"sasl.jaas.config={jaas_module} required username=\\\"{chosen_user}\\\" password=\\\"{password}\\\";\\n"
    )

    import shlex as _shlex
    props_content_quoted = _shlex.quote(props_content)
    props_path_quoted = _shlex.quote(props_path)

    try:
        write_result = _exec_in_broker_pod(
            f"printf %b {props_content_quoted} > {props_path_quoted}",
            timeout=SHORT_TIMEOUT_SECONDS,
            check=False,
            log_command=False,
        )
        if write_result.returncode != 0:
            logger.warning("Failed to write SASL properties file inside broker pod")
            return
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
        logger.warning("Exception writing SASL properties file inside broker pod")
        return

    _state["sasl_user_found"] = True
    _state["sasl_username"] = chosen_user
    _state["sasl_mechanism"] = sasl_mechanism
    _state["command_config_path"] = props_path
    logger.debug("SASL client config written to %s (user=%s, mechanism=%s)", props_path, chosen_user, sasl_mechanism)


def _topic_exists(topic: str) -> bool:
    """Check whether a topic currently exists from inside the broker pod."""
    topics_cmd = _state.get("topics_cmd")
    bootstrap = _state.get("inpod_bootstrap")

    if not topics_cmd or not bootstrap or not topic:
        return False

    cmd_config = _command_config_arg()
    cmd_config = _command_config_arg()
    try:
        result = _exec_in_broker_pod(
            f"{topics_cmd} --bootstrap-server '{bootstrap}' {cmd_config} --describe --topic '{topic}'",
            f"{topics_cmd} --bootstrap-server '{bootstrap}' {cmd_config} --describe --topic '{topic}'",
            timeout=DEFAULT_TIMEOUT_SECONDS,
            check=False,
        )
        return result.returncode == 0 and bool((result.stdout or "").strip())
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
        return False


def _create_cli_topic(topic: str) -> tuple[bool, str]:
    topics_cmd = _state["topics_cmd"]
    bootstrap = _state["inpod_bootstrap"]
    cmd_config = _command_config_arg()
    cmd_config = _command_config_arg()

    broker_count = _state.get("broker_count", 1)
    replication_factor = max(1, min(broker_count, 3))

    logger.info(
        "===> Creating topic '%s' via CLI (rf=%d, retention=%s) <===",
        topic,
        replication_factor,
        TOPIC_RETENTION_LOG,
    )

    create_cmd = (
        f"{topics_cmd} --bootstrap-server '{bootstrap}' {cmd_config} "
        f"{topics_cmd} --bootstrap-server '{bootstrap}' {cmd_config} "
        f"--create --if-not-exists "
        f"--topic '{topic}' "
        f"--partitions 1 "
        f"--replication-factor {replication_factor} "
        f"--config retention.ms={TOPIC_RETENTION_MS}"
    )

    logger.debug("CLI topic create command: %s", create_cmd)
    logger.debug(
        "CLI topic create context: namespace=%s, pod=%s, container=%s, shell=%s",
        _state["namespace"],
        _state["broker_pod"],
        _state["container"],
        _state["shell"],
    )

    try:
        create_result = _exec_in_broker_pod(create_cmd, timeout=DEFAULT_TIMEOUT_SECONDS, check=False)

        create_stdout = (create_result.stdout or "").strip()
        create_stderr = (create_result.stderr or "").strip()

        logger.debug("CLI topic create return code: %s", create_result.returncode)
        if create_stdout:
            logger.debug("CLI topic create stdout: %s", _safe_log_text(create_stdout))
        if create_stderr:
            logger.debug("CLI topic create stderr: %s", _safe_log_text(create_stderr))

        if create_result.returncode != 0:
            details = create_stderr or create_stdout or f"topic creation returned code {create_result.returncode}"
            combined = f"{create_stdout}\n{create_stderr}".lower()
            if "authorizationexception" in combined or "authorization failed" in combined:
                sasl_user = _state.get("sasl_username", "unknown")
                logger.error(
                    "Topic creation failed with AuthorizationException. "
                    "The KafkaUser '%s' does not have sufficient ACLs to create topics. "
                    "Verify that the Strimzi User Operator reconciled the ACLs correctly.",
                    sasl_user,
                )
            combined = f"{create_stdout}\n{create_stderr}".lower()
            if "authorizationexception" in combined or "authorization failed" in combined:
                sasl_user = _state.get("sasl_username", "unknown")
                logger.error(
                    "Topic creation failed with AuthorizationException. "
                    "The KafkaUser '%s' does not have sufficient ACLs to create topics. "
                    "Verify that the Strimzi User Operator reconciled the ACLs correctly.",
                    sasl_user,
                )
            return False, details

        describe_cmd = f"{topics_cmd} --bootstrap-server '{bootstrap}' {cmd_config} --describe --topic '{topic}'"
        describe_cmd = f"{topics_cmd} --bootstrap-server '{bootstrap}' {cmd_config} --describe --topic '{topic}'"
        logger.debug("CLI topic describe command: %s", describe_cmd)

        desc_result = _exec_in_broker_pod(describe_cmd, timeout=DEFAULT_TIMEOUT_SECONDS, check=False)

        desc_stdout = (desc_result.stdout or "").strip()
        desc_stderr = (desc_result.stderr or "").strip()

        logger.debug("CLI topic describe return code: %s", desc_result.returncode)
        if desc_stdout:
            logger.debug("CLI topic description:\n%s", _safe_log_text(desc_stdout))
        if desc_stderr:
            logger.debug("CLI topic describe stderr:\n%s", _safe_log_text(desc_stderr))

        return True, f"topic={topic}, rf={replication_factor}"

    except subprocess.CalledProcessError as exc:
        return False, f"topic creation failed: {exc.stderr or str(exc)}"
    except (subprocess.TimeoutExpired, OSError) as exc:
        return False, f"{type(exc).__name__}: {exc}"


def _create_topicoperator_topic(topic: str) -> tuple[bool, str]:
    namespace = _state["namespace"]
    cluster = _state["strimzi_cluster"]
    bootstrap = _state["inpod_bootstrap"]
    topics_cmd = _state["topics_cmd"]

    resource_name = topic
    _state["to_topic_resource_name"] = resource_name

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
    retention.ms: {TOPIC_RETENTION_MS}
"""

    logger.info("===> Creating topic '%s' via TopicOperator <===", topic)
    logger.debug("KafkaTopic manifest to apply:\n%s", manifest)

    apply_cmd = f"""cat <<'EOF' | kubectl apply -f -
{manifest}
EOF"""

    try:
        apply_result = k8s.run(["bash", "-lc", apply_cmd], timeout=TOPIC_OPERATOR_APPLY_TIMEOUT_SECONDS, check=False)

        apply_stdout = (apply_result.stdout or "").strip()
        apply_stderr = (apply_result.stderr or "").strip()

        logger.debug("KafkaTopic apply return code: %s", apply_result.returncode)
        if apply_stdout:
            logger.debug("KafkaTopic apply stdout: %s", _safe_log_text(apply_stdout))
        if apply_stderr:
            logger.debug("KafkaTopic apply stderr: %s", _safe_log_text(apply_stderr))

        if apply_result.returncode != 0:
            details = apply_stderr or apply_stdout or f"kubectl apply returned code {apply_result.returncode}"
            return False, details

        logger.info("Waiting for TopicOperator reconciliation for topic '%s'...", topic)

        deadline = time.time() + TOPIC_OPERATOR_RECONCILIATION_TIMEOUT_SECONDS
        last_resource_stdout = ""
        last_resource_stderr = ""
        last_describe_stdout = ""
        last_describe_stderr = ""

        attempt = 0
        while time.time() < deadline:
            attempt += 1
            logger.debug("TopicOperator reconciliation attempt %d...", attempt)

            resource_result = k8s.kubectl(
                "get",
                "kafkatopic",
                "-n",
                namespace,
                resource_name,
                "-o",
                "yaml",
                timeout=DEFAULT_TIMEOUT_SECONDS,
                check=False,
            )

            resource_stdout = (resource_result.stdout or "").strip()
            resource_stderr = (resource_result.stderr or "").strip()

            if resource_stdout:
                last_resource_stdout = resource_stdout
            if resource_stderr:
                last_resource_stderr = resource_stderr

            describe_result = _exec_in_broker_pod(
                f"{topics_cmd} --bootstrap-server '{bootstrap}' {_command_config_arg()} --describe --topic '{topic}'",
                f"{topics_cmd} --bootstrap-server '{bootstrap}' {_command_config_arg()} --describe --topic '{topic}'",
                timeout=DEFAULT_TIMEOUT_SECONDS,
                check=False,
            )

            describe_stdout_raw = (describe_result.stdout or "").strip()
            describe_stderr_raw = (describe_result.stderr or "").strip()

            if describe_stdout_raw:
                last_describe_stdout = describe_stdout_raw
            if describe_stderr_raw:
                last_describe_stderr = describe_stderr_raw

            logger.debug("TopicOperator describe return code (attempt %d): %s", attempt, describe_result.returncode)

            if describe_result.returncode == 0 and describe_stdout_raw:
                ready = "type: Ready" in last_resource_stdout and ('status: "True"' in last_resource_stdout or "status: True" in last_resource_stdout)
                logger.debug(
                    "KafkaTopic reconciled successfully: resource=%s, topicName=%s, ready=%s",
                    resource_name,
                    topic,
                    ready,
                )
                logger.debug("Runtime topic config after reconciliation:\n%s", _safe_log_text(describe_stdout_raw))
                return True, f"topic={topic}, resource={resource_name}"

            time.sleep(SHORT_TIMEOUT_SECONDS)

        if last_resource_stdout:
            logger.debug("Last KafkaTopic resource state before failure:\n%s", _safe_log_text(last_resource_stdout))
        if last_resource_stderr:
            logger.debug("Last KafkaTopic resource stderr before failure:\n%s", _safe_log_text(last_resource_stderr))
        if last_describe_stdout:
            logger.debug("Last topic describe output before failure:\n%s", _safe_log_text(last_describe_stdout))
        if last_describe_stderr:
            logger.debug("Last topic describe stderr before failure:\n%s", _safe_log_text(last_describe_stderr))

        return False, f"topic '{topic}' was not reconciled via KafkaTopic within timeout"

    except subprocess.CalledProcessError as exc:
        return False, f"KafkaTopic validation failed: {exc.stderr or str(exc)}"
    except (subprocess.TimeoutExpired, OSError) as exc:
        return False, f"{type(exc).__name__}: {exc}"


def _produce_message(topic: str, message: str, mode: str) -> tuple[bool, str]:
    producer_cmd = _state["producer_cmd"]
    bootstrap = _state["inpod_bootstrap"]

    logger.info("===> Producing message '%s' to topic '%s' via %s <===", message, topic, mode)

    cmd_config = _command_config_arg()

    cmd_config = _command_config_arg()

    exec_cmd = (
        f"printf '%s\\n' '{message}' | {producer_cmd} "
        f"--bootstrap-server '{bootstrap}' --topic '{topic}' "
        f"{cmd_config} "
        f"{cmd_config} "
        f"--command-property acks=1"
    )

    logger.debug("Executing %s produce command in broker pod: %s", mode, exec_cmd)
    logger.debug(
        "%s produce context: namespace=%s, pod=%s, container=%s, bootstrap=%s",
        mode,
        _state["namespace"],
        _state["broker_pod"],
        _state["container"],
        bootstrap,
    )

    try:
        result = _exec_in_broker_pod(exec_cmd, timeout=DEFAULT_TIMEOUT_SECONDS, check=False)

        stdout = (result.stdout or "").strip()
        stderr = (result.stderr or "").strip()

        logger.debug("%s produce return code: %s", mode, result.returncode)
        if stdout:
            logger.debug("%s producer stdout: %s", mode, _safe_log_text(stdout))
        if stderr:
            logger.debug("%s producer stderr: %s", mode, _safe_log_text(stderr))

        if result.returncode != 0:
            details = stderr or stdout or f"producer returned code {result.returncode}"
            return False, details

        logger.debug("%s produced message: '%s'", mode, message)
        return True, f"message={message}"

    except subprocess.CalledProcessError as exc:
        return False, f"producer failed: {exc.stderr or str(exc)}"
    except (subprocess.TimeoutExpired, OSError) as exc:
        return False, f"{type(exc).__name__}: {exc}"


def _consume_and_verify(topic: str, expected: str, mode: str) -> tuple[bool, str]:
    consumer_cmd = _state["consumer_cmd"]
    bootstrap = _state["inpod_bootstrap"]

    logger.info(
        "===> Consuming message from topic '%s' via %s (partition=0, offset=0, timeout %ss) <===",
        topic,
        mode,
        CONSUMER_TIMEOUT_MS // 1000,
    )
    logger.debug("%s expected message before consume: '%s'", mode, expected)

    cmd_config = _command_config_arg()

    cmd_config = _command_config_arg()

    exec_cmd = (
        f"{consumer_cmd} --bootstrap-server '{bootstrap}' "
        f"--topic '{topic}' --partition 0 --offset 0 "
        f"{cmd_config} "
        f"{cmd_config} "
        f"--max-messages 1 --timeout-ms {CONSUMER_TIMEOUT_MS}"
    )

    logger.debug("Executing %s consume command in broker pod: %s", mode, exec_cmd)
    logger.debug(
        "%s consume context: namespace=%s, pod=%s, container=%s, bootstrap=%s",
        mode,
        _state["namespace"],
        _state["broker_pod"],
        _state["container"],
        bootstrap,
    )

    try:
        result = _exec_in_broker_pod(exec_cmd, timeout=CONSUMER_EXEC_TIMEOUT_SECONDS, check=False)

        raw_stdout = (result.stdout or "").strip().replace("\r", "")
        raw_stderr = (result.stderr or "").strip()

        logger.debug("%s consume return code: %s", mode, result.returncode)
        if raw_stdout:
            logger.debug("%s consumer stdout: %s", mode, _safe_log_text(raw_stdout))
        if raw_stderr:
            logger.debug("%s consumer stderr: %s", mode, _safe_log_text(raw_stderr))

        if result.returncode != 0:
            details = raw_stderr or raw_stdout or f"consumer returned code {result.returncode}"
            return False, details

        logger.debug("%s consumed message: '%s'", mode, raw_stdout)

        if raw_stdout == expected:
            logger.debug("%s consumed message matches expected message.", mode)
            logger.debug("%s expected: '%s'", mode, expected)
            logger.debug("%s received: '%s'", mode, raw_stdout)
            return True, "message matched"

        logger.debug("%s consumed message does NOT match expected message.", mode)
        logger.debug("%s expected: '%s'", mode, expected)
        logger.debug("%s received: '%s'", mode, raw_stdout)
        return False, f"expected '{expected}', got '{raw_stdout}'"

    except subprocess.CalledProcessError as exc:
        return False, f"consumer failed: {exc.stderr or str(exc)}"
    except (subprocess.TimeoutExpired, OSError) as exc:
        return False, f"{type(exc).__name__}: {exc}"


def _delete_cli_topic(topic: str, *, log_label: str = "CLI topic") -> bool:
    if not topic:
        return True

    bootstrap = _state.get("inpod_bootstrap")
    topics_cmd = _state.get("topics_cmd")
    if not bootstrap or not topics_cmd:
        return True

    cmd_config = _command_config_arg()
    cmd_config = _command_config_arg()
    logger.debug("Deleting %s '%s' via broker CLI...", log_label, topic)

    try:
        result = _exec_in_broker_pod(
            f"{topics_cmd} --bootstrap-server '{bootstrap}' {cmd_config} --delete --topic '{topic}'",
            f"{topics_cmd} --bootstrap-server '{bootstrap}' {cmd_config} --delete --topic '{topic}'",
            timeout=DEFAULT_TIMEOUT_SECONDS,
            check=False,
        )

        stdout_raw = (result.stdout or "").strip()
        stderr_raw = (result.stderr or "").strip()

        logger.debug("%s delete return code: %s", log_label, result.returncode)
        if stdout_raw:
            logger.debug("%s delete stdout: %s", log_label, _safe_log_text(stdout_raw))
        if stderr_raw:
            logger.debug("%s delete stderr: %s", log_label, _safe_log_text(stderr_raw))

        text = f"{stdout_raw}\n{stderr_raw}".strip()
        return result.returncode == 0 or _looks_like_expected_delete_failure(text)

    except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
        return False


def _delete_topicoperator_resources() -> bool:
    namespace = _state.get("namespace")
    topic = _state.get("to_topic")
    topic_resource_name = _state.get("to_topic_resource_name")

    ok = True

    try:
        if topic_resource_name and namespace:
            logger.debug(
                "Deleting KafkaTopic resource '%s' from namespace '%s'...",
                topic_resource_name,
                namespace,
            )

            result = k8s.kubectl(
                "delete",
                "kafkatopic",
                "-n",
                namespace,
                topic_resource_name,
                "--ignore-not-found=true",
                timeout=DEFAULT_TIMEOUT_SECONDS,
                check=False,
            )

            stdout = (result.stdout or "").strip()
            stderr = (result.stderr or "").strip()

            logger.debug("KafkaTopic delete return code: %s", result.returncode)
            if stdout:
                logger.debug("KafkaTopic delete stdout: %s", _safe_log_text(stdout))
            if stderr:
                logger.debug("KafkaTopic delete stderr: %s", _safe_log_text(stderr))

            if result.returncode != 0:
                ok = False

        if topic:
            logger.debug(
                "Waiting for TopicOperator to remove topic '%s' after KafkaTopic deletion...",
                topic,
            )

            deadline = time.time() + TOPIC_OPERATOR_DELETION_WAIT_TIMEOUT_SECONDS
            removed_by_operator = False

            while time.time() < deadline:
                if not _topic_exists(topic):
                    removed_by_operator = True
                    logger.debug(
                        "TopicOperator-managed topic '%s' is already gone after KafkaTopic deletion.",
                        topic,
                    )
                    break
                time.sleep(5)

            if not removed_by_operator:
                logger.debug(
                    "TopicOperator-managed topic '%s' still exists after wait; performing CLI fallback delete...",
                    topic,
                )
                ok = _delete_cli_topic(topic, log_label="TopicOperator fallback topic") and ok

        return ok

    except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
        return False


# ==========================================================================
# Check functions
# ==========================================================================

def check_prerequisites(test_case: str = "TC-PRIVATE-KAFKA-001") -> bool:
    """Check that required variables are set and read missing Kafka config from SSM if needed."""
    function_name: Final[str] = "Prerequisites"
    request_started_at: float = time.perf_counter()

    logger.info("===> Checking %s prerequisites <===", COMPONENT_NAME_FRIENDLY)

    if not ENVIRONMENT_NAME:
        results.add_failed(function_name, "ENVIRONMENT_NAME is required but not set", None, test_case=test_case)
        return False

    if not REGION_NAME:
        results.add_failed(function_name, "REGION_NAME is required but not set", None, test_case=test_case)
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
            results.add_failed(function_name, "KAFKA_BOOTSTRAP_SERVERS is empty (env and SSM)", None, test_case=test_case)
            return False

        if not namespace:
            results.add_failed(function_name, "KAFKA_NAMESPACE is empty (env and SSM)", None, test_case=test_case)
            return False

        _state["namespace"] = namespace
        _state["bootstrap"] = bootstrap
        _state["strimzi_cluster"] = _derive_cluster_name(bootstrap)

        logger.debug("Environment: %s", ENVIRONMENT_NAME)
        logger.debug("Kafka namespace: %s", namespace)
        logger.debug("Kafka bootstrap: %s", bootstrap)
        logger.debug("Derived Strimzi cluster: %s", _state["strimzi_cluster"])

        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        logger.debug("--> %s prerequisites check passed successfully (Response Time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(function_name, f"namespace={namespace}, cluster={_state['strimzi_cluster']}", response_time_ms, test_case=test_case)
        return True

    except subprocess.CalledProcessError as exc:
        error_msg = mask_sensitive_data(exc.stderr or str(exc))
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(function_name, f"SSM lookup failed: {error_msg}", response_time_ms, test_case=test_case)
        return False
    except RuntimeError as exc:
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(function_name, str(exc), response_time_ms, test_case=test_case)
        return False
    except (subprocess.TimeoutExpired, OSError) as exc:
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}", response_time_ms, test_case=test_case)
        return False


def check_cloud_provider_prerequisite(test_case: str = "TC-PRIVATE-KAFKA-000") -> bool:
    """Fail fast when cloud provider detection is unavailable.

    Running kubectl checks requires a working cluster context and successful
    cloud/provider detection. If detection returns UNKNOWN, no additional Kafka
    checks should run.
    """
    function_name: Final[str] = "Cloud Provider Prerequisite"
    request_started_at: float = time.perf_counter()

    logger.info("===> Validating cloud provider prerequisite for Kubernetes access <===")

    try:
        cloud_provider = k8s.get_cloud_provider(detect_if_missing=True)
    except (subprocess.TimeoutExpired, OSError, RuntimeError, subprocess.SubprocessError) as exc:
        _state["preflight_failed"] = True
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(
            function_name,
            "Cannot run Kafka smoke tests because cloud provider detection failed before test execution. "
            "Verify kubectl connectivity/context (for EKS: refresh kubeconfig and ensure API reachability), "
            f"then retry. Error: {type(exc).__name__}: {exc}",
            response_time_ms,
            test_case=test_case,
        )
        return False

    if str(cloud_provider) == "CloudProvider.UNKNOWN" or getattr(cloud_provider, "value", "UNKNOWN") == "UNKNOWN":
        _state["preflight_failed"] = True
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(
            function_name,
            "Cannot run Kafka smoke tests because cloud provider detection returned UNKNOWN. "
            "Verify kubectl context/API access (for EKS: ensure kubeconfig is current and cluster is reachable), "
            "then retry.",
            response_time_ms,
            test_case=test_case,
        )
        return False

    response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
    results.add_passed(function_name, f"cloud_provider={cloud_provider}", response_time_ms, test_case=test_case)
    return True


def check_namespace(test_case: str = "TC-PRIVATE-KAFKA-002") -> bool:
    function_name: Final[str] = "Namespace Check"
    namespace = _state["namespace"]
    request_started_at: float = time.perf_counter()

    logger.info("===> Checking namespace '%s' exists <===", namespace)

    try:
        if not k8s.namespace_exists(namespace):
            response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
            results.add_failed(function_name, f"namespace '{namespace}' not found", response_time_ms, test_case=test_case)
            _dump_diagnostics(namespace)
            return False

        services_text = k8s.list_services_text(namespace)
        if services_text:
            logger.debug("Services in namespace '%s':\n%s", namespace, services_text)

        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        logger.debug("--> %s namespace check passed successfully (Response Time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(function_name, f"namespace={namespace}", response_time_ms, test_case=test_case)
        return True

    except (subprocess.TimeoutExpired, OSError) as exc:
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}", response_time_ms, test_case=test_case)
        _dump_diagnostics(namespace)
        return False


def check_broker_discovery(test_case: str = "TC-PRIVATE-KAFKA-003") -> bool:
    function_name: Final[str] = "Broker Discovery"
    namespace = _state["namespace"]
    cluster = _state["strimzi_cluster"]
    request_started_at: float = time.perf_counter()

    logger.info("===> Discovering %s broker pods in namespace '%s' <===", COMPONENT_NAME_FRIENDLY, namespace)

    try:
        all_pods = k8s.list_pods_jsonpath(namespace)

        broker_patterns = [rf"^{re.escape(cluster)}-(brokers|kafka-brokers|kafka)-"]
        broker_pods = [pod for pod in all_pods if any(re.search(pattern, pod) for pattern in broker_patterns)]

        if not broker_pods:
            logger.debug("No pods matched broker patterns; falling back to generic 'kafka' search")
            broker_pods = [pod for pod in all_pods if "kafka" in pod.lower() and "operator" not in pod.lower()]

        if not broker_pods:
            response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
            results.add_failed(function_name, f"no Kafka pods found in namespace '{namespace}'", response_time_ms, test_case=test_case)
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
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        logger.debug("--> %s broker discovery passed successfully (Response Time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(function_name, f"selected broker pod={selected}", response_time_ms, test_case=test_case)
        return True

    except (subprocess.TimeoutExpired, OSError) as exc:
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}", response_time_ms, test_case=test_case)
        _dump_diagnostics(namespace)
        return False


def check_broker_readiness(test_case: str = "TC-PRIVATE-KAFKA-004") -> bool:
    function_name: Final[str] = "Broker Readiness"
    namespace = _state["namespace"]
    pod = _state["broker_pod"]
    request_started_at: float = time.perf_counter()

    logger.info("===> Waiting for broker pod '%s' to be Ready <===", pod)

    try:
        if not k8s.wait_for_pod_ready(namespace, pod, timeout_seconds=KAFKA_BROKER_READY_TIMEOUT):
            response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
            results.add_failed(function_name, f"pod '{pod}' not ready within {KAFKA_BROKER_READY_TIMEOUT}s", response_time_ms, test_case=test_case)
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
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        logger.debug("--> %s broker readiness check passed successfully (Response Time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(function_name, f"shell={_state['shell']}", response_time_ms, test_case=test_case)
        return True

    except (subprocess.TimeoutExpired, OSError) as exc:
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}", response_time_ms, test_case=test_case)
        _dump_diagnostics(namespace)
        return False


def check_kafka_cli(test_case: str = "TC-PRIVATE-KAFKA-005") -> bool:
    function_name: Final[str] = "Kafka CLI Detection"
    request_started_at: float = time.perf_counter()

    logger.info("===> Detecting Kafka CLI path inside broker pod <===")

    detect_script = (
        "for d in /opt/kafka/bin /opt/bitnami/kafka/bin /usr/bin /bin; do "
        "if [ -x \"$d/kafka-topics.sh\" ] || [ -x \"$d/kafka-topics\" ]; then "
        "echo \"$d\"; exit 0; fi; done; exit 1"
    )

    try:
        result = _exec_in_broker_pod(detect_script, timeout=DEFAULT_TIMEOUT_SECONDS, check=False)
        kafka_bin = (result.stdout or "").strip()

        if result.returncode != 0 or not kafka_bin:
            response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
            results.add_failed(function_name, "could not find Kafka CLI inside broker pod", response_time_ms, test_case=test_case)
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
                timeout=SHORT_TIMEOUT_SECONDS,
                check=False,
            )
            _state[key] = sh_path if "sh" in (check_result.stdout or "") else bare_path
            logger.debug("%s -> %s", key, _state[key])

        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        logger.debug("--> %s CLI detection passed successfully (Response Time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(function_name, f"cli directory={kafka_bin}", response_time_ms, test_case=test_case)
        return True

    except subprocess.CalledProcessError as exc:
        error_msg = mask_sensitive_data(exc.stderr or str(exc))
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(function_name, f"CLI detection failed: {error_msg}", response_time_ms, test_case=test_case)
        _dump_diagnostics(_state["namespace"])
        return False
    except (subprocess.TimeoutExpired, OSError) as exc:
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}", response_time_ms, test_case=test_case)
        _dump_diagnostics(_state["namespace"])
        return False


def check_bootstrap_connectivity(test_case: str = "TC-PRIVATE-KAFKA-006") -> bool:
    function_name: Final[str] = "Bootstrap Connectivity"
    topics_cmd = _state["topics_cmd"]
    bootstrap_hp = _state["bootstrap"]
    request_started_at: float = time.perf_counter()

    logger.info("===> Selecting a working bootstrap server <===")

    # Detect and configure SASL if the broker requires it
    _detect_and_setup_sasl()
    cmd_config = _command_config_arg()

    if _state["sasl_user_found"]:
        logger.info("SASL authentication is ACTIVE; using KafkaUser '%s' (mechanism=%s) for all CLI operations",
                    _state.get("sasl_username", "unknown"), _state.get("sasl_mechanism", "unknown"))
    elif _state["sasl_required"]:
        logger.error(
            "SASL authentication is REQUIRED by the broker but credential setup FAILED. "
            "All bootstrap connectivity attempts will likely fail with a SASL handshake error."
        )
    else:
        logger.info("SASL authentication is NOT active; proceeding with PLAINTEXT (no credentials required)")

    # Detect and configure SASL if the broker requires it
    _detect_and_setup_sasl()
    cmd_config = _command_config_arg()

    if _state["sasl_user_found"]:
        logger.info("SASL authentication is ACTIVE; using KafkaUser '%s' (mechanism=%s) for all CLI operations",
                    _state.get("sasl_username", "unknown"), _state.get("sasl_mechanism", "unknown"))
    elif _state["sasl_required"]:
        logger.error(
            "SASL authentication is REQUIRED by the broker but credential setup FAILED. "
            "All bootstrap connectivity attempts will likely fail with a SASL handshake error."
        )
    else:
        logger.info("SASL authentication is NOT active; proceeding with PLAINTEXT (no credentials required)")

    candidates: list[str] = ["localhost:9092", "127.0.0.1:9092"]
    candidate_failures: list[str] = []

    try:
        ip_result = _exec_in_broker_pod("hostname -i | awk '{print $1}'", timeout=SHORT_TIMEOUT_SECONDS, check=False)
        pod_ip = (ip_result.stdout or "").strip().replace("\r", "")
        if pod_ip:
            candidates.append(f"{pod_ip}:9092")
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
        pass

    candidates.append(bootstrap_hp)

    for candidate in candidates:
        logger.debug("Trying bootstrap candidate: %s", candidate)
        try:
            list_cmd = f"{topics_cmd} --bootstrap-server '{candidate}' {cmd_config} --list"
            result = _exec_in_broker_pod(
                list_cmd,
                timeout=DEFAULT_TIMEOUT_SECONDS,
                check=False,
            )

            stdout_text = (result.stdout or "").strip()
            stderr_text = (result.stderr or "").strip()

            logger.debug("Bootstrap candidate '%s' return code: %s", candidate, result.returncode)
            if stdout_text:
                logger.debug("Bootstrap candidate '%s' stdout: %s", candidate, _safe_log_text(stdout_text))
            if stderr_text:
                logger.debug("Bootstrap candidate '%s' stderr: %s", candidate, _safe_log_text(stderr_text))

            if result.returncode == 0:
                _state["inpod_bootstrap"] = candidate
                logger.debug("Using in-pod bootstrap: %s", candidate)

                # Query actual registered broker count from Kafka cluster
                broker_api_cmd = _state.get("kafka_bin", "") + "/kafka-broker-api-versions.sh"
                try:
                    broker_api_result = _exec_in_broker_pod(
                        f"{broker_api_cmd} --bootstrap-server '{candidate}' {cmd_config} 2>/dev/null",
                        timeout=DEFAULT_TIMEOUT_SECONDS,
                        check=False,
                    )
                    broker_api_stdout = (broker_api_result.stdout or "").strip()
                    broker_ids = set(re.findall(r"\(id:\s*([0-9]+)\s+rack:", broker_api_stdout))
                    registered_count = len(broker_ids)
                    if registered_count > 0:
                        _state["broker_count"] = registered_count
                        logger.debug("Registered broker count from Kafka cluster: %d", registered_count)
                    else:
                        logger.debug("Could not determine registered broker count; keeping pod-based count: %d", _state["broker_count"])
                except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError, ValueError):
                    logger.debug("Failed to query registered broker count; keeping pod-based count: %d", _state["broker_count"])


                # Query actual registered broker count from Kafka cluster
                broker_api_cmd = _state.get("kafka_bin", "") + "/kafka-broker-api-versions.sh"
                try:
                    broker_api_result = _exec_in_broker_pod(
                        f"{broker_api_cmd} --bootstrap-server '{candidate}' {cmd_config} 2>/dev/null",
                        timeout=DEFAULT_TIMEOUT_SECONDS,
                        check=False,
                    )
                    broker_api_stdout = (broker_api_result.stdout or "").strip()
                    broker_ids = set(re.findall(r"\(id:\s*([0-9]+)\s+rack:", broker_api_stdout))
                    registered_count = len(broker_ids)
                    if registered_count > 0:
                        _state["broker_count"] = registered_count
                        logger.debug("Registered broker count from Kafka cluster: %d", registered_count)
                    else:
                        logger.debug("Could not determine registered broker count; keeping pod-based count: %d", _state["broker_count"])
                except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError, ValueError):
                    logger.debug("Failed to query registered broker count; keeping pod-based count: %d", _state["broker_count"])

                response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
                sasl_info = " (SASL)" if _state["sasl_user_found"] else ""
                logger.debug("--> %s bootstrap connectivity check passed successfully%s (Response Time: %d ms)!", COMPONENT_NAME_FRIENDLY, sasl_info, response_time_ms)
                results.add_passed(function_name, f"working bootstrap={candidate}, registered_brokers={_state['broker_count']}{sasl_info}", response_time_ms, test_case=test_case)
                sasl_info = " (SASL)" if _state["sasl_user_found"] else ""
                logger.debug("--> %s bootstrap connectivity check passed successfully%s (Response Time: %d ms)!", COMPONENT_NAME_FRIENDLY, sasl_info, response_time_ms)
                results.add_passed(function_name, f"working bootstrap={candidate}, registered_brokers={_state['broker_count']}{sasl_info}", response_time_ms, test_case=test_case)
                return True

            error_hint = stderr_text or stdout_text or "no output"
            candidate_failures.append(f"{candidate} (rc={result.returncode}): {error_hint}")
        except (subprocess.TimeoutExpired, OSError) as exc:
            candidate_failures.append(f"{candidate}: {type(exc).__name__}: {exc}")
            continue

    response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
    failure_details = " | ".join(_safe_log_text(item) for item in candidate_failures) if candidate_failures else "none"
    results.add_failed(
        function_name,
        f"could not connect with any bootstrap candidate: {candidates}. "
        "This may indicate TLS/SASL-only listeners, service/DNS mismatch, or missing credentials. "
        f"Candidate details: {failure_details}",
        response_time_ms,
        test_case=test_case,
    )
    return False


def check_topicoperator_availability(test_case: str = "TC-PRIVATE-KAFKA-010") -> bool:
def check_topicoperator_availability(test_case: str = "TC-PRIVATE-KAFKA-010") -> bool:
    """Verify TopicOperator prerequisite state.

    This is a mandatory gate for the TopicOperator path:
    - If KafkaTopic CRD or TopicOperator/EntityOperator pod is missing: FAILED.
    - If kubectl/API access errors occur (e.g., TimeoutExpired/OSError): FAILED.

    On failure, this function returns False so downstream TopicOperator checks are
    skipped as dependent steps.
    """
    function_name: Final[str] = "TopicOperator Availability"
    namespace = _state["namespace"]
    request_started_at: float = time.perf_counter()

    logger.info("===> Checking TopicOperator availability <===")

    try:
        crd_result = k8s.kubectl(
            "get",
            "crd",
            "kafkatopics.kafka.strimzi.io",
            timeout=DEFAULT_TIMEOUT_SECONDS,
            check=False,
        )

        if crd_result.returncode != 0:
            _set_topicoperator_available(False, "KafkaTopic CRD not found")
            response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
            results.add_failed(function_name, "KafkaTopic CRD not found", response_time_ms, test_case=test_case)
            return False

        pods = k8s.list_pods_jsonpath(namespace)
        logger.debug("Pods in namespace '%s': %s", namespace, pods)

        topicoperator_markers = ["entity-operator", "topic-operator"]
        has_operator_pod = any(any(marker in pod for marker in topicoperator_markers) for pod in pods)

        if not has_operator_pod:
            _set_topicoperator_available(False, "TopicOperator / EntityOperator pod not found")
            response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
            results.add_failed(function_name, "TopicOperator / EntityOperator pod not found", response_time_ms, test_case=test_case)
            return False

        _set_topicoperator_available(True, "TopicOperator / EntityOperator pod detected")
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        logger.debug("--> %s TopicOperator availability check passed successfully (Response Time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(function_name, _state["topicoperator_reason"], response_time_ms, test_case=test_case)
        return True

    except (subprocess.TimeoutExpired, OSError) as exc:
        _set_topicoperator_available(False, f"{type(exc).__name__}: {exc}")
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(function_name, _state["topicoperator_reason"], response_time_ms, test_case=test_case)
        return False


def check_topic_creation_cli(test_case: str = "TC-PRIVATE-KAFKA-007") -> bool:
def check_topic_creation_cli(test_case: str = "TC-PRIVATE-KAFKA-007") -> bool:
    function_name: Final[str] = "Topic Creation (CLI)"
    request_started_at: float = time.perf_counter()
    run_id = os.getenv("GITHUB_RUN_ID", "manual")
    topic = f"cli-topic-{run_id}-{int(time.time())}"
    _state["cli_topic"] = topic

    ok, note = _create_cli_topic(topic)
    if ok:
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        logger.debug("--> %s CLI topic creation passed successfully (Response Time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(function_name, note, response_time_ms, test_case=test_case)
        return True

    response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
    results.add_failed(function_name, note, response_time_ms, test_case=test_case)
    return False


def check_produce_message_cli(test_case: str = "TC-PRIVATE-KAFKA-008") -> bool:
def check_produce_message_cli(test_case: str = "TC-PRIVATE-KAFKA-008") -> bool:
    function_name: Final[str] = "Produce Message (CLI)"
    request_started_at: float = time.perf_counter()
    topic = _state["cli_topic"]
    run_id = os.getenv("GITHUB_RUN_ID", "manual")
    message = f"cli-msg-{run_id}-{int(time.time())}"
    _state["cli_expected_message"] = message

    ok, note = _produce_message(topic, message, "CLI")
    if ok:
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        logger.debug("--> %s CLI produce message check passed successfully (Response Time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(function_name, note, response_time_ms, test_case=test_case)
        return True

    response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
    results.add_failed(function_name, note, response_time_ms, test_case=test_case)
    return False


def check_consume_and_verify_cli(test_case: str = "TC-PRIVATE-KAFKA-009") -> bool:
def check_consume_and_verify_cli(test_case: str = "TC-PRIVATE-KAFKA-009") -> bool:
    function_name: Final[str] = "Consume & Verify (CLI)"
    topic = _state["cli_topic"]
    expected = _state["cli_expected_message"]
    request_started_at: float = time.perf_counter()

    ok, note = _consume_and_verify(topic, expected, "CLI")
    if ok:
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        logger.debug("--> %s CLI consume & verify check passed successfully (Response Time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(function_name, note, response_time_ms, test_case=test_case)
        return True

    response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
    results.add_failed(function_name, note, response_time_ms, test_case=test_case)
    return False


def check_topic_creation_topicoperator(test_case: str = "TC-PRIVATE-KAFKA-011") -> bool:
    function_name: Final[str] = "Topic Creation (TopicOperator)"
    request_started_at: float = time.perf_counter()

    if not _state["topicoperator_available"]:
        results.add_skipped(function_name, _state["topicoperator_reason"] or "TopicOperator not available", None, test_case=test_case)
        return True

    run_id = os.getenv("GITHUB_RUN_ID", "manual")
    topic = f"topicoperator-topic-{run_id}-{int(time.time())}"
    _state["to_topic"] = topic

    ok, note = _create_topicoperator_topic(topic)
    if ok:
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        logger.debug("--> %s TopicOperator topic creation passed successfully (Response Time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(function_name, note, response_time_ms, test_case=test_case)
        return True

    response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
    results.add_failed(function_name, note, response_time_ms, test_case=test_case)
    return False


def check_produce_message_topicoperator(test_case: str = "TC-PRIVATE-KAFKA-012") -> bool:
    function_name: Final[str] = "Produce Message (TopicOperator)"
    request_started_at: float = time.perf_counter()

    if not _state["topicoperator_available"]:
        results.add_skipped(function_name, _state["topicoperator_reason"] or "TopicOperator not available", None, test_case=test_case)
        return True

    topic = _state["to_topic"]
    run_id = os.getenv("GITHUB_RUN_ID", "manual")
    message = f"topicoperator-msg-{run_id}-{int(time.time())}"
    _state["to_expected_message"] = message

    ok, note = _produce_message(topic, message, "TopicOperator")
    if ok:
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        logger.debug("--> %s TopicOperator produce message check passed successfully (Response Time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(function_name, note, response_time_ms, test_case=test_case)
        return True

    response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
    results.add_failed(function_name, note, response_time_ms, test_case=test_case)
    return False


def check_consume_and_verify_topicoperator(test_case: str = "TC-PRIVATE-KAFKA-013") -> bool:
    function_name: Final[str] = "Consume & Verify (TopicOperator)"
    request_started_at: float = time.perf_counter()

    if not _state["topicoperator_available"]:
        results.add_skipped(function_name, _state["topicoperator_reason"] or "TopicOperator not available", None, test_case=test_case)
        return True

    topic = _state["to_topic"]
    expected = _state["to_expected_message"]

    ok, note = _consume_and_verify(topic, expected, "TopicOperator")
    if ok:
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        logger.debug("--> %s TopicOperator consume & verify check passed successfully (Response Time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(function_name, note, response_time_ms, test_case=test_case)
        return True

    response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
    results.add_failed(function_name, note, response_time_ms, test_case=test_case)
    return False


def cleanup_topics(test_case: str = "TC-PRIVATE-KAFKA-014") -> bool:
    function_name: Final[str] = "Topic Cleanup"
    request_started_at: float = time.perf_counter()

    logger.info("===> Cleaning up Kafka topic resources <===")

    cli_topic = _state.get("cli_topic")
    has_topicoperator_resources = bool(_state.get("to_topic") or _state.get("to_topic_resource_name"))

    if not cli_topic and not has_topicoperator_resources:
        results.add_skipped(function_name, "no temporary Kafka topic resources were created", None, test_case=test_case)
        return True

    cleanup_notes: list[str] = []
    max_attempts = 3
    cli_pending = bool(cli_topic)
    topicoperator_pending = has_topicoperator_resources
    last_error = ""

    for attempt in range(1, max_attempts + 1):
        if cli_pending and cli_topic:
            if _delete_cli_topic(cli_topic, log_label="CLI topic"):
                cleanup_notes.append(f"cli_topic={cli_topic}")
                cli_pending = False
            else:
                last_error = f"failed to delete CLI topic '{cli_topic}' (attempt {attempt}/{max_attempts})"
                logger.warning("%s", last_error)

        if topicoperator_pending:
            if _delete_topicoperator_resources():
                if _state.get("to_topic_resource_name"):
                    cleanup_notes.append(f"kafkatopic={_state['to_topic_resource_name']}")
                if _state.get("to_topic"):
                    cleanup_notes.append(f"to_topic={_state['to_topic']}")
                topicoperator_pending = False
            else:
                last_error = (
                    "failed to delete TopicOperator resources "
                    f"(attempt {attempt}/{max_attempts})"
                )
                logger.warning("%s", last_error)

        if not cli_pending and not topicoperator_pending:
            response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
            logger.debug("--> %s topic cleanup passed successfully (Response Time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
            results.add_passed(function_name, ", ".join(cleanup_notes), response_time_ms, test_case=test_case)
            return True

        if attempt < max_attempts:
            time.sleep(5)

    pending_items: list[str] = []
    if cli_pending and cli_topic:
        pending_items.append(f"cli_topic={cli_topic}")
    if topicoperator_pending:
        if _state.get("to_topic_resource_name"):
            pending_items.append(f"kafkatopic={_state['to_topic_resource_name']}")
        if _state.get("to_topic"):
            pending_items.append(f"to_topic={_state['to_topic']}")

    response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
    results.add_failed(
        function_name,
        "one or more cleanup operations failed after "
        f"{max_attempts} attempts. Pending: {', '.join(pending_items) or 'unknown'}. "
        f"Last error: {last_error or 'n/a'}",
        response_time_ms,
        test_case=test_case,
    )
    return False


def cleanup_sasl_user(test_case: str = "TC-PRIVATE-KAFKA-015") -> bool:
    """Delete the ephemeral KafkaUser created for SASL authentication.

    SECURITY-CRITICAL: The ephemeral KafkaUser has broad topic management ACLs
    (Create, Write, Read, Delete on smoke-test prefixes + cluster-level Create).
    Leaving it behind is a security risk. This step MUST succeed; failure is
    treated as a hard error that fails the overall test run.
    """
    function_name: Final[str] = "SASL User Cleanup"
    request_started_at: float = time.perf_counter()

    if not _state.get("sasl_user_created"):
        results.add_skipped(
            function_name,
            "no ephemeral KafkaUser was created (SASL not active or setup failed)",
            None,
            test_case=test_case,
        )
        return True

    smoke_user = _state.get("sasl_username", "kafka-smoke-test")
    namespace = _state.get("namespace", "kafka")

    logger.info("===> [SECURITY] Deleting ephemeral KafkaUser '%s' from namespace '%s' <===", smoke_user, namespace)

    # Attempt deletion with retries for robustness
    max_attempts = 3
    last_error = ""

    for attempt in range(1, max_attempts + 1):
        try:
            del_result = k8s.kubectl(
                "delete", "kafkauser", smoke_user, "-n", namespace,
                "--ignore-not-found=true",
                timeout=DEFAULT_TIMEOUT_SECONDS,
                check=False,
            )
            if del_result.returncode == 0:
                # Verify the resource is actually gone
                verify_result = k8s.kubectl(
                    "get", "kafkauser", smoke_user, "-n", namespace,
                    timeout=SHORT_TIMEOUT_SECONDS,
                    check=False,
                )
                if verify_result.returncode != 0:
                    # Resource is gone — success
                    response_time_ms = int((time.perf_counter() - request_started_at) * 1000)
                    logger.info(
                        "[SECURITY] Ephemeral KafkaUser '%s' deleted and verified gone (attempt %d)",
                        smoke_user, attempt,
                    )
                    results.add_passed(
                        function_name,
                        f"kafkauser={smoke_user} deleted successfully",
                        response_time_ms,
                        test_case=test_case,
                    )
                    return True
                else:
                    last_error = f"delete returned success but resource still exists (attempt {attempt})"
                    logger.warning("[SECURITY] %s", last_error)
            else:
                last_error = (del_result.stderr or "").strip() or f"kubectl delete returned code {del_result.returncode}"
                logger.warning(
                    "[SECURITY] Failed to delete KafkaUser '%s' (attempt %d/%d): %s",
                    smoke_user, attempt, max_attempts, last_error,
                )
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError) as exc:
            last_error = f"{type(exc).__name__}: {exc}"
            logger.warning(
                "[SECURITY] Exception deleting KafkaUser '%s' (attempt %d/%d): %s",
                smoke_user, attempt, max_attempts, last_error,
            )

        if attempt < max_attempts:
            time.sleep(5)

    # All attempts failed — this is a SECURITY ERROR
    response_time_ms = int((time.perf_counter() - request_started_at) * 1000)
    logger.error(
        "============================================================\n"
        "  SECURITY WARNING: Ephemeral KafkaUser '%s' could NOT be deleted!\n"
        "  This user has broad topic management ACLs and MUST be removed manually:\n"
        "    kubectl delete kafkauser %s -n %s\n"
        "  Failure reason: %s\n"
        "============================================================",
        smoke_user, smoke_user, namespace, last_error,
    )
    results.add_failed(
        function_name,
        f"SECURITY: KafkaUser '{smoke_user}' could not be deleted after {max_attempts} attempts. "
        f"MANUAL REMOVAL REQUIRED: kubectl delete kafkauser {smoke_user} -n {namespace}. "
        f"Last error: {last_error}",
        response_time_ms,
        test_case=test_case,
    )
    return False


# ==========================================================================
# Main entry point
# ==========================================================================

def kafka_sanity_main() -> None:
    """Main function for Kafka smoke test."""
    _base.context_info()

    # Connectivity-only checks that are safe on production.
    connectivity_steps = [
        ("Cloud Provider Prerequisite", check_cloud_provider_prerequisite, "TC-PRIVATE-KAFKA-000"),
        ("Prerequisites", check_prerequisites, "TC-PRIVATE-KAFKA-001"),
        ("Namespace Check", check_namespace, "TC-PRIVATE-KAFKA-002"),
        ("Broker Discovery", check_broker_discovery, "TC-PRIVATE-KAFKA-003"),
        ("Broker Readiness", check_broker_readiness, "TC-PRIVATE-KAFKA-004"),
        ("Kafka CLI Detection", check_kafka_cli, "TC-PRIVATE-KAFKA-005"),
        ("Bootstrap Connectivity", check_bootstrap_connectivity, "TC-PRIVATE-KAFKA-006"),
    ]

    # Mutating checks (topic/user creation and TopicOperator path), non-production only.
    mutation_steps = [
        ("Topic Creation (CLI)", check_topic_creation_cli, "TC-PRIVATE-KAFKA-007"),
        ("Produce Message (CLI)", check_produce_message_cli, "TC-PRIVATE-KAFKA-008"),
        ("Consume & Verify (CLI)", check_consume_and_verify_cli, "TC-PRIVATE-KAFKA-009"),
        ("TopicOperator Availability", check_topicoperator_availability, "TC-PRIVATE-KAFKA-010"),
        ("Topic Creation (TopicOperator)", check_topic_creation_topicoperator, "TC-PRIVATE-KAFKA-011"),
        ("Produce Message (TopicOperator)", check_produce_message_topicoperator, "TC-PRIVATE-KAFKA-012"),
        ("Consume & Verify (TopicOperator)", check_consume_and_verify_topicoperator, "TC-PRIVATE-KAFKA-013"),
    ]

    try:
        for step_name, step_fn, step_tc in connectivity_steps:
            if not step_fn(test_case=step_tc):
                remaining = connectivity_steps[connectivity_steps.index((step_name, step_fn, step_tc)) + 1:]
                for skip_name, _, skip_tc in remaining:
                    results.add_skipped(skip_name, f"Skipped because prerequisite step '{step_name}' failed", None, test_case=skip_tc)
                for skip_name, _, skip_tc in mutation_steps:
                    results.add_skipped(skip_name, f"Skipped because prerequisite step '{step_name}' failed", None, test_case=skip_tc)
                return

        if IS_PRODUCTION:
            for skip_name, _, skip_tc in mutation_steps:
                results.add_skipped(
                    skip_name,
                    "Skipped in production mode (read-only): only connectivity checks TC-PRIVATE-KAFKA-001..006 are executed",
                    None,
                    test_case=skip_tc,
                )
            return

        for step_name, step_fn, step_tc in mutation_steps:
            if not step_fn(test_case=step_tc):
                remaining = mutation_steps[mutation_steps.index((step_name, step_fn, step_tc)) + 1:]
                for skip_name, _, skip_tc in remaining:
                    results.add_skipped(skip_name, f"Skipped because prerequisite step '{step_name}' failed", None, test_case=skip_tc)
                break

    finally:
        if _state.get("preflight_failed"):
            logger.info("Skipping cleanup checks because preflight failed before any Kafka test actions started.")
        else:
            cleanup_topics(test_case="TC-PRIVATE-KAFKA-014")
            cleanup_sasl_user(test_case="TC-PRIVATE-KAFKA-015")
        _log_test_config()
        results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(kafka_sanity_main))
