# Create the OPA namespace
resource "kubernetes_namespace" "opa" {
  metadata {
    name = var.opa_namespace

    labels = {
      name        = var.opa_namespace
      environment = var.environment_name
      managed-by  = "terraform"
    }
  }
}


# Create S3 bucket for storing OPA bundles
resource "aws_s3_bucket" "opa_s3_configmap" {
  bucket = "${lower(var.client_id)}-${var.environment_name}-opa-configmap"

  tags = local.common_tags
}

resource "aws_s3_object" "prefix_opa" {
  bucket = aws_s3_bucket.opa_s3_configmap.id
  key    = "opa/"
  content = ""                      # leeres Objekt
}

resource "aws_s3_object" "prefix_bundles" {
  bucket = aws_s3_bucket.opa_s3_configmap.id
  key    = "opa/bundles/"
  content = ""
}

resource "aws_s3_object" "prefix_poc" {
  bucket = aws_s3_bucket.opa_s3_configmap.id
  key    = "opa/bundles/poc/"
  content = ""
}

data "aws_caller_identity" "current" {}

# =============================================================================
# OIDC Configuration for IRSA (IAM Roles for Service Accounts)
# Uses values from SSM Parameter Store (populated by Foundation pipeline)
# =============================================================================
locals {
  # OIDC ID extracted from the SSM-provided URL
  oidc_id = replace(local.eks_oidc_provider_url, "https://oidc.eks.${var.aws_region}.amazonaws.com/id/", "")
}

# Service Account for OPA with IRSA
resource "kubernetes_service_account" "opa_sa" {
  metadata {
    name      = "${lower(var.client_id)}-${var.environment_name}-opa-sa"
    namespace = kubernetes_namespace.opa.metadata[0].name
    annotations = {
      "eks.amazonaws.com/role-arn" = aws_iam_role.opa_bundle_reader.arn
    }
  }

  depends_on = [kubernetes_namespace.opa]
}

# IAM Role for OPA to read S3 bundles (IRSA)
resource "aws_iam_role" "opa_bundle_reader" {
  name = "${lower(var.client_id)}-${var.environment_name}-opa-bundle-reader"

  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Principal = {
          Federated = local.eks_oidc_provider_arn
        },
        Action = "sts:AssumeRoleWithWebIdentity",
        Condition = {
          StringEquals = {
            "${local.oidc_issuer_id}:sub" = "system:serviceaccount:${var.opa_namespace}:${lower(var.client_id)}-${var.environment_name}-opa-sa",
            "${local.oidc_issuer_id}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = local.common_tags
}




### Next is to attached the S3 permissions to the role with another json policy document (opa-s3-read.json):

############################
# S3: Policy-Dokument bauen
############################
data "aws_iam_policy_document" "opa_s3_read" {
  statement {
    sid     = "ListBucketForPrefix"
    effect  = "Allow"
    actions = ["s3:ListBucket"]

    resources = [
      aws_s3_bucket.opa_s3_configmap.arn
    ]

    # nur den benötigten Prefix listen
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["opa/bundles/poc/*"]
    }
  }

  statement {
    sid     = "ReadOnlyOPABundles"
    effect  = "Allow"
    actions = ["s3:GetObject"]

    resources = [
      "${aws_s3_bucket.opa_s3_configmap.arn}/opa/bundles/poc/*"
    ]
  }
}

# S3 Read Policy for OPA bundles
resource "aws_iam_policy" "opa_s3_read" {
  name        = "${lower(var.client_id)}-${var.environment_name}-opa-s3-bundle-read"
  description = "Read OPA bundles from ${aws_s3_bucket.opa_s3_configmap.bucket}/opa/bundles/poc/*"

  policy = data.aws_iam_policy_document.opa_s3_read.json

  tags = local.common_tags
}

# Attach S3 read policy to OPA role
resource "aws_iam_role_policy_attachment" "opa_s3_read_attach" {
  role       = aws_iam_role.opa_bundle_reader.name
  policy_arn = aws_iam_policy.opa_s3_read.arn
}


### Now, once IRSA configuration is ready, let’s create a ConfigMap with the pod’s configuration using opa-runtime-config.yaml:

# Deploy opa-config ConfigMap
resource "kubectl_manifest" "opa_runtime_config" {
  yaml_body = templatefile("${path.module}/opa-config/opa-runtime-config.yaml", {
    namespace       = kubernetes_namespace.opa.metadata[0].name
  })

  depends_on = [kubernetes_namespace.opa]
}

### Next step is to deploy the pod which includes two containers, the OPA server and the S3 fetcher. The settings in opa-deploy-s3-sidecar.yaml include all the configuration:

# Deploy OPA server and the S3 fetcher sidecar
resource "kubectl_manifest" "opa_deploy_s3_sidecar" {
  yaml_body = templatefile("${path.module}/opa-config/opa-deploy-s3-sidecar.yaml", {
    namespace             = kubernetes_namespace.opa.metadata[0].name
    service_account       = "${lower(var.client_id)}-${var.environment_name}-opa-sa"
    BUNDLE_S3_URI         = format("s3://%s/opa/bundles/poc/bundle.tar.gz", aws_s3_bucket.opa_s3_configmap.bucket)
    SYNC_INTERVAL_SECONDS = var.opa_sync_interval_seconds
    bucket_name           = aws_s3_bucket.opa_s3_configmap.bucket
    region                = var.aws_region
  })
  wait_for_rollout = false
  depends_on = [
    kubernetes_namespace.opa,
    kubectl_manifest.opa_runtime_config,
    kubernetes_service_account.opa_sa
  ]
}


# Deploy as a cluster service 
resource "kubectl_manifest" "opa_deployment_cluster_service" {
  yaml_body = templatefile("${path.module}/opa-config/opa-svc.yaml", {
    namespace = kubernetes_namespace.opa.metadata[0].name
  })

  depends_on = [
    kubernetes_namespace.opa,
    kubectl_manifest.opa_deploy_s3_sidecar
  ]
}


### And this is the definition of the cluster service (opa-svc.yaml) - already there from POC
/*
# Deploy opa-config ConfigMap
resource "kubectl_manifest" "opa_runtime_config" {
  yaml_body = templatefile("${path.module}/opa-config/opa-svc.yaml", {
    namespace       = kubernetes_namespace.opa.metadata[0].name
  })

  depends_on = [kubernetes_namespace.opa]
}

*/

