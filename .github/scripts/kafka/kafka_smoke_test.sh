#!/usr/bin/env bash
set -euo pipefail

log() { echo "[$(date -Iseconds)] $*"; }

: "${ENVIRONMENT_NAME:?ENVIRONMENT_NAME is required}"
: "${AWS_REGION:?AWS_REGION is required}"

# Generic validation instead of hardcoded environment restriction
if [[ ! "${ENVIRONMENT_NAME}" =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "Invalid ENVIRONMENT_NAME format: ${ENVIRONMENT_NAME}"
  exit 1
fi

KAFKA_BOOTSTRAP_SERVERS="${KAFKA_BOOTSTRAP_SERVERS:-}"
KAFKA_NAMESPACE="${KAFKA_NAMESPACE:-}"

SSM_PREFIX="/${ENVIRONMENT_NAME}/riai/kafka"
SSM_BOOTSTRAP="${SSM_PREFIX}/bootstrap_servers"
SSM_NAMESPACE="${SSM_PREFIX}/namespace"

diagnostics() {
  log "---- Diagnostics ----"
  if [[ -n "${KAFKA_NAMESPACE:-}" ]]; then
    kubectl get pods -n "${KAFKA_NAMESPACE}" -o wide || true
    kubectl get svc -n "${KAFKA_NAMESPACE}" || true
    kubectl get events -n "${KAFKA_NAMESPACE}" --sort-by=.metadata.creationTimestamp | tail -n 120 || true
  fi
  log "---------------------"
}
trap diagnostics ERR

# Read from SSM if not provided by workflow
if [[ -z "${KAFKA_BOOTSTRAP_SERVERS}" ]]; then
  log "Reading bootstrap from SSM: ${SSM_BOOTSTRAP}"
  KAFKA_BOOTSTRAP_SERVERS="$(aws ssm get-parameter \
    --name "${SSM_BOOTSTRAP}" \
    --region "${AWS_REGION}" \
    --query 'Parameter.Value' \
    --output text)"
fi

if [[ -z "${KAFKA_NAMESPACE}" ]]; then
  log "Reading namespace from SSM: ${SSM_NAMESPACE}"
  KAFKA_NAMESPACE="$(aws ssm get-parameter \
    --name "${SSM_NAMESPACE}" \
    --region "${AWS_REGION}" \
    --query 'Parameter.Value' \
    --output text)"
fi

BOOTSTRAP_HOSTPORT="${KAFKA_BOOTSTRAP_SERVERS}"
BOOTSTRAP_HOST="${BOOTSTRAP_HOSTPORT%%:*}"
BOOTSTRAP_SVC="${BOOTSTRAP_HOST%%.*}"
STRIMZI_CLUSTER="${BOOTSTRAP_SVC%-bootstrap}"

log "Environment: ${ENVIRONMENT_NAME}"
log "Kafka namespace: ${KAFKA_NAMESPACE}"
log "Kafka bootstrap (SSM): ${KAFKA_BOOTSTRAP_SERVERS}"
log "Bootstrap service: ${BOOTSTRAP_SVC}"
log "Derived Strimzi cluster: ${STRIMZI_CLUSTER}"

log "Checking namespace exists..."
kubectl get ns "${KAFKA_NAMESPACE}" >/dev/null

log "Checking services..."
kubectl get svc -n "${KAFKA_NAMESPACE}" | grep -E "bootstrap|kafka" || true

log "Finding broker pods..."
mapfile -t BROKER_PODS < <(
  kubectl get pods -n "${KAFKA_NAMESPACE}" -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' \
    | grep -E "^${STRIMZI_CLUSTER}-(brokers|kafka-brokers|kafka)-" || true
)

if [[ "${#BROKER_PODS[@]}" -eq 0 ]]; then
  log "No pods matched broker patterns; fallback to any pod with 'kafka' (excluding operator)..."
  mapfile -t BROKER_PODS < <(
    kubectl get pods -n "${KAFKA_NAMESPACE}" -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' \
      | grep -i kafka | grep -v operator || true
  )
fi

if [[ "${#BROKER_PODS[@]}" -eq 0 ]]; then
  echo "No Kafka pods found in namespace '${KAFKA_NAMESPACE}'"
  exit 1
fi

# Prefer broker-0 if exists
BROKER_POD=""
for candidate in \
  "${STRIMZI_CLUSTER}-brokers-0" \
  "${STRIMZI_CLUSTER}-kafka-brokers-0" \
  "${STRIMZI_CLUSTER}-kafka-0"
do
  if printf '%s\n' "${BROKER_PODS[@]}" | grep -qx "${candidate}"; then
    BROKER_POD="${candidate}"
    break
  fi
done
if [[ -z "${BROKER_POD}" ]]; then
  BROKER_POD="${BROKER_PODS[0]}"
fi

log "Using broker pod: ${BROKER_POD}"
kubectl wait -n "${KAFKA_NAMESPACE}" --for=condition=Ready "pod/${BROKER_POD}" --timeout=900s

# Prefer container "kafka" if present
CONTAINER_ARG=""
CONTAINERS="$(kubectl get pod -n "${KAFKA_NAMESPACE}" "${BROKER_POD}" -o jsonpath='{.spec.containers[*].name}')"
if echo "${CONTAINERS}" | tr ' ' '\n' | grep -qx "kafka"; then
  CONTAINER_ARG="-c kafka"
fi

kexec() {
  local cmd="$1"
  if kubectl exec -n "${KAFKA_NAMESPACE}" ${CONTAINER_ARG} "${BROKER_POD}" -- bash -lc "true" >/dev/null 2>&1; then
    kubectl exec -n "${KAFKA_NAMESPACE}" ${CONTAINER_ARG} "${BROKER_POD}" -- bash -lc "${cmd}"
  else
    kubectl exec -n "${KAFKA_NAMESPACE}" ${CONTAINER_ARG} "${BROKER_POD}" -- sh -lc "${cmd}"
  fi
}

log "Detecting Kafka CLI path..."
KAFKA_BIN="$(kexec 'for d in /opt/kafka/bin /opt/bitnami/kafka/bin /usr/bin /bin; do if [ -x "$d/kafka-topics.sh" ] || [ -x "$d/kafka-topics" ]; then echo "$d"; exit 0; fi; done; exit 1' || true)"
if [[ -z "${KAFKA_BIN}" ]]; then
  echo "Could not find Kafka CLI inside broker pod"
  exit 1
fi
log "Kafka CLI dir: ${KAFKA_BIN}"

TOPICS_CMD="${KAFKA_BIN}/kafka-topics.sh"
PRODUCER_CMD="${KAFKA_BIN}/kafka-console-producer.sh"
CONSUMER_CMD="${KAFKA_BIN}/kafka-console-consumer.sh"
if ! kexec "[ -x '${TOPICS_CMD}' ]" >/dev/null 2>&1; then TOPICS_CMD="${KAFKA_BIN}/kafka-topics"; fi
if ! kexec "[ -x '${PRODUCER_CMD}' ]" >/dev/null 2>&1; then PRODUCER_CMD="${KAFKA_BIN}/kafka-console-producer"; fi
if ! kexec "[ -x '${CONSUMER_CMD}' ]" >/dev/null 2>&1; then CONSUMER_CMD="${KAFKA_BIN}/kafka-console-consumer"; fi

# Choose a working bootstrap INSIDE the pod
POD_IP="$(kexec "hostname -i | awk '{print \$1}'" | tr -d '\r' || true)"
BOOTSTRAP_CANDIDATES=(
  "localhost:9092"
  "127.0.0.1:9092"
)
if [[ -n "${POD_IP}" ]]; then
  BOOTSTRAP_CANDIDATES+=("${POD_IP}:9092")
fi
# last resort: the SSM bootstrap (may be affected by advertised listeners)
BOOTSTRAP_CANDIDATES+=("${BOOTSTRAP_HOSTPORT}")

INPOD_BOOTSTRAP=""
log "Selecting working bootstrap..."
for b in "${BOOTSTRAP_CANDIDATES[@]}"; do
  log "Trying bootstrap: ${b}"
  if kexec "${TOPICS_CMD} --bootstrap-server '${b}' --list >/dev/null 2>&1"; then
    INPOD_BOOTSTRAP="${b}"
    break
  fi
done

if [[ -z "${INPOD_BOOTSTRAP}" ]]; then
  echo "Could not connect with any bootstrap candidate. This may indicate TLS/SASL-only listeners."
  echo "Try checking Strimzi listeners: kubectl get kafka -n ${KAFKA_NAMESPACE} -o yaml | grep -A20 listeners"
  exit 1
fi

log "Using in-pod bootstrap: ${INPOD_BOOTSTRAP}"

RUN_ID="${GITHUB_RUN_ID:-manual}"
TOPIC="smoke-${RUN_ID}-$(date +%s)"
MSG="msg-${RUN_ID}-$(date -Iseconds)-$RANDOM"

# RF safety
BROKER_COUNT="${#BROKER_PODS[@]}"
RF="${BROKER_COUNT}"
if [[ "${RF}" -lt 1 ]]; then RF=1; fi
if [[ "${RF}" -gt 3 ]]; then RF=3; fi

log "Creating topic '${TOPIC}' (rf=${RF}, retention=10min)..."
kexec "${TOPICS_CMD} --bootstrap-server '${INPOD_BOOTSTRAP}' \
  --create --if-not-exists \
  --topic '${TOPIC}' \
  --partitions 1 \
  --replication-factor ${RF} \
  --config retention.ms=600000"

log "Describe topic..."
kexec "${TOPICS_CMD} --bootstrap-server '${INPOD_BOOTSTRAP}' --describe --topic '${TOPIC}' || true"

# Produce with visible stderr on failure
log "Producing one message..."
PROD_ERR="/tmp/kafka_smoke_prod_err_$$"
kexec "set +e; printf '%s\n' '${MSG}' | ${PRODUCER_CMD} --bootstrap-server '${INPOD_BOOTSTRAP}' --topic '${TOPIC}' --producer-property acks=1 >/dev/null 2>'${PROD_ERR}'; rc=\$?; if [ \$rc -ne 0 ]; then echo 'Producer failed:' >&2; cat '${PROD_ERR}' >&2; exit \$rc; fi; exit 0"

# Consume from exact partition/offset to remove group/offset issues
log "Consuming one message (partition=0, offset=0, timeout 30s)..."
CONS_ERR="/tmp/kafka_smoke_cons_err_$$"
OUT="$(kexec "set +e; ${CONSUMER_CMD} --bootstrap-server '${INPOD_BOOTSTRAP}' \
  --topic '${TOPIC}' --partition 0 --offset 0 \
  --max-messages 1 --timeout-ms 30000 \
  2>'${CONS_ERR}'; rc=\$?; if [ \$rc -ne 0 ]; then echo 'Consumer failed:' >&2; cat '${CONS_ERR}' >&2; exit \$rc; fi" | tr -d '\r' || true)"

log "Consumed: '${OUT}'"

if [[ "${OUT}" != "${MSG}" ]]; then
  echo "Expected '${MSG}', got '${OUT}'"
  echo "Consumer stderr (if any):"
  kexec "cat '${CONS_ERR}' 2>/dev/null || true" || true
  exit 1
fi

log "✅ Kafka smoke test PASSED"