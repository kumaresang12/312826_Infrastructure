# =============================================================================
# SecGov Module — invokes sub-modules (products pattern)
# =============================================================================

# =============================================================================
# EKS Cluster Data Source
# =============================================================================

data "aws_eks_cluster" "cluster" {
  name = local.eks_cluster_name
}

data "aws_eks_cluster_auth" "cluster" {
  name = local.eks_cluster_name
}

# =============================================================================
# Providers
# =============================================================================

provider "aws" {
  region = var.aws_region

  ignore_tags {
    keys = ["EnvironmentType"]
  }
}

provider "kubernetes" {
  host                   = data.aws_eks_cluster.cluster.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.cluster.certificate_authority[0].data)
  token                  = data.aws_eks_cluster_auth.cluster.token
}

provider "kubectl" {
  host                   = data.aws_eks_cluster.cluster.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.cluster.certificate_authority[0].data)
  token                  = data.aws_eks_cluster_auth.cluster.token
  load_config_file       = false
}

provider "helm" {
  kubernetes {
    host                   = data.aws_eks_cluster.cluster.endpoint
    cluster_ca_certificate = base64decode(data.aws_eks_cluster.cluster.certificate_authority[0].data)
    token                  = data.aws_eks_cluster_auth.cluster.token
  }
}

# Keycloak provider — connects to the existing Keycloak instance in the cluster.
# initial_login = false so the provider does not fail when enable_tenant_setup = false
# (keycloak_provider_url is empty string in that case and no resources are created).
# username is sourced from SSM (local.keycloak_admin_user) so that any admin credential
# rotation is automatically picked up without requiring a variable update or CI secret change.
provider "keycloak" {
  client_id     = "admin-cli"
  username      = local.keycloak_admin_user
  password      = var.keycloak_admin_password
  url           = local.keycloak_provider_url
  initial_login = false
}

# =============================================================================
# Sub-Module: S3 + IRSA
# =============================================================================

module "s3" {
  count  = var.enable_s3 ? 1 : 0
  source = "./modules/s3"

  environment_name      = var.environment_name
  client_id             = var.client_id
  eks_oidc_provider_arn = local.eks_oidc_provider_arn
  eks_oidc_provider_url = local.eks_oidc_provider_url
  service_account_name  = var.secgov_service_account_name
  secgov_namespace      = var.secgov_namespace
  create_namespace      = var.create_namespace

  tags = local.common_tags
}

# =============================================================================
# Sub-Module: Keycloak Tenant Setup
# Creates the tenant_a realm, 4 OIDC clients, 6 test users, client roles,
# user-role assignments, and OBO scope mappings on the existing Keycloak
# instance. Enabled for sandbox (devops17) and development (dev01).
# =============================================================================

module "keycloak_tenant" {
  count  = var.enable_tenant_setup ? 1 : 0
  source = "./modules/keycloak-tenant"

  realm_name = var.tenant_realm_name
  region     = var.tenant_region != "" ? var.tenant_region : var.aws_region

  marketplace_backend_core_client_id = var.tenant_marketplace_backend_core_client_id
  marketplace_web_core_client_id     = var.tenant_marketplace_web_core_client_id
  canvas_backend_core_client_id      = var.tenant_canvas_backend_core_client_id
  canvas_web_core_client_id          = var.tenant_canvas_web_core_client_id

  users_password = var.tenant_users_password

  keycloak_url            = local.keycloak_provider_url
  keycloak_admin_user     = local.keycloak_admin_user
  keycloak_admin_password = var.keycloak_admin_password
}

# =============================================================================
# Sub-Module: Kafka Topics
# =============================================================================

module "kafka_topic" {
  for_each = var.enable_kafka_topics ? local.kafka_topic_definitions : {}
  source   = "./modules/kafka-topic"

  kafka_namespace     = var.kafka_namespace
  kafka_cluster_name  = var.kafka_cluster_name
  topic_resource_name = each.key
  topic_name          = each.value.topic_name
  topic_partitions    = each.value.partitions
  topic_replicas      = var.kafka_topic_replication_factor
  topic_min_insync    = var.kafka_topic_min_insync_replicas
  topic_retention_ms  = var.kafka_topic_retention_ms
  topic_segment_bytes = var.kafka_topic_segment_bytes
}

# =============================================================================
# Kafka User with SASL/SSL Authentication
# =============================================================================
# Note: Strimzi User Operator manages the KafkaUser credentials and stores the
# generated SCRAM-SHA-512 password in a secret named after the KafkaUser (secgov-app).

resource "kubernetes_manifest" "secgov_kafka_user" {
  count = var.enable_kafka_topics && var.enable_kafka_user ? 1 : 0

  manifest = {
    apiVersion = "kafka.strimzi.io/v1beta2"
    kind       = "KafkaUser"
    metadata = {
      name      = var.kafka_sasl_username
      namespace = var.kafka_namespace
      labels = {
        "strimzi.io/cluster" = var.kafka_cluster_name
        "app"                = "secgov"
        "component"          = "evidence-api"
      }
    }
    spec = {
      authentication = {
        type = "scram-sha-512"
      }
      authorization = {
        type = "simple"
        acls = concat(
          [
            for topic in values(local.kafka_topic_definitions) : {
              resource = {
                type = "topic"
                name = topic.topic_name
              }
              operations = ["Read", "Write", "Describe", "Create"]
              host       = "*"
            }
          ],
          [
            for group in local.secgov_consumer_groups : {
              resource = {
                type = "group"
                name = group
              }
              operations = ["Read", "Describe"]
              host       = "*"
            }
          ]
        )
      }
    }
  }

  depends_on = [
    module.kafka_topic
  ]
}

# Data source to fetch the Strimzi-generated KafkaUser secret containing the SCRAM password.
# Strimzi's User Operator creates this secret after the KafkaUser is reconciled.
# Note: Uses try() with empty string fallback in case secret doesn't exist yet (Strimzi reconciliation delay)
data "kubernetes_secret_v1" "secgov_kafka_user_managed" {
  count = var.enable_kafka_topics && var.enable_kafka_user ? 1 : 0

  metadata {
    name      = var.kafka_sasl_username
    namespace = var.kafka_namespace
  }

  depends_on = [kubernetes_manifest.secgov_kafka_user]
}

# =============================================================================
# Kafka User for Decision Audit Events Consumer (dedicated, least-privilege)
# =============================================================================
# Note: Dedicated KafkaUser with ACLs only for decision audit events topic and consumer group.
# Strimzi User Operator manages credentials and stores the SCRAM-SHA-512 password in a secret.

resource "kubernetes_manifest" "decision_audit_kafka_user" {
  count = var.enable_kafka_topics && var.enable_kafka_user ? 1 : 0

  manifest = {
    apiVersion = "kafka.strimzi.io/v1beta2"
    kind       = "KafkaUser"
    metadata = {
      name      = var.kafka_decision_audit_sasl_username
      namespace = var.kafka_namespace
      labels = {
        "strimzi.io/cluster" = var.kafka_cluster_name
        "app"                = "decision-audit-consumer"
        "component"          = "audit-consumer"
      }
    }
    spec = {
      authentication = {
        type = "scram-sha-512"
      }
      authorization = {
        type = "simple"
        acls = concat(
          [
            {
              resource = {
                type = "topic"
                name = local.kafka_topic_definitions["secgov-decision-audit-events"].topic_name
              }
              operations = ["Read", "Write", "Describe"]
              host       = "*"
            }
          ],
          [
            {
              resource = {
                type = "group"
                name = var.kafka_decision_audit_consumer_group
              }
              operations = ["Read", "Describe"]
              host       = "*"
            }
          ]
        )
      }
    }
  }

  depends_on = [
    module.kafka_topic
  ]
}

# Data source to fetch the Strimzi-generated KafkaUser secret for decision audit consumer.
data "kubernetes_secret_v1" "decision_audit_kafka_user_managed" {
  count = var.enable_kafka_topics && var.enable_kafka_user ? 1 : 0

  metadata {
    name      = var.kafka_decision_audit_sasl_username
    namespace = var.kafka_namespace
  }

  depends_on = [kubernetes_manifest.decision_audit_kafka_user]
}

# Copy the decision-audit Kafka secret to the decision-audit-events namespace
# so the pod can reference it without cross-namespace issues
resource "kubernetes_secret_v1" "decision_audit_kafka_secret_copy" {
  count = var.enable_kafka_topics && var.enable_kafka_user ? 1 : 0

  metadata {
    name      = var.kafka_decision_audit_sasl_username
    namespace = var.audit_consumer_namespace_decision_audit_events
  }

  type = "Opaque"

  data = {
    username = base64encode(var.kafka_decision_audit_sasl_username)
    password = data.kubernetes_secret_v1.decision_audit_kafka_user_managed[0].data["password"]
  }

  depends_on = [data.kubernetes_secret_v1.decision_audit_kafka_user_managed]
}
# =============================================================================
# Sub-Module: Audit Aurora Database
# =============================================================================

module "audit_aurora" {
  count  = var.enable_audit ? 1 : 0
  source = "./modules/audit-aurora"

  environment_name = var.environment_name

  # Audit Configuration
  audit_namespace     = var.audit_namespace
  audit_database_name = var.audit_database_name
  audit_db_user       = var.audit_db_user
  audit_db_password   = var.audit_db_password

  # Schema Configuration
  audit_db_schema = var.audit_database_schema

  # Aurora/PostgreSQL Configuration
  aurora_endpoint           = local.aurora_endpoint
  postgresql_admin_user     = var.postgresql_admin_user
  postgresql_admin_password = var.postgresql_admin_password
  postgresql_port           = var.postgresql_port
  postgresql_ssl_mode       = var.postgresql_ssl_mode

  # Database Init Job Configuration
  db_init_image           = var.db_init_image
  flyway_image            = var.flyway_image
  db_init_job_ttl_seconds = var.db_init_job_ttl_seconds
  flyway_baseline_version = var.flyway_baseline_version

  tags = local.common_tags
}

# =============================================================================
# Config-driven import: adopt an existing CloudWatch log group that ADOT
# created before Terraform began managing it (ResourceAlreadyExistsException
# guard). Set import_adot_log_group = true in the environment tfvars, run
# `tofu apply`, then revert to false. The for_each makes this a no-op for
# fresh environments where the log group does not yet exist.
# Requires OpenTofu >= 1.7.0 (for_each support in import blocks).
# =============================================================================

import {
  for_each = var.enable_otel_monitoring && var.import_adot_log_group ? toset(["this"]) : toset([])
  to       = module.otel_monitoring[0].aws_cloudwatch_log_group.application_logs
  id       = "${coalesce(var.otel_consumer_log_group_prefix, "/riai/${var.environment_name}/audit-consumers")}/application-logs"
}

# =============================================================================
# Sub-Module: OTel Monitoring
# Deploys the ADOT Collector on EKS and provisions CloudWatch alarms,
# dashboards, log groups, and metric filters for the three audit consumer
# applications (domain-event-router, audit-events-consumer,
# decision-audit-consumer). Enabled when enable_otel_monitoring = true.
# =============================================================================

module "otel_monitoring" {
  count  = var.enable_otel_monitoring ? 1 : 0
  source = "./modules/otel-monitoring"

  # AWS / Environment
  aws_region       = var.aws_region
  environment_name = var.environment_name
  client_id        = var.client_id

  # EKS / OIDC — sourced from SSM via secgov locals
  eks_cluster_name      = local.eks_cluster_name
  eks_oidc_provider_arn = local.eks_oidc_provider_arn
  eks_oidc_provider_url = local.eks_oidc_provider_url

  # ADOT Collector
  adot_namespace            = var.adot_namespace
  adot_service_account_name = var.adot_service_account_name
  adot_release_name         = var.adot_release_name
  adot_chart_version        = var.adot_chart_version
  adot_image_tag            = var.adot_image_tag
  adot_deployment_mode      = var.adot_deployment_mode
  adot_resources            = var.adot_resources

  # Kafka — Prometheus scrape config + OTel Kafka receivers
  kafka_namespace          = var.kafka_namespace
  kafka_cluster_name       = var.kafka_cluster_name
  kafka_exporter_port      = var.kafka_exporter_port
  kafka_bootstrap_servers  = var.enable_kafka_topics ? data.aws_ssm_parameter.kafka_bootstrap_servers[0].value : "${var.kafka_cluster_name}-kafka-bootstrap.${var.kafka_namespace}.svc.cluster.local:9092"
  kafka_security_protocol  = var.kafka_security_protocol
  kafka_sasl_mechanism     = var.kafka_sasl_mechanism
  kafka_sasl_username      = var.enable_kafka_user ? var.kafka_sasl_username : ""
  kafka_sasl_password      = (var.enable_kafka_topics && var.enable_kafka_user) ? data.kubernetes_secret_v1.secgov_kafka_user_managed[0].data["password"] : ""
  kafka_otel_topic_logs    = coalesce(var.kafka_topic_logs, "otel-logs")
  kafka_otel_topic_traces  = coalesce(var.kafka_topic_traces, "otel-traces")
  kafka_otel_topic_metrics = coalesce(var.kafka_topic_metrics, "otel-metrics")

  # Consumer Applications — each consumer runs in its own namespace
  consumer_namespaces = {
    domain_event_router   = var.audit_consumer_namespace_domain_event_router
    audit_events          = var.audit_consumer_namespace_audit_events
    decision_audit_events = var.audit_consumer_namespace_decision_audit_events
  }
  security_api_namespace    = var.security_api_namespace
  consumer_log_group_prefix = coalesce(var.otel_consumer_log_group_prefix, "/riai/${var.environment_name}/audit-consumers")
  log_retention_days        = var.otel_log_retention_days

  # CloudWatch
  cloudwatch_metric_namespace = coalesce(var.otel_cloudwatch_metric_namespace, "RIAI/${var.environment_name}/AuditConsumers")

  # Alarm Thresholds
  consumer_lag_threshold            = var.otel_consumer_lag_threshold
  lag_alarm_evaluation_periods      = var.otel_lag_alarm_evaluation_periods
  pod_restart_threshold             = var.otel_pod_restart_threshold
  no_consumption_evaluation_periods = var.otel_no_consumption_evaluation_periods
  pg_error_threshold                = var.otel_pg_error_threshold
  alert_email                       = var.otel_alert_email

  tags = local.common_tags
}

