# =============================================================================
# OTel Monitoring Sub-Module — Local Values
# =============================================================================

locals {
  # In-cluster OTLP gRPC endpoint — used by instrumented pods and written to SSM
  adot_otlp_endpoint = "http://${var.adot_release_name}-opentelemetry-collector.${var.adot_namespace}.svc.cluster.local:4317"

  # Consumer group → friendly app-name mapping (used in alarm names and dimensions)
  consumer_groups = {
    "domain-event-router-group"     = "domain-event-router"
    "audit-events-consumer-group"   = "audit-events-consumer"
    "decision-audit-consumer-group" = "decision-audit-consumer"
  }

  # Consumers that have PostgreSQL connections (alarm subset)
  pg_consumers = toset([
    "audit-events-consumer",
    "decision-audit-consumer",
  ])
}
