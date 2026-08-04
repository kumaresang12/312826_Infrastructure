# AWS Config (output from other modules)

eks_cluster_name = "eks-devops18-sb-01"
aws_region       = "us-east-1"
environment      = "dev"

# Temporal Configuration
temporal_namespace      = "temporal"
temporal_release_name   = "riai-temporal"

# PostgreSQL/Aurora Configuration for DB initialization
postgresql_host     = "sql-devops18-s-01.cluster-cghsqs04ijs9.us-east-1.rds.amazonaws.com"
postgresql_port     = "5432"
postgresql_user     = "admincoe"
# postgresql_password should be passed via environment variable TF_VAR_postgresql_password or pipeline secret

# PostgreSQL SSL Configuration (required when Aurora force_ssl is enabled)
# Set to true to enable SSL/TLS connections to Aurora PostgreSQL
postgresql_ssl_enabled = true
# SSL mode: "require" (encrypt only), "verify-ca" (verify CA), "verify-full" (verify CA + hostname)
postgresql_ssl_mode    = "verify-full"
# URL to download the RDS CA certificate bundle (default is the global bundle)
rds_ca_cert_url      = "https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem"

# ALB Integration
alb_https_listener_arn     = ""  # ARN of the HTTPS listener from EKS ALB
autoscaling_group_name     = "eks-standard-workers-2ccd7514-2681-720d-b6f1-cd6f6e526163"  # Name of the EKS node group autoscaling group
vpc_id                     = "vpc-0c6323964db924598"  # VPC ID where target group will be created
alb_listener_rule_priority = 110
