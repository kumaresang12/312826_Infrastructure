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

  kafka_optional_ssm_map = var.enable_kafka_topics ? zipmap(
    try(data.aws_ssm_parameters_by_path.kafka_optional_settings[0].names, []),
    try(data.aws_ssm_parameters_by_path.kafka_optional_settings[0].values, [])
  ) : {}

  kafka_ssl_ca_location_parameter_name = contains(
    keys(local.kafka_optional_ssm_map),
    "${local.ssm_prefix}/kafka/ssl_ca_location"
  ) ? "${local.ssm_prefix}/kafka/ssl_ca_location" : null
}
