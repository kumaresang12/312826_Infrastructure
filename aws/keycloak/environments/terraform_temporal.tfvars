# AWS Config (output from other modules)

eks_cluster_name = "eks-01-test-01"
aws_region       = "us-east-1"
environment      = "dev"

# Temporal Configuration
temporal_namespace      = "temporal"
temporal_release_name   = "riai-temporal"

# PostgreSQL/Aurora Configuration for DB initialization
postgresql_host     = "sql-01-d-01.cluster-cghsqs04ijs9.us-east-1.rds.amazonaws.com"
postgresql_port     = "5432"
postgresql_user     = "admincoe"
# postgresql_password should be passed via environment variable TF_VAR_postgresql_password or pipeline secret

# ALB Integration
alb_https_listener_arn     = ""  # ARN of the HTTPS listener from EKS ALB
autoscaling_group_name     = "eks-standard-workers-2ccd7514-2681-720d-b6f1-cd6f6e526163"  # Name of the EKS node group autoscaling group
vpc_id                     = "vpc-0c6323964db924598"  # VPC ID where target group will be created
alb_listener_rule_priority = 100
