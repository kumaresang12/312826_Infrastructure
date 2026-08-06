locals {
  cluster_name  = "${var.environment_name}-${lower(var.client_id)}-ih-agents-eks"
  alb_name_full = "${var.environment_name}-${lower(var.client_id)}-ih-agents-alb"
  # ALB names are limited to 32 characters
  alb_name = substr(local.alb_name_full, 0, min(32, length(local.alb_name_full)))
}
