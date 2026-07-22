environment_type = "development"

nat_gateway_count    = 1
enable_vpc_endpoints = false
enable_vpc_flow_logs = false
enable_kms           = false
enable_waf           = false
enable_cloudfront    = false
enable_backup        = false
enable_alarms        = false
enable_fargate_spot  = true
log_retention_days   = 30
docdb_instance_class = "db.t3.medium"
docdb_instance_count = 1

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
