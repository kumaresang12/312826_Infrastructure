environment_type = "development"

# Matches current live deployment
nat_gateway_count                 = 1
enable_vpc_endpoints              = false
enable_vpc_flow_logs              = true
enable_kms                        = false
enable_waf                        = false
enable_cloudfront                 = false
enable_cloudfront_waf             = false
enable_alb_access_logs            = false
enable_alb_deletion_protection    = false
enable_backup                     = false
enable_alarms                     = false
enable_fargate_spot               = false
container_insights                = false
log_retention_days                = 90
docdb_instance_class              = "db.t4g.medium"
docdb_instance_count              = 1
docdb_deletion_protection         = false
docdb_backup_retention_days       = 7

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

# Admin EC2 key pair (imported to Engineering account)
admin_app_key_name = "pinkfish-admin"

# Transit Gateway for VPN connectivity
enable_transit_gateway = true
hub_transit_gateway_id = "tgw-0575030734f8bdfcc"  # Hub TGW that other Engineering VPCs peer with
hub_account_id         = "262578989018"            # Hub account that owns the TGW