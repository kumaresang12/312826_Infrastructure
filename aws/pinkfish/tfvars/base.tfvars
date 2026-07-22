# Common defaults. The deployment workflow supplies environment_name,
# regional_certificate_arn, route53_zone_id, and environment-specific DNS.
aws_region              = "us-east-1"
expected_aws_account_id = "787673060237"

client_id  = "312826"
product    = "RIAI"
owner      = "pinkfish"
managed_by = "OpenTofu"

pinkconnect_ecr_repository_name = "pinkconnect"
mcpfarm_ecr_repository_name     = "mcpfarm"

allowed_alb_ingress_cidrs = ["0.0.0.0/0"]
container_insights        = true
