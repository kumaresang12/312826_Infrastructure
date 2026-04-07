# =============================================================================
# OTEL/ADOT Module — Main Configuration
# =============================================================================
# Deploys the AWS Distro for OpenTelemetry (ADOT) Collector on EKS.
# Provides: metrics collection, log routing, trace forwarding to CloudWatch.
# Also provisions CloudWatch Alarms and a Dashboard for the three audit
# consumer applications (domain-event-router, audit-events-consumer,
# decision-audit-consumer).
# =============================================================================

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# ----------------------------------------------------------------------------
# EKS — resolve cluster details for Kubernetes/Helm providers
# ----------------------------------------------------------------------------
data "aws_eks_cluster" "cluster" {
  name = local.eks_cluster_name
}

data "aws_eks_cluster_auth" "cluster" {
  name = local.eks_cluster_name
}

provider "kubernetes" {
  host                   = data.aws_eks_cluster.cluster.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.cluster.certificate_authority[0].data)
  token                  = data.aws_eks_cluster_auth.cluster.token
}

provider "helm" {
  kubernetes {
    host                   = data.aws_eks_cluster.cluster.endpoint
    cluster_ca_certificate = base64decode(data.aws_eks_cluster.cluster.certificate_authority[0].data)
    token                  = data.aws_eks_cluster_auth.cluster.token
  }
}

# ----------------------------------------------------------------------------
# Namespace
# ----------------------------------------------------------------------------
resource "kubernetes_namespace" "adot" {
  metadata {
    name = var.adot_namespace

    labels = {
      name        = var.adot_namespace
      environment = var.environment_name
      managed-by  = "terraform"
    }
  }
}

# ----------------------------------------------------------------------------
# ServiceAccount — annotated for IRSA so the collector can write to CloudWatch
# ----------------------------------------------------------------------------
resource "kubernetes_service_account" "adot_collector" {
  metadata {
    name      = var.adot_service_account_name
    namespace = kubernetes_namespace.adot.metadata[0].name

    annotations = {
      "eks.amazonaws.com/role-arn" = aws_iam_role.adot_collector.arn
    }

    labels = {
      app         = "adot-collector"
      environment = var.environment_name
      managed-by  = "terraform"
    }
  }

  depends_on = [aws_iam_role.adot_collector]
}

# ----------------------------------------------------------------------------
# ADOT Collector ConfigMap
# Rendered from config/adot-collector-config.yaml (templatefile)
# ----------------------------------------------------------------------------
resource "kubernetes_config_map" "adot_collector_config" {
  metadata {
    name      = "adot-collector-config"
    namespace = kubernetes_namespace.adot.metadata[0].name

    labels = {
      app         = "adot-collector"
      environment = var.environment_name
      managed-by  = "terraform"
    }
  }

  data = {
    "adot-collector-config.yaml" = templatefile("${path.module}/config/adot-collector-config.yaml", {
      aws_region            = var.aws_region
      environment_name      = var.environment_name
      cloudwatch_namespace  = var.cloudwatch_metric_namespace
      log_group_prefix      = var.consumer_log_group_prefix
      kafka_namespace       = var.kafka_namespace
      kafka_exporter_port   = var.kafka_exporter_port
    })
  }

  depends_on = [kubernetes_namespace.adot]
}

# ----------------------------------------------------------------------------
# ADOT Collector — Helm release
# Uses the opentelemetry-collector chart; image overridden to the ADOT image.
# ----------------------------------------------------------------------------
resource "helm_release" "adot_collector" {
  name       = var.adot_release_name
  repository = "https://open-telemetry.github.io/opentelemetry-helm-charts"
  chart      = "opentelemetry-collector"
  version    = var.adot_chart_version
  namespace  = kubernetes_namespace.adot.metadata[0].name
  timeout    = 300
  wait       = true

  # Use the ADOT image instead of the upstream OTel image
  set {
    name  = "image.repository"
    value = "public.ecr.aws/aws-observability/aws-otel-collector"
  }
  set {
    name  = "image.tag"
    value = var.adot_image_tag
  }

  # Deploy as a Deployment (single collector) — change to daemonset for node-level metrics
  set {
    name  = "mode"
    value = var.adot_deployment_mode
  }

  # Bind the IRSA service account
  set {
    name  = "serviceAccount.create"
    value = "false"
  }
  set {
    name  = "serviceAccount.name"
    value = kubernetes_service_account.adot_collector.metadata[0].name
  }

  # Mount the config from the ConfigMap we created above
  set {
    name  = "configMap.create"
    value = "false"
  }
  set {
    name  = "configMap.existingName"
    value = kubernetes_config_map.adot_collector_config.metadata[0].name
  }

  # Resources
  set {
    name  = "resources.requests.cpu"
    value = var.adot_resources.requests_cpu
  }
  set {
    name  = "resources.requests.memory"
    value = var.adot_resources.requests_memory
  }
  set {
    name  = "resources.limits.cpu"
    value = var.adot_resources.limits_cpu
  }
  set {
    name  = "resources.limits.memory"
    value = var.adot_resources.limits_memory
  }

  depends_on = [
    kubernetes_namespace.adot,
    kubernetes_service_account.adot_collector,
    kubernetes_config_map.adot_collector_config,
    aws_iam_role_policy_attachment.adot_collector,
  ]
}
