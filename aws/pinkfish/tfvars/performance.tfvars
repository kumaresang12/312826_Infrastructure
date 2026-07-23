environment_type = "performance"

nat_gateway_count                 = 2
enable_vpc_endpoints              = true
enable_vpc_flow_logs              = true
enable_kms                        = false
enable_waf                        = true
enable_cloudfront                 = false
enable_cloudfront_waf             = false
enable_alb_access_logs            = false
enable_alb_deletion_protection    = true
enable_backup                     = true
enable_alarms                     = true
enable_fargate_spot               = false
container_insights                = true
log_retention_days                = 90
docdb_instance_class              = "db.r6g.large"
docdb_instance_count              = 2
docdb_deletion_protection         = true
docdb_backup_retention_days       = 14
docdb_manage_master_user_password = true

pinkconnect = {
  cpu            = 1024
  memory         = 2048
  container_port = 8090
  desired_count  = 2
  min_count      = 2
  max_count      = 6
  health_path    = "/health/ready"
  health_matcher = "200"
}

mcpfarm = {
  cpu            = 1024
  memory         = 2048
  container_port = 3020
  desired_count  = 2
  min_count      = 2
  max_count      = 6
  health_path    = "/"
  health_matcher = "200-499"
}
