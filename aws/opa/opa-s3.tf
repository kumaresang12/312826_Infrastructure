# Create the OPA namespace
resource "kubernetes_namespace" "opa" {
  metadata {
    name = var.opa_namespace

    labels = {
      name        = var.opa_namespace
      environment = var.environment
      managed-by  = "terraform"
    }
  }
}


#Create a S3 bucket storing the ConfigMap
resource "aws_s3_bucket" "opa_s3_configmap" {
  #bucket = var.opa_configmap_bucket_name
  bucket = "${lower(var.client_id)}-${var.environment}-opa-configmap"
  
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


#### The role is created from the CLI

locals {
  eks_oidc_issuer = data.aws_eks_cluster.cluster.identity[0].oidc[0].issuer
  oidc_id         = replace(local.eks_oidc_issuer, "https://oidc.eks.${var.aws_region}.amazonaws.com/id/", "")
  federated_arn   = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/oidc.eks.${var.aws_region}.amazonaws.com/id/${local.oidc_id}"
  #service_account_name = kubernetes_service_account.opa_sa.metadata[0].name
}

#Service Account
resource "kubernetes_service_account" "opa_sa" {
  metadata {
    name      = "${lower(var.client_id)}-${var.environment}-opa-sa"
    namespace = "opa"
    annotations = {
      "eks.amazonaws.com/role-arn" = aws_iam_role.opa_bundle_reader.arn
    }
  }
}

#Role
resource "aws_iam_role" "opa_bundle_reader" {
  name = "${lower(var.client_id)}-${var.environment}-opa-bundle-reader"

  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect    = "Allow",
        Principal = {
          Federated = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/oidc.eks.${var.aws_region}.amazonaws.com/id/${local.oidc_id}"
        },
        Action    = "sts:AssumeRoleWithWebIdentity",
        Condition = {
          StringEquals = {
            "oidc.eks.${var.aws_region}.amazonaws.com/id/${local.oidc_id}:sub" = "system:serviceaccount:${kubernetes_namespace.opa.metadata[0].name}:${lower(var.client_id)}-${var.environment}-opa-sa",
            "oidc.eks.${var.aws_region}.amazonaws.com/id/${local.oidc_id}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })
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

############################
# S3: Policy-Ressource
############################
resource "aws_iam_policy" "opa_s3_read" {
  name        = "${lower(var.client_id)}-${var.environment}-opa-s3-bundle-read"
  description = "Read OPA bundles from ${aws_s3_bucket.opa_s3_configmap.bucket}/opa/bundles/poc/*"

  policy = data.aws_iam_policy_document.opa_s3_read.json
}

############################
# An die Rolle anhängen
############################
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

# Deploy OPA server and the S3 fetcher
resource "kubectl_manifest" "opa_deploy_s3_sidecar" {
  yaml_body = templatefile("${path.module}/opa-config/opa-deploy-s3-sidecar.yaml", {
    namespace       = kubernetes_namespace.opa.metadata[0].name
    service_account = "${lower(var.client_id)}-${var.environment}-opa-sa"
    BUNDLE_S3_URI    = format("s3://%s/opa/bundles/poc/bundle.tar.gz",aws_s3_bucket.opa_s3_configmap.bucket)
    SYNC_INTERVAL_SECONDS = var.opa_sync_interval_seconds  
    bucket_name = aws_s3_bucket.opa_s3_configmap.bucket
  })
  wait_for_rollout   = false
  depends_on = [
    kubernetes_namespace.opa,
    kubectl_manifest.opa_runtime_config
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

