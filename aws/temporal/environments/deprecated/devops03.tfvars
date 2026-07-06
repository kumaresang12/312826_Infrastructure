# AWS Configuration

eks_cluster_name = "eks-devops18-sb-01"
aws_region       = "us-east-1"
environment      = "sb"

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

alb_https_listener_arn     = "arn:aws:elasticloadbalancing:us-east-1:787673060237:listener/app/devops18-sb-alb/b1805c2249d50aa4/a74d58bb733b419a"  # ARN of the HTTPS listener from EKS ALB
autoscaling_group_name     = "eks-standard-workers-9acd9ae7-8474-cf55-7319-44ee5fb1bb74"  # Name of the EKS node group autoscaling group
vpc_id                     = "vpc-0aedb0eb8add810b7"  # VPC ID where target group will be created
alb_listener_rule_priority = 110

# Keycloak Configuration
keycloak_realm_url     = "https://reinventionai-sandbox.accenture.com/keycloak/realms/riai-poc"
keycloak_client_id     = "temporal"
# keycloak_client_secret should be passed via environment variable or pipeline secret
domain_name            = "reinventionai-sandbox.accenture.com/temporal"
