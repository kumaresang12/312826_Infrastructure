# AWS Configuration

eks_cluster_name = "eks-devops10-sb-01"
aws_region       = "us-east-1"
environment      = "sb"

# Keycloak Configuration
keycloak_namespace = "keycloak"

# Aurora/PostgreSQL Configuration
aurora_endpoint = "sql-devops10-s-01.cluster-cghsqs04ijs9.us-east-1.rds.amazonaws.com"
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

#alb_https_listener_arn     = "arn:aws:elasticloadbalancing:us-east-1:787673060237:listener/app/devops03-sb-alb/b1805c2249d50aa4/a74d58bb733b419a"  # ARN of the HTTPS listener from EKS ALB
#autoscaling_group_name     = "eks-standard-workers-9acd9ae7-8474-cf55-7319-44ee5fb1bb74"  # Name of the EKS node group autoscaling group
#vpc_id                     = "vpc-0aedb0eb8add810b7"  # VPC ID where target group will be created
#alb_listener_rule_priority = 100
