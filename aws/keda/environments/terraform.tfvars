# Default Terraform variables
# Copy this file or use environment-specific tfvars files

# AWS Configuration
eks_cluster_name = "eks-devops03-sb-01"
aws_region       = "us-east-1"
environment      = "sb"

# KEDA Configuration
keda_namespace     = "keda"
keda_release_name  = "keda"
keda_chart_version = "2.18.3"

# KEDA Operator Configuration
keda_operator_replica_count       = 1
keda_metrics_server_replica_count = 1
keda_admission_webhooks_enabled   = true

# Logging Configuration
keda_log_level = "info"
