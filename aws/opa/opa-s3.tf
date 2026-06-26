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

  lifecycle {
    ignore_changes = [
      # Dynatrace OneAgent Operator adds this label dynamically
      metadata[0].labels["dynakube.internal.dynatrace.com/instance"],
    ]
  }
}


# Create S3 bucket for storing OPA bundles
resource "aws_s3_bucket" "opa_s3_configmap" {
  bucket = "${lower(var.client_id)}-${var.environment_name}-opa-configmap"

  tags = local.common_tags
}

# Enable versioning on S3 bucket
resource "aws_s3_bucket_versioning" "opa_s3_versioning" {
  bucket = aws_s3_bucket.opa_s3_configmap.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_object" "prefix_opa" {
  bucket  = aws_s3_bucket.opa_s3_configmap.id
  key     = "opa/"
  content = "" # empty object
}

resource "aws_s3_object" "prefix_bundles" {
  bucket  = aws_s3_bucket.opa_s3_configmap.id
  key     = "opa/bundles/"
  content = ""
}

# Persistence prefix for OPA Data API writes (mounted via Mountpoint for S3 CSI driver)
resource "aws_s3_object" "prefix_data" {
  bucket  = aws_s3_bucket.opa_s3_configmap.id
  key     = "opa/data/"
  content = ""
}

# Upload OPA bundle to S3
resource "aws_s3_object" "opa_bundle" {
  count = length(fileset(path.module, "opa-config/bundle.tar.gz")) > 0 ? 1 : 0

  bucket = aws_s3_bucket.opa_s3_configmap.id
  key    = "opa/bundles/bundle.tar.gz"
  source = "${path.module}/opa-config/bundle.tar.gz"

  # source_hash is the authoritative change-detection trigger for the AWS
  # provider: whenever the local file's MD5 changes, OpenTofu re-uploads the
  # object regardless of what is stored in state. etag mirrors the hash so the
  # S3 object's ETag attribute stays accurate after upload.
  source_hash = filemd5("${path.module}/opa-config/bundle.tar.gz")
  etag        = filemd5("${path.module}/opa-config/bundle.tar.gz")

  # Metadata tags for tracking
  metadata = {
    "policy-version"   = var.opa_policy_version
    "semantic-version" = var.opa_semantic_version
    "git-revision"     = var.opa_revision
    "github-run-id"    = var.opa_github_run_id
    "environment"      = var.environment_name
    "bundle-type"      = "opa-bundle"
  }

  tags = local.common_tags
}

# =============================================================================
# Seed sample OPA data to the S3 File System prefix (opa/data/)
# =============================================================================
# Each JSON file under opa-config/data/ is uploaded to S3 at opa/data/<name>
# and exposed at /var/opa/data/<name> by the Mountpoint S3 CSI driver.
#
# File-to-OPA-path convention (how the sidecar derives the REST path):
#   poc.json           -> GET /v1/data/poc           -> data.poc
#   business_units.json-> GET /v1/data/business_units-> data.business_units
#   roles.json         -> GET /v1/data/roles         -> data.roles
#
# Do NOT add files named data.json at the root — OPA merges those at root
# level but the sidecar would derive path "data" (data.data) which is wrong.
# =============================================================================
locals {
  opa_data_files = fileset("${path.module}/opa-config/data", "**/*.json")
}

resource "aws_s3_object" "opa_data_seed" {
  for_each = local.opa_data_files

  bucket       = aws_s3_bucket.opa_s3_configmap.id
  key          = "opa/data/${each.value}"
  source       = "${path.module}/opa-config/data/${each.value}"
  source_hash  = filemd5("${path.module}/opa-config/data/${each.value}")
  etag         = filemd5("${path.module}/opa-config/data/${each.value}")
  content_type = "application/json"

  tags = merge(local.common_tags, {
    "data-type" = "opa-sample-data"
  })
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
# S3: Build Policy Document
############################
data "aws_iam_policy_document" "opa_s3_read" {
  statement {
    sid     = "ListBucketForPrefix"
    effect  = "Allow"
    actions = ["s3:ListBucket"]

    resources = [
      aws_s3_bucket.opa_s3_configmap.arn
    ]

    # only list the required prefix
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["opa/bundles/*"]
    }
  }

  statement {
    sid     = "ReadOnlyOPABundles"
    effect  = "Allow"
    actions = ["s3:GetObject"]

    resources = [
      "${aws_s3_bucket.opa_s3_configmap.arn}/opa/bundles/*"
    ]
  }
}

# S3 Read Policy for OPA bundles
resource "aws_iam_policy" "opa_s3_read" {
  name        = "${lower(var.client_id)}-${var.environment_name}-opa-s3-bundle-read"
  description = "Read OPA bundles from ${aws_s3_bucket.opa_s3_configmap.bucket}/opa/bundles/*"

  policy = data.aws_iam_policy_document.opa_s3_read.json

  tags = local.common_tags
}

# Attach S3 read policy to OPA role
resource "aws_iam_role_policy_attachment" "opa_s3_read_attach" {
  role       = aws_iam_role.opa_bundle_reader.name
  policy_arn = aws_iam_policy.opa_s3_read.arn
}
# =============================================================================
# S3 Persistence Read/Write Policy (for OPA Data API snapshot sidecar)
# =============================================================================
# The Mountpoint for Amazon S3 CSI driver mounts opa/data/ as an S3 File
# System. The data-persistence sidecar (running alongside OPA) needs
# read/write access to this prefix to snapshot and restore Data API state.
# =============================================================================
data "aws_iam_policy_document" "opa_s3_persistence_rw" {
  statement {
    sid     = "ListBucketForPersistencePrefix"
    effect  = "Allow"
    actions = ["s3:ListBucket"]

    resources = [
      aws_s3_bucket.opa_s3_configmap.arn
    ]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["opa/data/*"]
    }
  }

  statement {
    sid    = "ReadWriteOPAPersistence"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:AbortMultipartUpload",
    ]

    resources = [
      "${aws_s3_bucket.opa_s3_configmap.arn}/opa/data/*"
    ]
  }
}

resource "aws_iam_policy" "opa_s3_persistence_rw" {
  name        = "${lower(var.client_id)}-${var.environment_name}-opa-s3-persistence-rw"
  description = "Read/write OPA persistence data in ${aws_s3_bucket.opa_s3_configmap.bucket}/opa/data/*"

  policy = data.aws_iam_policy_document.opa_s3_persistence_rw.json

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "opa_s3_persistence_rw_attach" {
  role       = aws_iam_role.opa_bundle_reader.name
  policy_arn = aws_iam_policy.opa_s3_persistence_rw.arn
}

### Now, once IRSA configuration is ready, let’s create a ConfigMap with the pod’s configuration using opa-runtime-config.yaml:

# Deploy opa-config ConfigMap
resource "kubectl_manifest" "opa_runtime_config" {
  yaml_body = templatefile("${path.module}/opa-config/opa-runtime-config.yaml", {
    namespace = kubernetes_namespace.opa.metadata[0].name
  })

  depends_on = [kubernetes_namespace.opa]
}

### Next step is to deploy the pod which includes two containers, the OPA server and the S3 fetcher. The settings in opa-deploy-s3-sidecar.yaml include all the configuration:

# =============================================================================
# S3 Persistence - PersistentVolume (cluster-scoped, backed by Mountpoint S3 CSI)
# =============================================================================
# Prerequisite: aws-mountpoint-s3-csi-driver EKS add-on must be installed.
# =============================================================================
resource "kubectl_manifest" "opa_s3_persistence_pv" {
  yaml_body = templatefile("${path.module}/opa-config/opa-pv.yaml", {
    namespace   = kubernetes_namespace.opa.metadata[0].name
    bucket_name = aws_s3_bucket.opa_s3_configmap.bucket
    region      = var.aws_region
    environment = var.environment_name
    client_id   = lower(var.client_id)
  })

  depends_on = [
    aws_iam_role_policy_attachment.opa_s3_persistence_rw_attach,
    kubernetes_service_account.opa_sa,
  ]
}

# PersistentVolumeClaim for OPA S3 persistence (namespace-scoped)
resource "kubectl_manifest" "opa_s3_persistence_pvc" {
  yaml_body = templatefile("${path.module}/opa-config/opa-pvc.yaml", {
    namespace   = kubernetes_namespace.opa.metadata[0].name
    environment = var.environment_name
  })

  depends_on = [
    kubernetes_namespace.opa,
    kubectl_manifest.opa_s3_persistence_pv,
  ]
}

# Deploy OPA server and the S3 fetcher sidecar
resource "kubectl_manifest" "opa_deploy_s3_sidecar" {
  yaml_body = templatefile("${path.module}/opa-config/opa-deploy-s3-sidecar.yaml", {
    namespace             = kubernetes_namespace.opa.metadata[0].name
    service_account       = "${lower(var.client_id)}-${var.environment_name}-opa-sa"
    BUNDLE_S3_URI         = format("s3://%s/opa/bundles/bundle.tar.gz", aws_s3_bucket.opa_s3_configmap.bucket)
    SYNC_INTERVAL_SECONDS = var.opa_sync_interval_seconds
    bucket_name           = aws_s3_bucket.opa_s3_configmap.bucket
    region                = var.aws_region
    opa_requests_cpu      = var.opa_requests_cpu
    opa_requests_memory   = var.opa_requests_memory
    opa_limits_cpu        = var.opa_limits_cpu
    opa_limits_memory     = var.opa_limits_memory

    persist_interval_seconds = var.opa_persist_interval_seconds
  })
  wait_for_rollout = false
  depends_on = [
    kubernetes_namespace.opa,
    kubectl_manifest.opa_runtime_config,
    kubernetes_service_account.opa_sa,
    kubernetes_secret.opa_credentials,
    kubectl_manifest.opa_s3_persistence_pvc,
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

