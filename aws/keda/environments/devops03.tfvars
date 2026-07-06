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

# Resource Limits (optional - defaults are fine for most cases)
# keda_operator_resources = {
#   requests_cpu    = "100m"
#   requests_memory = "128Mi"
#   limits_cpu      = "1000m"
#   limits_memory   = "512Mi"
# }

# Logging Configuration
keda_log_level = "info"
