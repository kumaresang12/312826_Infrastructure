# Local values for dynamic naming based on client and environment
locals {
  # Environment code mapping for database naming
  environment_code = var.environment == "prod" ? "p" : var.environment == "test" ? "d" : substr(var.environment, 0, 1)
  
  # Base naming convention: project-client-environment
  name_prefix = "${var.project_name}-${var.client_id}-${var.environment}"
  
  # Resource names
  eks_cluster_name          = "eks-${lower(var.client_id)}-${var.environment}-01"
  
  # Aurora PostgreSQL naming convention: sql-{client_id}-{env_code}-01
  aurora_cluster_name       = "sql-${lower(var.client_id)}-${local.environment_code}-01"
  aurora_instance_name      = "${local.aurora_cluster_name}-instance-1"
  aurora_db_subnet_group_name = "${local.aurora_cluster_name}-subnet-group"
  aurora_final_snapshot_id  = "${local.aurora_cluster_name}-final-snapshot-${formatdate("YYYY-MM-DD-hhmm", timestamp())}"
  
  # EFS naming convention: {client_id}-{environment}-efs
  efs_name = "${lower(var.client_id)}-${var.environment}-efs"
  
  # =============================================================================
  # Subnet IDs from Phase1 network.tfvars
  # =============================================================================
  
  # EKS Subnet IDs - For EKS control plane and worker nodes
  # Phase1 mapping: private_subnet_01 = EKS AZ1, private_subnet_02 = EKS AZ2
  eks_subnet_ids = [var.private_subnet_01_id, var.private_subnet_02_id]
  
  # SQL Subnet IDs - For Aurora and other databases
  # Phase1 mapping: private_subnet_03 = SQL AZ1, private_subnet_04 = SQL AZ2
  sql_subnet_ids = [var.private_subnet_03_id, var.private_subnet_04_id]
  
  # Gateway Subnet IDs - For public-facing resources (ALB)
  # Phase1 mapping: public_subnet_01 = Gateway AZ1, public_subnet_02 = Gateway AZ2
  gateway_subnet_ids = [var.public_subnet_01_id, var.public_subnet_02_id]
  
  # =============================================================================
  
  # Common tags for all resources
  # Note: CreatedDate is NOT included here because timestamp() changes on every apply
  # and causes resources to be replaced unnecessarily. Set CreatedDate manually if needed.
  common_tags = {
    Environment  = var.environment
    Project      = var.project_name
    Client       = var.client_name
    ClientId     = var.client_id
    ManagedBy    = "APPCoE"
  }
}