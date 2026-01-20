# Local values for dynamic naming based on client and environment
locals {

  
  # EFS naming convention: {client_id}-{environment}-efs
  opa_configmap_bucket_name = "${lower(var.client_id)}-${var.environment}-opa-configurationmaps"
  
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