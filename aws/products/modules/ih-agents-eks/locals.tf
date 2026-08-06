locals {
  cluster_name = "${var.environment_name}-${lower(var.client_id)}-ih-agents-eks"
  alb_name     = "${var.environment_name}-${lower(var.client_id)}-ih-agents-alb"
}
