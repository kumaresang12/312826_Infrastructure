environment_type = "sandbox"

# Matches current live deployment
nat_gateway_count              = 1
enable_vpc_endpoints           = false
enable_vpc_flow_logs           = true
enable_kms                     = false
enable_waf                     = false
enable_cloudfront              = false
enable_cloudfront_waf          = false
enable_alb_access_logs         = false
enable_alb_deletion_protection = false
enable_backup                  = false
enable_alarms                  = false
enable_fargate_spot            = false
container_insights             = false
log_retention_days             = 90
docdb_instance_class           = "db.t4g.medium"
docdb_instance_count           = 1
docdb_deletion_protection      = false
docdb_backup_retention_days    = 7

pinkconnect_hostname = "pinkfish-sandbox.riai-le.accenture.com"
mcpfarm_hostname     = "mcp-pinkfish-sandbox.riai-le.accenture.com"
mcpfarm_aliases      = ["mcp.pinkfish-sandbox.riai-le.accenture.com"]

pinkconnect = {
  cpu            = 512
  memory         = 1024
  container_port = 8090
  desired_count  = 1
  min_count      = 1
  max_count      = 3
  health_path    = "/health/ready"
  health_matcher = "200"
}

mcpfarm = {
  cpu            = 512
  memory         = 1024
  container_port = 3020
  desired_count  = 1
  min_count      = 1
  max_count      = 3
  health_path    = "/"
  health_matcher = "200-499"
}

# Admin app (EC2)
enable_admin_app        = true
admin_app_instance_type = "t3.small"
admin_app_key_name      = "my_rai_key" # pre-existing key pair in sandbox account
vpn_cidr                = "172.16.0.0/21"
