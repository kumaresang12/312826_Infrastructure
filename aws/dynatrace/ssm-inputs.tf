# =============================================================================
# SSM Parameter Store Inputs
# =============================================================================

data "aws_ssm_parameter" "eks_cluster_name" {
  count = var.eks_cluster_name == "" ? 1 : 0
  name  = "${local.ssm_prefix}/eks/cluster_name"
}

data "aws_ssm_parameter" "alb_https_listener_arn" {
  count = var.enable_rum_listener_rules ? 1 : 0
  name  = "${local.ssm_prefix}/alb/https_listener_arn"
}

data "aws_ssm_parameter" "alb_logs_bucket_name" {
  count = var.enable_s3_log_forwarder ? 1 : 0
  name  = "${local.ssm_prefix}/alb/logs_bucket_name"
}

data "aws_ssm_parameter" "alb_logs_bucket_arn" {
  count = var.enable_s3_log_forwarder ? 1 : 0
  name  = "${local.ssm_prefix}/alb/logs_bucket_arn"
}
