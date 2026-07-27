# Common defaults. The deployment workflow supplies environment_name,
# regional_certificate_arn, expected_aws_account_id,
# and environment-specific DNS via -var arguments.
aws_region      = "us-east-1"
enable_route53  = false

client_id  = "312826"
product    = "RIAI"
owner      = "pinkfish"
managed_by = "OpenTofu"

pinkconnect_ecr_repository_name = "pinkconnect"
mcpfarm_ecr_repository_name     = "mcpfarm"

allowed_alb_ingress_cidrs = ["0.0.0.0/0"]

# Admin app (EC2)
admin_app_key_name = "" # set per-account if SSH key exists; empty = SSM Session Manager only
vpn_cidr           = "172.16.0.0/21"
