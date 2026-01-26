# AWS Configuration

eks_cluster_name = "eks-01-test-01"
aws_region       = "us-east-1"
environment      = "dev"

# Keycloak Configuration
keycloak_namespace = "keycloak"

# Aurora/PostgreSQL Configuration
aurora_endpoint = "sql-01-d-01.cluster-cghsqs04ijs9.us-east-1.rds.amazonaws.com"
postgresql_user = "admincoe"
# postgresql_password should be passed via environment variable TF_VAR_postgresql_password or pipeline secret

# Keycloak Admin Configuration
keycloak_admin_user = "admin"
# keycloak_admin_password should be passed via environment variable TF_VAR_keycloak_admin_password or pipeline secret

# Keycloak Client/Realm Configuration
client_alias = "RIAI"
client_display_name = "ReInvention.AI"

# SMTP Configuration (optional)
smtp_host = "smtp.example.com"
smtp_port = "587"
smtp_user = "your-smtp-user"
smtp_password = "your-smtp-password"

# TODO: smtp_password should be passed via environment variable when we have a smtp server

alb_https_listener_arn     = ""  # ARN of the HTTPS listener from EKS ALB
autoscaling_group_name     = "eks-standard-workers-2ccd7514-2681-720d-b6f1-cd6f6e526163"  # Name of the EKS node group autoscaling group
vpc_id                     = "vpc-0c6323964db924598"  # VPC ID where target group will be created
alb_listener_rule_priority = 100
