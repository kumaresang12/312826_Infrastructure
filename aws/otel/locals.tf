# =============================================================================
# Local Values for OTEL / ADOT
# =============================================================================

locals {
  # SSM Parameter Store prefix — consistent with all other modules
  ssm_prefix = "/${var.environment_name}/riai"

  # EKS cluster name resolved from SSM
  eks_cluster_name = data.aws_ssm_parameter.eks_cluster_name.value

  # ADOT collector OTLP endpoint (in-cluster)
  adot_otlp_endpoint = "http://${var.adot_release_name}-opentelemetry-collector.${var.adot_namespace}.svc.cluster.local:4317"

  # CloudWatch log groups per consumer (used in alarms + metric filters)
  consumer_log_groups = {
    domain_event_router    = "${var.consumer_log_group_prefix}/domain-event-router"
    audit_events_consumer  = "${var.consumer_log_group_prefix}/audit-events-consumer"
    decision_audit_consumer = "${var.consumer_log_group_prefix}/decision-audit-consumer"
  }

  # Consumer group → friendly name mapping (used in alarm names)
  consumer_groups = {
    "domain-event-router-group"    = "domain-event-router"
    "audit-events-consumer-group"  = "audit-events-consumer"
    "decision-audit-consumer-group" = "decision-audit-consumer"
  }

  # Consumers that have PostgreSQL connections (alarm subset)
  pg_consumers = toset([
    "audit-events-consumer",
    "decision-audit-consumer",
  ])

  # Common tags for all resources
  common_tags = merge(var.tags, {
    EnvironmentName = var.environment_name
    EnvironmentType = var.environment_type
    ClientId        = var.client_id
    Product         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
    Application     = "otel"
  })
}
