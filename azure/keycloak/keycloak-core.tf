# =============================================================================
# Keycloak Core Deployment (Azure / AKS)
# =============================================================================
# Azure equivalent of aws/keycloak/keycloak-core.tf. Deploys Keycloak onto AKS
# via the same templated raw manifests. The AWS ALB integration (target group +
# listener rule + ASG attachment) is replaced by a single AGIC Ingress.
# =============================================================================

# Create the Keycloak namespace
resource "kubernetes_namespace" "keycloak" {
  metadata {
    name = var.keycloak_namespace

    labels = {
      name        = var.keycloak_namespace
      environment = var.environment_name
      managed-by  = "terraform"
    }
  }
}

# Deploy keycloak-config ConfigMap
resource "kubectl_manifest" "keycloak_config" {
  yaml_body = templatefile("${path.module}/keycloak-config/keycloak-config.yaml", {
    namespace       = kubernetes_namespace.keycloak.metadata[0].name
    aurora_endpoint = local.aurora_endpoint
    client_alias    = var.client_alias
    smtp_host       = var.smtp_host
    smtp_port       = var.smtp_port
    smtp_user       = var.smtp_user
  })

  depends_on = [kubernetes_namespace.keycloak]
}

# Deploy keycloak-secret Secret
# NOTE: Admin credentials support rotation. After initial deployment, update
# credentials via Keycloak console + kubectl directly. The lifecycle block
# prevents Terraform from reverting manually rotated credentials.
resource "kubectl_manifest" "keycloak_secret" {
  yaml_body = templatefile("${path.module}/keycloak-config/keycloak-secret.yaml", {
    namespace         = kubernetes_namespace.keycloak.metadata[0].name
    psql_username     = base64encode(local.postgres_admin_login)
    psql_password     = base64encode(var.postgresql_password)
    keycloak_user     = base64encode(var.keycloak_admin_user)
    keycloak_password = base64encode(var.keycloak_admin_password)
    smtp_password     = base64encode(var.smtp_password)
  })

  depends_on = [kubernetes_namespace.keycloak]

  lifecycle {
    ignore_changes = [yaml_body]
  }
}

# Deploy keycloak realm import ConfigMap
resource "kubectl_manifest" "keycloak_config_realm" {
  yaml_body = templatefile("${path.module}/keycloak-config/keycloak-config-realm.yaml", {
    namespace = kubernetes_namespace.keycloak.metadata[0].name
  })

  depends_on = [
    kubernetes_namespace.keycloak,
    kubectl_manifest.keycloak_config,
    kubectl_manifest.keycloak_secret
  ]
}

# Backend end-to-end TLS certificate (azure-362). Mounted into the Keycloak pod
# so it serves HTTPS on 8443; the cert/key come from the shared Key Vault where
# azure/foundation published them.
resource "kubernetes_secret" "keycloak_backend_tls" {
  count = var.enable_backend_https ? 1 : 0

  metadata {
    name      = "keycloak-backend-tls"
    namespace = kubernetes_namespace.keycloak.metadata[0].name
  }

  type = "kubernetes.io/tls"

  data = {
    "tls.crt" = data.azurerm_key_vault_secret.backend_tls["cert_pem"].value
    "tls.key" = data.azurerm_key_vault_secret.backend_tls["key_pem"].value
  }

  depends_on = [kubernetes_namespace.keycloak]
}

# Deploy keycloak Service (ClusterIP — AGIC routes the App Gateway to pod IPs)
resource "kubectl_manifest" "keycloak_service" {
  yaml_body = templatefile("${path.module}/keycloak-config/keycloak-service.yaml", {
    namespace     = kubernetes_namespace.keycloak.metadata[0].name
    backend_https = var.enable_backend_https
  })

  depends_on = [
    kubernetes_namespace.keycloak,
    kubectl_manifest.keycloak_config,
    kubectl_manifest.keycloak_secret,
    kubectl_manifest.keycloak_config_realm
  ]
}

# Deploy keycloak Deployment (connects to PostgreSQL Flexible Server)
resource "kubectl_manifest" "keycloak_deployment" {
  yaml_body = templatefile("${path.module}/keycloak-config/keycloak-deployment-aurora.yaml", {
    namespace       = kubernetes_namespace.keycloak.metadata[0].name,
    aurora_endpoint = local.aurora_endpoint
    backend_https   = var.enable_backend_https
    # Full public URL incl. the /keycloak path: KC_HOSTNAME as a bare host makes
    # Keycloak drop KC_HTTP_RELATIVE_PATH on redirects (root -> /admin/ 404s).
    hostname_url = local.keycloak_external_url
  })

  depends_on = [
    kubernetes_namespace.keycloak,
    kubectl_manifest.keycloak_config,
    kubectl_manifest.keycloak_secret,
    kubectl_manifest.keycloak_service,
    kubectl_manifest.keycloak_config_realm,
    kubernetes_secret.keycloak_backend_tls
  ]
}

# =============================================================================
# AGIC Ingress (Optional) — replaces the AWS ALB target group + listener rule
# =============================================================================
# Set enable_ingress = false to deploy Keycloak before the Application Gateway
# routing is desired (parallels enable_alb_integration on AWS).
resource "kubectl_manifest" "keycloak_ingress" {
  count = var.enable_ingress ? 1 : 0

  yaml_body = templatefile("${path.module}/keycloak-config/keycloak-ingress.yaml.tftpl", {
    namespace                           = kubernetes_namespace.keycloak.metadata[0].name
    # E2E TLS: reference the 8443 Service port so AGIC builds the backend setting
    # AND the health probe on 8443; plain HTTP keeps using keycloak_service_port.
    service_port                        = var.enable_backend_https ? 8443 : var.keycloak_service_port
    appgw_ssl_cert_name                 = var.appgw_ssl_cert_name
    appgw_rewrite_rule_set_name         = var.appgw_rewrite_rule_set_name
    enable_root_default_backend         = var.enable_root_default_backend
    backend_https                       = var.enable_backend_https
    appgw_backend_trusted_root_cert_name = var.appgw_backend_trusted_root_cert_name
    appgw_backend_hostname              = var.appgw_backend_hostname
  })

  depends_on = [
    kubectl_manifest.keycloak_service,
    kubectl_manifest.keycloak_deployment
  ]
}
