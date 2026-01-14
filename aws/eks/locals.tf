# Local values for dynamic naming based on client and environment
locals {
  # Environment code mapping for database naming
  environment_code = var.environment == "prod" ? "p" : var.environment == "test" ? "d" : substr(var.environment, 0, 1)
  
  # Base naming convention: project-client-environment
  name_prefix = "${var.project_name}-${var.client_id}-${var.environment}"
  
  # Resource names
  vpc_name                   = var.vpc_name != "" ? var.vpc_name : "${replace(var.project_name, "_", "-")}-${upper(var.client_id)}-vpc"
  internet_gateway_name      = var.internet_gateway_name != "" ? var.internet_gateway_name : "ig-${var.project_name}-${var.client_id}-aws"
  nat_gateway_name          = var.nat_gateway_name != "" ? var.nat_gateway_name : "natgw-${var.project_name}-${var.client_id}-aws"
  private_route_table_name  = var.private_route_table_name != "" ? var.private_route_table_name : "${var.project_name}-${var.client_id}-aws-private-routing-table"
  public_route_table_name   = "${var.project_name}-${var.client_id}-aws-public-routing-table"
  eks_cluster_name          = "eks-${lower(var.client_id)}-${var.environment}-01"
  
  # Aurora PostgreSQL naming convention: sql-{client_id}-{env_code}-01
  aurora_cluster_name       = "sql-${lower(var.client_id)}-${local.environment_code}-01"
  aurora_instance_name      = "${local.aurora_cluster_name}-instance-1"
  aurora_db_subnet_group_name = "${local.aurora_cluster_name}-subnet-group"
  aurora_final_snapshot_id  = "${local.aurora_cluster_name}-final-snapshot-${formatdate("YYYY-MM-DD-hhmm", timestamp())}"
  
  # EFS naming convention: {client_id}-{environment}-efs
  efs_name = "${lower(var.client_id)}-${var.environment}-efs"
  
  # ALB naming convention: {client_id}-{environment}-alb
  alb_name = "${lower(var.client_id)}-${var.environment}-alb"
  
  # Subnet names - dynamically generated based on subnet configuration
  subnet_names = {
    for key, subnet in var.subnets :
    key => "${replace(var.project_name, "_", "-")}-${upper(subnet.type)}-${subnet.map_public_ip_on_launch ? "public" : "private"}-zone-${substr(subnet.availability_zone, -1, 1)}"
  }
  
  # Common tags for all resources
  common_tags = {
    Environment  = var.environment
    Project      = var.project_name
    Client       = var.client_name
    ClientId     = var.client_id
    ManagedBy    = "APPCoE"
    #CreatedDate  = formatdate("YYYY-MM-DD", timestamp())
  }
}