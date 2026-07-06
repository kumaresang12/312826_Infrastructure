extensions:
  # ------------------------------------------------------------------
  # Health check — required by the opentelemetry-collector Helm chart
  # liveness and readiness probes (default: GET http://localhost:13133/)
  # ------------------------------------------------------------------
  health_check:
    endpoint: "0.0.0.0:13133"

receivers:
  # ------------------------------------------------------------------
  # OTLP — receives traces/metrics/logs from instrumented applications
  # ------------------------------------------------------------------
  otlp:
    protocols:
      grpc:
        endpoint: "0.0.0.0:4317"
      http:
        endpoint: "0.0.0.0:4318"

  # ------------------------------------------------------------------
  # Prometheus scrape — collects consumer group lag from the Strimzi
  # built-in kafkaExporter. Strimzi creates the service automatically
  # as: {cluster_name}-kafka-exporter.{namespace}.svc.cluster.local
  # The scrape port is configurable via ${kafka_exporter_port}
  # (default: 9404 for Strimzi kafkaExporter in this module).
  # ------------------------------------------------------------------
  prometheus:
    config:
      scrape_configs:
        - job_name: "kafka-consumer-lag"
          scrape_interval: 30s
          static_configs:
            - targets:
                - "${kafka_cluster_name}-kafka-exporter.${kafka_namespace}.svc.cluster.local:${kafka_exporter_port}"
          metric_relabel_configs:
            # Keep only consumer group lag metrics
            - source_labels: [__name__]
              regex: "kafka_consumergroup_lag.*|kafka_consumergroup_members"
              action: keep

        # kube-state-metrics — provides kube_pod_container_status_restarts_total
        # required by the pod-restart CloudWatch alarm in alarms.tf
        - job_name: "kube-state-metrics"
          scrape_interval: 60s
          static_configs:
            - targets:
                - "kube-state-metrics.kube-system.svc.cluster.local:8080"
          metric_relabel_configs:
            - source_labels: [__name__]
              regex: "kube_pod_container_status_restarts_total"
              action: keep

  # ------------------------------------------------------------------
  # Kafka receivers — one per OTel topic. ADOT reads the OTLP JSON
  # records produced by the control-plane-api Kafka exporters.
  # Encoding otlp_json matches _to_otlp_json_bytes() in otel_kafka_exporter.py.
  # group_id is unique per receiver; initial_offset=latest skips history.
  # ------------------------------------------------------------------
  kafka/logs:
    brokers:
      - "${kafka_bootstrap_servers}"
    topic: "${kafka_otel_topic_logs}"
    encoding: otlp_json
    group_id: adot-otel-logs
    initial_offset: latest
    protocol_version: "2.0.0"
%{ if kafka_security_protocol != "PLAINTEXT" ~}
    auth:
      sasl:
        username: "${kafka_sasl_username}"
        password: "${kafka_sasl_password}"
        mechanism: ${kafka_sasl_mechanism}
%{ endif ~}

  kafka/traces:
    brokers:
      - "${kafka_bootstrap_servers}"
    topic: "${kafka_otel_topic_traces}"
    encoding: otlp_json
    group_id: adot-otel-traces
    initial_offset: latest
    protocol_version: "2.0.0"
%{ if kafka_security_protocol != "PLAINTEXT" ~}
    auth:
      sasl:
        username: "${kafka_sasl_username}"
        password: "${kafka_sasl_password}"
        mechanism: ${kafka_sasl_mechanism}
%{ endif ~}

  kafka/metrics:
    brokers:
      - "${kafka_bootstrap_servers}"
    topic: "${kafka_otel_topic_metrics}"
    encoding: otlp_json
    group_id: adot-otel-metrics
    initial_offset: latest
    protocol_version: "2.0.0"
%{ if kafka_security_protocol != "PLAINTEXT" ~}
    auth:
      sasl:
        username: "${kafka_sasl_username}"
        password: "${kafka_sasl_password}"
        mechanism: ${kafka_sasl_mechanism}
%{ endif ~}

processors:
  # ------------------------------------------------------------------
  # Memory limiter — prevents OOM under high cardinality load
  # ------------------------------------------------------------------
  memory_limiter:
    check_interval: 5s
    limit_mib: 400
    spike_limit_mib: 100

  # ------------------------------------------------------------------
  # Resource detection — enriches telemetry with EKS metadata
  # ------------------------------------------------------------------
  resourcedetection:
    detectors:
      - eks
      - ec2
      - env
    timeout: 5s
    override: false

  # ------------------------------------------------------------------
  # Attributes processor — add environment label to all signals
  # ------------------------------------------------------------------
  attributes/add_environment:
    actions:
      - key: deployment.environment
        value: "${environment_name}"
        action: upsert

  # ------------------------------------------------------------------
  # Resource processors — inject aws.log.group.names so X-Ray traces
  # link to the shared CloudWatch Logs group ("View in CloudWatch Logs"
  # in X-Ray). service.name is preserved on every record for in-group
  # filtering without requiring per-service pipelines.
  # ------------------------------------------------------------------
  resource/traces:
    attributes:
      - key: aws.log.group.names
        value: "${log_group_prefix}/application-logs"
        action: upsert

  resource/logs:
    attributes:
      - key: aws.log.group.names
        value: "${log_group_prefix}/application-logs"
        action: upsert

exporters:
  # ------------------------------------------------------------------
  # CloudWatch EMF — structured metrics with dimensions.
  # Namespace matches the POC (OTEL/CustomMetrics) so Harry's dashboards
  # and alarms work without changes.
  # ------------------------------------------------------------------
  awsemf:
    region: "${aws_region}"
    namespace: "${cloudwatch_namespace}"
    log_group_name: "/aws/otel/${environment_name}/metrics"
    log_stream_name: "adot-collector"
    resource_to_telemetry_conversion:
      enabled: true
    # dimension_rollup_option: NoDimensionRollup
    # metric_declarations:
    #   # ---- HTTP server metrics (FastAPI auto-instrumentation) --------
    #   # Matches: OTelLib + all HTTP semantic convention dimensions
    #   - dimensions:
    #       - - "OTelLib"
    #         - "deployment.environment"
    #         - "http.flavor"
    #         - "http.host"
    #         - "http.method"
    #         - "http.scheme"
    #         - "http.server_name"
    #         - "http.status_code"
    #         - "http.target"
    #         - "net.host.port"
    #         - "service.name"
    #         - "service.version"
    #         - "telemetry.sdk.language"
    #         - "telemetry.sdk.name"
    #         - "telemetry.sdk.version"
    #     metric_name_selectors:
    #       - "http.server.duration"
    #       - "http.server.request.size"
    #       - "http.server.response.size"

    #   # ---- HTTP client metrics (outbound requests) -------------------
    #   - dimensions:
    #       - - "OTelLib"
    #         - "deployment.environment"
    #         - "http.flavor"
    #         - "http.host"
    #         - "http.method"
    #         - "http.scheme"
    #         - "http.status_code"
    #         - "net.peer.name"
    #         - "net.peer.port"
    #         - "service.name"
    #         - "service.version"
    #         - "telemetry.sdk.language"
    #         - "telemetry.sdk.name"
    #         - "telemetry.sdk.version"
    #     metric_name_selectors:
    #       - "http.client.duration"

    #   # ---- Simplified service-level rollup ---------------------------
    #   - dimensions:
    #       - - "OTelLib"
    #         - "deployment.environment"
    #         - "service.name"
    #         - "http.status_code"
    #         - "http.method"
    #     metric_name_selectors:
    #       - "http.server.duration"
    #       - "http.client.duration"

    #   # ---- Kafka consumer group lag (Prometheus scrape) --------------
    #   - dimensions:
    #       - - "consumergroup"
    #         - "topic"
    #     metric_name_selectors:
    #       - "kafka_consumergroup_lag"
    #       - "kafka_consumergroup_lag_sum"

    #   # ---- Pod restart count (kube-state-metrics) --------------------
    #   - dimensions:
    #       - - "pod"
    #         - "namespace"
    #     metric_name_selectors:
    #       - "kube_pod_container_status_restarts_total"

    #   # ---- Application custom metrics (consumer instrumentation) -----
    #   - dimensions:
    #       - - "consumer_app"
    #         - "consumer_group"
    #     metric_name_selectors:
    #       - "messages_consumed_total"
    #       - "messages_consumed_per_minute"
    #       - "processing_errors_total"
    #       - "pg_connection_errors_total"
    #       - "pg_pool_exhaustion_total"

  # ------------------------------------------------------------------
  # CloudWatch Logs — single log group for all services, matching the
  # POC structure. The service.name resource attribute is preserved on
  # every log record so CloudWatch Logs Insights can still filter per
  # service without separate log groups.
  # ------------------------------------------------------------------
  awscloudwatchlogs:
    region: "${aws_region}"
    log_group_name: "${log_group_prefix}/application-logs"
    log_stream_name: "otel-logs"

  # ------------------------------------------------------------------
  # AWS X-Ray — traces from instrumented consumers
  # Indexed log group names enable "View in CloudWatch Logs" from X-Ray.
  # ------------------------------------------------------------------
  awsxray:
    region: "${aws_region}"
    indexed_attributes:
      - "deployment.environment"
      - "trace_id"
      - "request_id"
      - "consumer_group"
      - "kafka_topic"

  # ------------------------------------------------------------------
  # Debug (disabled in production — set verbosity to "none" to silence)
  # ------------------------------------------------------------------
  debug:
    verbosity: basic

service:
  extensions:
    - health_check
  pipelines:
    # Metrics: Prometheus scrape (consumer lag + pod restarts) → CloudWatch EMF
    metrics/consumer_lag:
      receivers:
        - prometheus
      processors:
        - memory_limiter
        - resourcedetection
        - attributes/add_environment
      exporters:
        - awsemf

    # Metrics: Application signals (OTLP direct + Kafka) → CloudWatch EMF
    metrics/app:
      receivers:
        - otlp
        - kafka/metrics
      processors:
        - memory_limiter
        - attributes/add_environment
      exporters:
        - awsemf

    # Traces: all services → X-Ray.
    # service.name is preserved on each span for the X-Ray service map.
    # resource/traces injects aws.log.group.names for the
    # "View in CloudWatch Logs" link in X-Ray.
    traces:
      receivers:
        - otlp
        - kafka/traces
      processors:
        - memory_limiter
        - resourcedetection
        - attributes/add_environment
        - resource/traces
      exporters:
        - awsxray

    # Logs: all services → single CloudWatch Logs group.
    # Use CloudWatch Logs Insights filter on service.name to isolate
    # per-service logs within the shared group.
    logs:
      receivers:
        - otlp
        - kafka/logs
      processors:
        - memory_limiter
        - attributes/add_environment
        - resource/logs
      exporters:
        - awscloudwatchlogs

  telemetry:
    logs:
      level: info
    metrics:
      address: "0.0.0.0:8888"