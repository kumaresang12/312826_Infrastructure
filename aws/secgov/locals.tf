# =============================================================================
# Local Values for SecGov
# =============================================================================

locals {
  # SSM Parameter Store prefix
  ssm_prefix = "/${var.environment_name}/riai"

  # EKS / OIDC values from SSM
  eks_cluster_name      = data.aws_ssm_parameter.eks_cluster_name.value
  eks_oidc_provider_arn = data.aws_ssm_parameter.eks_oidc_provider_arn.value
  eks_oidc_provider_url = data.aws_ssm_parameter.eks_oidc_provider_url.value

  # Aurora Configuration (optional SSM override)
  aurora_endpoint = var.enable_audit && var.use_aurora_ssm ? data.aws_ssm_parameter.aurora_endpoint[0].value : var.aurora_endpoint

  # Keycloak external URL — always sourced from SSM; used for outputs and SSM writes
  # so downstream consumers receive the stable ingress URL, not a CI tunnel address.
  keycloak_external_url = var.enable_tenant_setup ? data.aws_ssm_parameter.keycloak_external_url[0].value : ""

  # URL used by the Keycloak provider and tenant module. In CI/CD the override takes
  # precedence so the runner can reach Keycloak via a kubectl port-forward tunnel.
  keycloak_provider_url = var.enable_tenant_setup ? (
    var.keycloak_url_override != "" ? var.keycloak_url_override : data.aws_ssm_parameter.keycloak_external_url[0].value
  ) : ""

  # Common tags for all resources
  common_tags = merge(var.tags, {
    EnvironmentName = var.environment_name
    EnvironmentType = var.environment_type
    ClientId        = var.client_id
    Product         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
    Application     = "secgov"
  })

  kafka_topic_replication_factor_by_environment = {
    sandbox     = 1
    development = 1
    test        = 2
    staging     = 2
    performance = 3
    production  = 3
  }

  kafka_topic_retention_ms_by_environment = {
    sandbox     = 604800000
    development = 1209600000
    test        = 1209600000
    staging     = 1209600000
    performance = 1209600000
    production  = 2592000000
  }

  kafka_topic_min_insync_replicas_by_environment = {
    sandbox     = 1
    development = 1
    test        = 1
    staging     = 1
    performance = 2
    production  = 2
  }

  kafka_effective_replication_factor = coalesce(
    var.kafka_topic_replication_factor,
    lookup(local.kafka_topic_replication_factor_by_environment, var.environment_type, 1)
  )

  kafka_effective_retention_ms = coalesce(
    var.kafka_topic_retention_ms,
    lookup(local.kafka_topic_retention_ms_by_environment, var.environment_type, 1209600000)
  )

  kafka_effective_min_insync_replicas = coalesce(
    var.kafka_topic_min_insync_replicas,
    lookup(local.kafka_topic_min_insync_replicas_by_environment, var.environment_type, 1)
  )

  kafka_topic_definitions = {
    "secgov-audit-events" = {
      topic_name = "secgov.audit.events"
      partitions = var.kafka_topic_partitions.audit_events
    }
    "secgov-decision-audit-events" = {
      topic_name = "secgov.decision.audit.events"
      partitions = var.kafka_topic_partitions.decision_audit_events
    }
  }

  # Consumer groups for ACL configuration
  secgov_consumer_groups = [
    "domain-event-router-group",
    "audit-events-consumer-group",
    "decision-audit-consumer-group"
  ]
}
