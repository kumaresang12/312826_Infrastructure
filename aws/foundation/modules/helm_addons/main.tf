locals {
  account_id = data.aws_caller_identity.current.account_id
}

data "aws_caller_identity" "current" {}

# Null resource to add Helm repositories
/*
resource "null_resource" "helm_repo_setup" {
  provisioner "local-exec" {
    command = <<-EOT
      helm repo add eks https://aws.github.io/eks-charts 2>$null
      helm repo add jetstack https://charts.jetstack.io 2>$null
      helm repo add autoscaler https://kubernetes.github.io/autoscaler 2>$null
      helm repo add bitnami https://charts.bitnami.com/bitnami 2>$null
      helm repo update 2>$null
    EOT
    interpreter = ["PowerShell", "-Command"]
  }

  triggers = {
    always_run = timestamp()
  }
}
*/
# Wait for cluster to be ready (nodes + access entries)
resource "time_sleep" "wait_for_cluster" {
  create_duration = "90s"
  
  #depends_on = [null_resource.helm_repo_setup]
}

################################################################################
# AWS Load Balancer Controller
################################################################################

# IAM Policy for AWS Load Balancer Controller
resource "aws_iam_policy" "aws_load_balancer_controller" {
  count = var.enable_aws_load_balancer_controller ? 1 : 0

  name        = "${var.cluster_name}-AWSLoadBalancerControllerIAMPolicy"
  description = "IAM policy for AWS Load Balancer Controller"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "iam:CreateServiceLinkedRole"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "iam:AWSServiceName" = "elasticloadbalancing.amazonaws.com"
          }
        }
      },
      {
        Effect = "Allow"
        Action = [
          "ec2:DescribeAccountAttributes",
          "ec2:DescribeAddresses",
          "ec2:DescribeAvailabilityZones",
          "ec2:DescribeInternetGateways",
          "ec2:DescribeVpcs",
          "ec2:DescribeVpcPeeringConnections",
          "ec2:DescribeSubnets",
          "ec2:DescribeSecurityGroups",
          "ec2:DescribeInstances",
          "ec2:DescribeNetworkInterfaces",
          "ec2:DescribeTags",
          "ec2:GetCoipPoolUsage",
          "ec2:DescribeCoipPools",
          "elasticloadbalancing:DescribeLoadBalancers",
          "elasticloadbalancing:DescribeLoadBalancerAttributes",
          "elasticloadbalancing:DescribeListeners",
          "elasticloadbalancing:DescribeListenerCertificates",
          "elasticloadbalancing:DescribeSSLPolicies",
          "elasticloadbalancing:DescribeRules",
          "elasticloadbalancing:DescribeTargetGroups",
          "elasticloadbalancing:DescribeTargetGroupAttributes",
          "elasticloadbalancing:DescribeTargetHealth",
          "elasticloadbalancing:DescribeTags"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "cognito-idp:DescribeUserPoolClient",
          "acm:ListCertificates",
          "acm:DescribeCertificate",
          "iam:ListServerCertificates",
          "iam:GetServerCertificate",
          "waf-regional:GetWebACL",
          "waf-regional:GetWebACLForResource",
          "waf-regional:AssociateWebACL",
          "waf-regional:DisassociateWebACL",
          "wafv2:GetWebACL",
          "wafv2:GetWebACLForResource",
          "wafv2:AssociateWebACL",
          "wafv2:DisassociateWebACL",
          "shield:GetSubscriptionState",
          "shield:DescribeProtection",
          "shield:CreateProtection",
          "shield:DeleteProtection"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ec2:AuthorizeSecurityGroupIngress",
          "ec2:RevokeSecurityGroupIngress"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ec2:CreateSecurityGroup"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ec2:CreateTags"
        ]
        Resource = "arn:aws:ec2:*:*:security-group/*"
        Condition = {
          StringEquals = {
            "ec2:CreateAction" = "CreateSecurityGroup"
          }
          Null = {
            "aws:RequestTag/elbv2.k8s.aws/cluster" = "false"
          }
        }
      },
      {
        Effect = "Allow"
        Action = [
          "ec2:CreateTags",
          "ec2:DeleteTags"
        ]
        Resource = "arn:aws:ec2:*:*:security-group/*"
        Condition = {
          Null = {
            "aws:RequestTag/elbv2.k8s.aws/cluster"  = "true"
            "aws:ResourceTag/elbv2.k8s.aws/cluster" = "false"
          }
        }
      },
      {
        Effect = "Allow"
        Action = [
          "ec2:AuthorizeSecurityGroupIngress",
          "ec2:RevokeSecurityGroupIngress",
          "ec2:DeleteSecurityGroup"
        ]
        Resource = "*"
        Condition = {
          Null = {
            "aws:ResourceTag/elbv2.k8s.aws/cluster" = "false"
          }
        }
      },
      {
        Effect = "Allow"
        Action = [
          "elasticloadbalancing:CreateLoadBalancer",
          "elasticloadbalancing:CreateTargetGroup"
        ]
        Resource = "*"
        Condition = {
          Null = {
            "aws:RequestTag/elbv2.k8s.aws/cluster" = "false"
          }
        }
      },
      {
        Effect = "Allow"
        Action = [
          "elasticloadbalancing:CreateListener",
          "elasticloadbalancing:DeleteListener",
          "elasticloadbalancing:CreateRule",
          "elasticloadbalancing:DeleteRule"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "elasticloadbalancing:AddTags",
          "elasticloadbalancing:RemoveTags"
        ]
        Resource = [
          "arn:aws:elasticloadbalancing:*:*:targetgroup/*/*",
          "arn:aws:elasticloadbalancing:*:*:loadbalancer/net/*/*",
          "arn:aws:elasticloadbalancing:*:*:loadbalancer/app/*/*"
        ]
        Condition = {
          Null = {
            "aws:RequestTag/elbv2.k8s.aws/cluster"  = "true"
            "aws:ResourceTag/elbv2.k8s.aws/cluster" = "false"
          }
        }
      },
      {
        Effect = "Allow"
        Action = [
          "elasticloadbalancing:AddTags",
          "elasticloadbalancing:RemoveTags"
        ]
        Resource = [
          "arn:aws:elasticloadbalancing:*:*:listener/net/*/*/*",
          "arn:aws:elasticloadbalancing:*:*:listener/app/*/*/*",
          "arn:aws:elasticloadbalancing:*:*:listener-rule/net/*/*/*",
          "arn:aws:elasticloadbalancing:*:*:listener-rule/app/*/*/*"
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "elasticloadbalancing:ModifyLoadBalancerAttributes",
          "elasticloadbalancing:SetIpAddressType",
          "elasticloadbalancing:SetSecurityGroups",
          "elasticloadbalancing:SetSubnets",
          "elasticloadbalancing:DeleteLoadBalancer",
          "elasticloadbalancing:ModifyTargetGroup",
          "elasticloadbalancing:ModifyTargetGroupAttributes",
          "elasticloadbalancing:DeleteTargetGroup"
        ]
        Resource = "*"
        Condition = {
          Null = {
            "aws:ResourceTag/elbv2.k8s.aws/cluster" = "false"
          }
        }
      },
      {
        Effect = "Allow"
        Action = [
          "elasticloadbalancing:AddTags"
        ]
        Resource = [
          "arn:aws:elasticloadbalancing:*:*:targetgroup/*/*",
          "arn:aws:elasticloadbalancing:*:*:loadbalancer/net/*/*",
          "arn:aws:elasticloadbalancing:*:*:loadbalancer/app/*/*"
        ]
        Condition = {
          StringEquals = {
            "elasticloadbalancing:CreateAction" = [
              "CreateTargetGroup",
              "CreateLoadBalancer"
            ]
          }
          Null = {
            "aws:RequestTag/elbv2.k8s.aws/cluster" = "false"
          }
        }
      },
      {
        Effect = "Allow"
        Action = [
          "elasticloadbalancing:RegisterTargets",
          "elasticloadbalancing:DeregisterTargets"
        ]
        Resource = "arn:aws:elasticloadbalancing:*:*:targetgroup/*/*"
      },
      {
        Effect = "Allow"
        Action = [
          "elasticloadbalancing:SetWebAcl",
          "elasticloadbalancing:ModifyListener",
          "elasticloadbalancing:AddListenerCertificates",
          "elasticloadbalancing:RemoveListenerCertificates",
          "elasticloadbalancing:ModifyRule"
        ]
        Resource = "*"
      }
    ]
  })

  tags = var.tags
}

# IAM Role for AWS Load Balancer Controller
resource "aws_iam_role" "aws_load_balancer_controller" {
  count = var.enable_aws_load_balancer_controller ? 1 : 0

  name = "${var.cluster_name}-AWSLoadBalancerControllerRole"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = var.oidc_provider_arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${var.oidc_provider_url}:aud" = "sts.amazonaws.com"
            "${var.oidc_provider_url}:sub" = "system:serviceaccount:kube-system:aws-load-balancer-controller"
          }
        }
      }
    ]
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "aws_load_balancer_controller" {
  count = var.enable_aws_load_balancer_controller ? 1 : 0

  role       = aws_iam_role.aws_load_balancer_controller[0].name
  policy_arn = aws_iam_policy.aws_load_balancer_controller[0].arn
}

# Helm Release for AWS Load Balancer Controller
resource "helm_release" "aws_load_balancer_controller" {
  count = var.enable_aws_load_balancer_controller ? 1 : 0

  name             = "aws-load-balancer-controller"
  repository       = "https://aws.github.io/eks-charts"
  chart            = "aws-load-balancer-controller"
  version          = var.aws_load_balancer_controller_chart_version
  namespace        = "kube-system"
  create_namespace = false
  force_update     = true

  set {
    name  = "clusterName"
    value = var.cluster_name
  }

  set {
    name  = "serviceAccount.create"
    value = "true"
  }

  set {
    name  = "serviceAccount.name"
    value = "aws-load-balancer-controller"
  }

  set {
    name  = "serviceAccount.annotations.eks\\.amazonaws\\.com/role-arn"
    value = aws_iam_role.aws_load_balancer_controller[0].arn
  }

  set {
    name  = "region"
    value = var.aws_region
  }

  set {
    name  = "vpcId"
    value = var.vpc_id
  }

  wait             = true
  wait_for_jobs    = true
  timeout          = 600
  atomic           = true
  max_history      = 3
  cleanup_on_fail  = true

  depends_on = [
    aws_iam_role_policy_attachment.aws_load_balancer_controller,
    time_sleep.wait_for_cluster
  ]
}

################################################################################
# ExternalDNS
################################################################################

# IAM Policy for ExternalDNS
resource "aws_iam_policy" "external_dns" {
  count = var.enable_external_dns ? 1 : 0

  name        = "${var.cluster_name}-ExternalDNSIAMPolicy"
  description = "IAM policy for ExternalDNS"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "route53:ChangeResourceRecordSets"
        ]
        Resource = [
          "arn:aws:route53:::hostedzone/*"
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "route53:ListHostedZones",
          "route53:ListResourceRecordSets",
          "route53:ListTagsForResource"
        ]
        Resource = [
          "*"
        ]
      }
    ]
  })

  tags = var.tags
}

# IAM Role for ExternalDNS
resource "aws_iam_role" "external_dns" {
  count = var.enable_external_dns ? 1 : 0

  name = "${var.cluster_name}-ExternalDNSRole"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = var.oidc_provider_arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${var.oidc_provider_url}:aud" = "sts.amazonaws.com"
            "${var.oidc_provider_url}:sub" = "system:serviceaccount:external-dns:external-dns"
          }
        }
      }
    ]
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "external_dns" {
  count = var.enable_external_dns ? 1 : 0

  role       = aws_iam_role.external_dns[0].name
  policy_arn = aws_iam_policy.external_dns[0].arn
}

# Namespace for ExternalDNS
resource "kubernetes_namespace" "external_dns" {
  count = var.enable_external_dns ? 1 : 0

  metadata {
    name = "external-dns"
  }
}

# Helm Release for ExternalDNS
resource "helm_release" "external_dns" {
  count = var.enable_external_dns ? 1 : 0

  name             = "external-dns"
  repository       = "https://charts.bitnami.com/bitnami"
  chart            = "external-dns"
  version          = var.external_dns_chart_version
  namespace        = kubernetes_namespace.external_dns[0].metadata[0].name
  create_namespace = false
  force_update     = true

  set {
    name  = "provider"
    value = "aws"
  }

  set {
    name  = "aws.region"
    value = var.aws_region
  }

  set {
    name  = "serviceAccount.create"
    value = "true"
  }

  set {
    name  = "serviceAccount.name"
    value = "external-dns"
  }

  set {
    name  = "serviceAccount.annotations.eks\\.amazonaws\\.com/role-arn"
    value = aws_iam_role.external_dns[0].arn
  }

  set {
    name  = "policy"
    value = "sync"
  }

  set {
    name  = "txtOwnerId"
    value = var.cluster_name
  }

  dynamic "set" {
    for_each = var.external_dns_domain_filters
    content {
      name  = "domainFilters[${set.key}]"
      value = set.value
    }
  }

  dynamic "set" {
    for_each = var.external_dns_source
    content {
      name  = "sources[${set.key}]"
      value = set.value
    }
  }

  wait             = true
  wait_for_jobs    = true
  timeout          = 600
  atomic           = true
  max_history      = 3
  cleanup_on_fail  = true

  depends_on = [
    aws_iam_role_policy_attachment.external_dns,
    time_sleep.wait_for_cluster
  ]
}

################################################################################
# cert-manager
################################################################################

# Wait for AWS Load Balancer Controller webhook to be ready
resource "time_sleep" "wait_for_lb_controller_webhook" {
  count = var.enable_cert_manager && var.enable_aws_load_balancer_controller ? 1 : 0
  
  create_duration = "120s"
  
  depends_on = [helm_release.aws_load_balancer_controller]
}

# IAM Policy for cert-manager (Route53 DNS-01 challenge)
resource "aws_iam_policy" "cert_manager" {
  count = var.enable_cert_manager && var.cert_manager_enable_route53 ? 1 : 0

  name        = "${var.cluster_name}-CertManagerRoute53Policy"
  description = "IAM policy for cert-manager Route53 access"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "route53:GetChange"
        ]
        Resource = [
          "arn:aws:route53:::change/*"
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "route53:ChangeResourceRecordSets",
          "route53:ListResourceRecordSets"
        ]
        Resource = [
          "arn:aws:route53:::hostedzone/*"
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "route53:ListHostedZonesByName"
        ]
        Resource = [
          "*"
        ]
      }
    ]
  })

  tags = var.tags
}

# IAM Role for cert-manager
resource "aws_iam_role" "cert_manager" {
  count = var.enable_cert_manager && var.cert_manager_enable_route53 ? 1 : 0

  name = "${var.cluster_name}-CertManagerRoute53Role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = var.oidc_provider_arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${var.oidc_provider_url}:aud" = "sts.amazonaws.com"
            "${var.oidc_provider_url}:sub" = "system:serviceaccount:cert-manager:cert-manager"
          }
        }
      }
    ]
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "cert_manager" {
  count = var.enable_cert_manager && var.cert_manager_enable_route53 ? 1 : 0

  role       = aws_iam_role.cert_manager[0].name
  policy_arn = aws_iam_policy.cert_manager[0].arn
}

# Namespace for cert-manager
resource "kubernetes_namespace" "cert_manager" {
  count = var.enable_cert_manager ? 1 : 0

  metadata {
    name = "cert-manager"
  }

  lifecycle {
    ignore_changes = [
      # Dynatrace OneAgent Operator adds this label dynamically
      metadata[0].labels["dynakube.internal.dynatrace.com/instance"],
    ]
  }
}

# Helm Release for cert-manager
resource "helm_release" "cert_manager" {
  count = var.enable_cert_manager ? 1 : 0

  name             = "cert-manager"
  repository       = "https://charts.jetstack.io"
  chart            = "cert-manager"
  version          = var.cert_manager_chart_version
  namespace        = kubernetes_namespace.cert_manager[0].metadata[0].name
  create_namespace = false
  force_update     = true

  set {
    name  = "installCRDs"
    value = "true"
  }

  dynamic "set" {
    for_each = var.cert_manager_enable_route53 ? [1] : []
    content {
      name  = "serviceAccount.annotations.eks\\.amazonaws\\.com/role-arn"
      value = aws_iam_role.cert_manager[0].arn
    }
  }

  wait             = true
  wait_for_jobs    = true
  timeout          = 600
  atomic           = true
  max_history      = 3
  cleanup_on_fail  = true

  depends_on = [
    aws_iam_role_policy_attachment.cert_manager,
    time_sleep.wait_for_lb_controller_webhook,
    time_sleep.wait_for_cluster
  ]
}

# ClusterIssuer for Let's Encrypt (HTTP-01 challenge)
resource "kubernetes_manifest" "letsencrypt_staging" {
  count = var.enable_cert_manager && var.cert_manager_email != "" ? 1 : 0

  manifest = {
    apiVersion = "cert-manager.io/v1"
    kind       = "ClusterIssuer"
    metadata = {
      name = "letsencrypt-staging"
    }
    spec = {
      acme = {
        server = "https://acme-staging-v02.api.letsencrypt.org/directory"
        email  = var.cert_manager_email
        privateKeySecretRef = {
          name = "letsencrypt-staging"
        }
        solvers = [
          {
            http01 = {
              ingress = {
                class = "alb"
              }
            }
          }
        ]
      }
    }
  }

  depends_on = [helm_release.cert_manager]
}

resource "kubernetes_manifest" "letsencrypt_prod" {
  count = var.enable_cert_manager && var.cert_manager_email != "" ? 1 : 0

  manifest = {
    apiVersion = "cert-manager.io/v1"
    kind       = "ClusterIssuer"
    metadata = {
      name = "letsencrypt-prod"
    }
    spec = {
      acme = {
        server = "https://acme-v02.api.letsencrypt.org/directory"
        email  = var.cert_manager_email
        privateKeySecretRef = {
          name = "letsencrypt-prod"
        }
        solvers = [
          {
            http01 = {
              ingress = {
                class = "alb"
              }
            }
          }
        ]
      }
    }
  }

  depends_on = [helm_release.cert_manager]
}

# ClusterIssuer for Let's Encrypt (DNS-01 challenge with Route53)
resource "kubernetes_manifest" "letsencrypt_dns_prod" {
  count = var.enable_cert_manager && var.cert_manager_enable_route53 && var.cert_manager_email != "" ? 1 : 0

  manifest = {
    apiVersion = "cert-manager.io/v1"
    kind       = "ClusterIssuer"
    metadata = {
      name = "letsencrypt-dns-prod"
    }
    spec = {
      acme = {
        server = "https://acme-v02.api.letsencrypt.org/directory"
        email  = var.cert_manager_email
        privateKeySecretRef = {
          name = "letsencrypt-dns-prod"
        }
        solvers = [
          {
            dns01 = {
              route53 = {
                region = var.aws_region
              }
            }
          }
        ]
      }
    }
  }

  depends_on = [helm_release.cert_manager]
}

################################################################################
# Cluster Autoscaler
################################################################################

# IAM Policy for Cluster Autoscaler
resource "aws_iam_policy" "cluster_autoscaler" {
  count = var.enable_cluster_autoscaler ? 1 : 0

  name        = "${var.cluster_name}-ClusterAutoscalerIAMPolicy"
  description = "IAM policy for Cluster Autoscaler"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "autoscaling:DescribeAutoScalingGroups",
          "autoscaling:DescribeAutoScalingInstances",
          "autoscaling:DescribeLaunchConfigurations",
          "autoscaling:DescribeScalingActivities",
          "autoscaling:DescribeTags",
          "ec2:DescribeImages",
          "ec2:DescribeInstanceTypes",
          "ec2:DescribeLaunchTemplateVersions",
          "ec2:GetInstanceTypesFromInstanceRequirements",
          "eks:DescribeNodegroup"
        ]
        Resource = ["*"]
      },
      {
        Effect = "Allow"
        Action = [
          "autoscaling:SetDesiredCapacity",
          "autoscaling:TerminateInstanceInAutoScalingGroup"
        ]
        Resource = ["*"]
      }
    ]
  })

  tags = var.tags
}

# IAM Role for Cluster Autoscaler
resource "aws_iam_role" "cluster_autoscaler" {
  count = var.enable_cluster_autoscaler ? 1 : 0

  name = "${var.cluster_name}-ClusterAutoscalerRole"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = var.oidc_provider_arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${var.oidc_provider_url}:aud" = "sts.amazonaws.com"
            "${var.oidc_provider_url}:sub" = "system:serviceaccount:kube-system:cluster-autoscaler"
          }
        }
      }
    ]
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "cluster_autoscaler" {
  count = var.enable_cluster_autoscaler ? 1 : 0

  role       = aws_iam_role.cluster_autoscaler[0].name
  policy_arn = aws_iam_policy.cluster_autoscaler[0].arn
}

# Helm Release for Cluster Autoscaler
resource "helm_release" "cluster_autoscaler" {
  count = var.enable_cluster_autoscaler ? 1 : 0

  name             = "cluster-autoscaler"
  repository       = "https://kubernetes.github.io/autoscaler"
  chart            = "cluster-autoscaler"
  version          = var.cluster_autoscaler_chart_version
  namespace        = "kube-system"
  create_namespace = false
  force_update     = true

  set {
    name  = "autoDiscovery.clusterName"
    value = var.cluster_name
  }

  set {
    name  = "awsRegion"
    value = var.aws_region
  }

  set {
    name  = "rbac.serviceAccount.create"
    value = "true"
  }

  set {
    name  = "rbac.serviceAccount.name"
    value = "cluster-autoscaler"
  }

  set {
    name  = "rbac.serviceAccount.annotations.eks\\.amazonaws\\.com/role-arn"
    value = aws_iam_role.cluster_autoscaler[0].arn
  }

  set {
    name  = "extraArgs.balance-similar-node-groups"
    value = "true"
  }

  set {
    name  = "extraArgs.skip-nodes-with-system-pods"
    value = "false"
  }

  dynamic "set" {
    for_each = var.cluster_autoscaler_image_tag != "" ? [1] : []
    content {
      name  = "image.tag"
      value = var.cluster_autoscaler_image_tag
    }
  }

  wait             = true
  wait_for_jobs    = true
  timeout          = 600
  atomic           = true
  max_history      = 3
  cleanup_on_fail  = true

  depends_on = [
    aws_iam_role_policy_attachment.cluster_autoscaler,
    time_sleep.wait_for_cluster
  ]
}

################################################################################
# Metrics Server
################################################################################

resource "helm_release" "metrics_server" {
  count = var.enable_metrics_server ? 1 : 0

  name             = "metrics-server"
  repository       = "https://kubernetes-sigs.github.io/metrics-server/"
  chart            = "metrics-server"
  version          = var.metrics_server_chart_version
  namespace        = "kube-system"
  create_namespace = false
  force_update     = true

  wait            = true
  wait_for_jobs   = true
  timeout         = 600
  atomic          = true
  max_history     = 3
  cleanup_on_fail = true

  depends_on = [time_sleep.wait_for_cluster]
}

################################################################################
# Stakater Reloader
################################################################################
# Reloader watches for changes in ConfigMaps and Secrets and performs rolling
# upgrades on associated Deployments, StatefulSets, and DaemonSets.
#
# Use Case: When secrets are synced from AWS Secrets Manager via the CSI driver,
# Reloader automatically restarts pods to pick up updated environment variables.
#
# Annotations to enable per-deployment:
#   reloader.stakater.com/auto: "true"              # Watch all ConfigMaps/Secrets
#   reloader.stakater.com/search: "true"            # Watch only annotated ConfigMaps/Secrets
#   secret.reloader.stakater.com/reload: "secret1"  # Watch specific secret(s)
#   configmap.reloader.stakater.com/reload: "cm1"   # Watch specific configmap(s)
#
# Docs: https://github.com/stakater/Reloader
################################################################################

resource "helm_release" "reloader" {
  count = var.enable_reloader ? 1 : 0

  name             = "reloader"
  repository       = "https://stakater.github.io/stakater-charts"
  chart            = "reloader"
  version          = var.reloader_chart_version
  namespace        = var.reloader_namespace
  create_namespace = true
  force_update     = true

  wait            = true
  wait_for_jobs   = true
  timeout         = 600
  atomic          = true
  max_history     = 3
  cleanup_on_fail = true

  # Resource configuration
  set {
    name  = "reloader.deployment.resources.requests.cpu"
    value = "10m"
  }

  set {
    name  = "reloader.deployment.resources.requests.memory"
    value = "64Mi"
  }

  set {
    name  = "reloader.deployment.resources.limits.cpu"
    value = "100m"
  }

  set {
    name  = "reloader.deployment.resources.limits.memory"
    value = "128Mi"
  }

  # Watch all namespaces by default
  set {
    name  = "reloader.watchGlobally"
    value = var.reloader_watch_globally
  }

  # Only reload resources that have the annotation
  # (safer than auto-reloading everything)
  set {
    name  = "reloader.autoReloadAll"
    value = var.reloader_auto_reload_all
  }

  depends_on = [time_sleep.wait_for_cluster]
}

################################################################################
# AWS Secrets Store CSI Driver (Helm Installation)
################################################################################
# Alternative to the EKS managed addon, providing full configuration control
# including secret rotation support.
#
# Components installed:
# 1. secrets-store-csi-driver - The core Kubernetes SIG CSI driver
# 2. secrets-store-csi-driver-provider-aws - AWS provider for Secrets Manager/SSM
#
# Secret Rotation:
# When enabled, the driver periodically re-fetches secrets and updates:
# - Mounted files in /mnt/secrets/app/
# - Synced Kubernetes Secrets (secretObjects)
#
# For env vars, pods need to restart to pick up changes. Use Reloader
# (enable_reloader=true) with annotation:
#   secret.reloader.stakater.com/reload: "my-secret"
#
# Docs: https://secrets-store-csi-driver.sigs.k8s.io/
################################################################################

# Kubernetes SIG Secrets Store CSI Driver
resource "helm_release" "secrets_store_csi_driver" {
  name             = "secrets-store-csi-driver"
  repository       = "https://kubernetes-sigs.github.io/secrets-store-csi-driver/charts"
  chart            = "secrets-store-csi-driver"
  version          = var.secrets_store_csi_driver_chart_version
  namespace        = var.secrets_store_csi_namespace
  create_namespace = true
  force_update     = true

  wait            = true
  wait_for_jobs   = true
  timeout         = 600
  atomic          = true
  max_history     = 3
  cleanup_on_fail = true

  # Enable secret rotation (alpha feature)
  set {
    name  = "enableSecretRotation"
    value = var.secrets_store_csi_enable_rotation
  }

  # Rotation poll interval (how often to check for secret updates)
  set {
    name  = "rotationPollInterval"
    value = var.secrets_store_csi_rotation_poll_interval
  }

  # Enable syncing secrets to Kubernetes Secrets
  set {
    name  = "syncSecret.enabled"
    value = "true"
  }

  depends_on = [time_sleep.wait_for_cluster]
}

# AWS Secrets Manager and SSM Parameter Store Provider
resource "helm_release" "secrets_store_csi_driver_provider_aws" {
  name             = "secrets-store-csi-driver-provider-aws"
  repository       = "https://aws.github.io/secrets-store-csi-driver-provider-aws"
  chart            = "secrets-store-csi-driver-provider-aws"
  version          = var.secrets_store_csi_provider_aws_chart_version
  namespace        = var.secrets_store_csi_namespace
  create_namespace = false # Created by the driver chart
  force_update     = true

  wait            = true
  wait_for_jobs   = true
  timeout         = 600
  atomic          = true
  max_history     = 3
  cleanup_on_fail = true

  depends_on = [
    time_sleep.wait_for_cluster,
    helm_release.secrets_store_csi_driver
  ]
}

# -----------------------------------------------------------------------------
# RBAC for Secret Syncing
# The CSI driver needs cluster-wide permissions to create/update K8s Secrets
# when using secretObjects in SecretProviderClass.
# -----------------------------------------------------------------------------
resource "kubernetes_cluster_role" "csi_driver_secret_sync" {
  count = var.enable_secrets_store_csi_driver ? 1 : 0

  metadata {
    name = "secrets-store-csi-driver-secret-sync"
    labels = {
      "app.kubernetes.io/name"       = "secrets-store-csi-driver"
      "app.kubernetes.io/component"  = "secret-sync"
      "app.kubernetes.io/managed-by" = "terraform"
    }
  }

  rule {
    api_groups = [""]
    resources  = ["secrets"]
    verbs      = ["get", "list", "watch", "create", "update", "patch", "delete"]
  }

  depends_on = [helm_release.secrets_store_csi_driver]
}

resource "kubernetes_cluster_role_binding" "csi_driver_secret_sync" {
  count = var.enable_secrets_store_csi_driver ? 1 : 0

  metadata {
    name = "secrets-store-csi-driver-secret-sync"
    labels = {
      "app.kubernetes.io/name"       = "secrets-store-csi-driver"
      "app.kubernetes.io/component"  = "secret-sync"
      "app.kubernetes.io/managed-by" = "terraform"
    }
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = kubernetes_cluster_role.csi_driver_secret_sync[0].metadata[0].name
  }

  subject {
    kind      = "ServiceAccount"
    name      = "secrets-store-csi-driver"
    namespace = var.secrets_store_csi_namespace
  }

  depends_on = [helm_release.secrets_store_csi_driver]
}

################################################################################
# Default Encrypted Storage Classes
################################################################################

# GP3 Encrypted Storage Class (Default) - Uses EBS CSI Driver
resource "kubernetes_storage_class_v1" "gp3_encrypted" {
  count = var.create_default_storage_class ? 1 : 0

  metadata {
    name = "gp3-encrypted"
    annotations = {
      "storageclass.kubernetes.io/is-default-class" = "true"
    }
  }

  storage_provisioner    = "ebs.csi.aws.com"
  reclaim_policy         = "Delete"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true

  parameters = {
    type      = "gp3"
    encrypted = "true"
    fsType    = "ext4"
  }

  depends_on = [time_sleep.wait_for_cluster]
}

# GP2 Encrypted Storage Class - Uses EBS CSI Driver
resource "kubernetes_storage_class_v1" "gp2_encrypted" {
  count = var.create_default_storage_class ? 1 : 0

  metadata {
    name = "gp2-encrypted"
  }

  storage_provisioner    = "ebs.csi.aws.com"
  reclaim_policy         = "Delete"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true

  parameters = {
    type      = "gp2"
    encrypted = "true"
    fsType    = "ext4"
  }

  depends_on = [time_sleep.wait_for_cluster]
}

# Remove default annotation from legacy gp2 storage class
resource "kubernetes_annotations" "remove_gp2_default" {
  count = var.create_default_storage_class ? 1 : 0

  api_version = "storage.k8s.io/v1"
  kind        = "StorageClass"
  metadata {
    name = "gp2"
  }

  annotations = {
    "storageclass.kubernetes.io/is-default-class" = "false"
  }

  force = true

  depends_on = [
    kubernetes_storage_class_v1.gp3_encrypted,
    time_sleep.wait_for_cluster
  ]
}
