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

# Lifecycle rules for the OPA S3 bucket.
#
# Rule 1 — opa/data/ (high-churn): the data-persistence sidecar overwrites
# files every opa_persist_interval_seconds seconds, creating a new S3 version
# each time. Non-current versions expire after opa_s3_noncurrent_version_days
# (default 30). Expired delete markers are also cleaned up automatically.
#
# Rule 2 — opa/bundles/ (low-churn): expire non-current versions older than
# opa_s3_noncurrent_version_days, while retaining the 3 most recent non-current
# versions of bundle.tar.gz for rollback. Both conditions must be met before a
# version is deleted — the 3-version floor prevents premature deletion even if
# versions are newer than the day threshold.
resource "aws_s3_bucket_lifecycle_configuration" "opa_s3_lifecycle" {
  bucket = aws_s3_bucket.opa_s3_configmap.id

  # Bucket-wide rule: abort incomplete multipart uploads after 1 day.
  # This covers ALL prefixes and satisfies CKV_AWS_300.
  # Filtered rules below do NOT satisfy the check on their own because
  # they only protect their specific prefix.
  rule {
    id     = "abort-incomplete-uploads"
    status = "Enabled"

    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }

  rule {
    id     = "expire-old-data-versions"
    status = "Enabled"

    filter {
      prefix = "opa/data/"
    }

    noncurrent_version_expiration {
      noncurrent_days = var.opa_s3_noncurrent_version_days
    }

    # Remove delete markers left after all versions of an object are gone,
    # preventing marker accumulation on the opa/data/ prefix.
    expiration {
      expired_object_delete_marker = true
    }
  }

  rule {
    id     = "cap-bundle-versions"
    status = "Enabled"

    filter {
      prefix = "opa/bundles/"
    }

    noncurrent_version_expiration {
      noncurrent_days           = var.opa_s3_noncurrent_version_days
      newer_noncurrent_versions = 3
    }

    expiration {
      expired_object_delete_marker = true
    }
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

# Upload OPA bundle to S3.
# The bundle.tar.gz must exist at this path before running tofu apply.
# Build it locally with: aws/opa/opa-config/build-bundle.sh
# The etag ensures Terraform re-uploads the bundle whenever its content changes.
resource "aws_s3_object" "opa_bundle" {
  bucket = aws_s3_bucket.opa_s3_configmap.id
  key    = "opa/bundles/bundle.tar.gz"
  source = "${path.module}/opa-config/bundle.tar.gz"
  etag   = filemd5("${path.module}/opa-config/bundle.tar.gz")

  depends_on = [aws_s3_object.prefix_bundles]
}

# Persistence prefix for OPA Data API writes (mounted via Mountpoint for S3 CSI driver)
resource "aws_s3_object" "prefix_data" {
  bucket  = aws_s3_bucket.opa_s3_configmap.id
  key     = "opa/data/"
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
    aws_s3_object.opa_bundle,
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

