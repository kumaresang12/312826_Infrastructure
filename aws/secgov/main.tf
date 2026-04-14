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
}

provider "kubernetes" {
  host                   = data.aws_eks_cluster.cluster.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.cluster.certificate_authority[0].data)
  token                  = data.aws_eks_cluster_auth.cluster.token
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
  topic_replicas      = local.kafka_effective_replication_factor
  topic_min_insync    = local.kafka_effective_min_insync_replicas
  topic_retention_ms  = local.kafka_effective_retention_ms
  topic_segment_bytes = var.kafka_topic_segment_bytes
}

# =============================================================================
# Kafka User with SASL/SSL Authentication
# =============================================================================

resource "random_password" "secgov_kafka_sasl_password" {
  count = var.enable_kafka_topics ? 1 : 0

  length  = 32
  special = true
}

resource "kubernetes_secret_v1" "secgov_kafka_user_password" {
  count = var.enable_kafka_topics ? 1 : 0

  metadata {
    name      = "${var.kafka_sasl_username}-password"
    namespace = var.kafka_namespace
  }

  type = "Opaque"

  data = {
    password = random_password.secgov_kafka_sasl_password[0].result
  }
}

resource "kubernetes_manifest" "secgov_kafka_user" {
  count = var.enable_kafka_topics ? 1 : 0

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
        password = {
          valueFrom = {
            secretKeyRef = {
              name = kubernetes_secret_v1.secgov_kafka_user_password[0].metadata[0].name
              key  = "password"
            }
          }
        }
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
    module.kafka_topic,
    kubernetes_secret_v1.secgov_kafka_user_password
  ]
}

