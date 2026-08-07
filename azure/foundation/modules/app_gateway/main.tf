# =============================================================================
# Foundation / Application Gateway submodule - Main
# =============================================================================
# Parallels aws/foundation/modules/alb. A BYO Application Gateway that the AKS
# AGIC add-on then drives: AGIC creates/updates the listeners, backend pools
# and routing rules from Kubernetes Ingress objects, so the placeholder
# configuration below exists only to satisfy the minimum schema at creation
# and is ignored thereafter (lifecycle.ignore_changes).
# =============================================================================

terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }
}

# -----------------------------------------------------------------------------
# Backend end-to-end TLS certificate (azure-362 compliance)
# -----------------------------------------------------------------------------
# The azure-362 runtime policy DENIES the gateway unless every AGIC-generated
# backendHttpSettings uses protocol=Https. To satisfy it end-to-end the backend
# pods must serve TLS; this self-signed cert is the backend server certificate
# (mounted into the app-side TLS sidecar via Key Vault) and its public half is
# installed on the gateway below as a Trusted Root Certificate so App Gateway
# trusts the backend during the E2E TLS handshake. AGIC references the root by
# name via the appgw.ingress.kubernetes.io/appgw-trusted-root-certificate
# annotation. Opt-in via enable_backend_https so a gateway can be brought up
# before the backends serve TLS.
resource "tls_private_key" "backend" {
  count     = var.enable_backend_https ? 1 : 0
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "backend" {
  count           = var.enable_backend_https ? 1 : 0
  private_key_pem = tls_private_key.backend[0].private_key_pem

  subject {
    common_name  = var.backend_cert_common_name
    organization = "ReinventionAI Internal Backend TLS"
  }

  # SAN must match the backend-hostname AGIC sends so App Gateway can validate
  # the backend certificate against the trusted root.
  dns_names = [var.backend_cert_common_name]

  validity_period_hours = var.backend_cert_validity_hours
  early_renewal_hours   = 720

  allowed_uses = [
    "key_encipherment",
    "digital_signature",
    "server_auth",
  ]
}

locals {
  backend_pool_name  = "${var.name}-bep"
  frontend_port_http = "${var.name}-fe-http"
  frontend_ip_name   = "${var.name}-fe-ip"
  http_setting_name  = "${var.name}-be-http"
  listener_name      = "${var.name}-lst-http"
  request_rule_name  = "${var.name}-rqr-http"
}

resource "azurerm_public_ip" "agw" {
  name                = var.public_ip_name
  location            = var.location
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = var.zones
  tags                = var.tags
}

# Optional WAF policy (parallels alb_enable_waf, default monitoring/Detection).
resource "azurerm_web_application_firewall_policy" "agw" {
  count               = var.enable_waf ? 1 : 0
  name                = "${var.name}-waf"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  policy_settings {
    enabled = true
    mode    = var.waf_mode
  }

  managed_rules {
    managed_rule_set {
      type    = "OWASP"
      version = "3.2"
    }
  }
}

resource "azurerm_application_gateway" "main" {
  name                = var.name
  location            = var.location
  resource_group_name = var.resource_group_name
  zones               = var.zones
  firewall_policy_id  = var.enable_waf ? azurerm_web_application_firewall_policy.agw[0].id : null
  tags                = var.tags

  sku {
    name = var.sku
    tier = var.sku
  }

  autoscale_configuration {
    min_capacity = var.min_capacity
    max_capacity = var.max_capacity
  }

  # ---- TLS / SSL policy --------------------------------------------------
  # Required by the "azure-363-custom-ssl-policy" subscription policy, which
  # DENIES any Application Gateway that does not enforce TLS 1.2 with an
  # approved cipher suite set. A Custom policy pins the minimum protocol to
  # TLSv1_2 and lists only strong ECDHE/AES-GCM suites, none of which are in
  # the policy's banned list (3DES / DHE_DSS / plain-SHA suites).
  ssl_policy {
    policy_type          = var.ssl_policy_type
    policy_name          = var.ssl_policy_type == "Predefined" ? var.ssl_policy_name : null
    min_protocol_version = var.ssl_policy_type == "Custom" ? var.ssl_min_protocol_version : null
    cipher_suites        = var.ssl_policy_type == "Custom" ? var.ssl_cipher_suites : null
  }

  # ---- Backend end-to-end TLS trust (azure-362) --------------------------
  # Installs the backend cert's public half as a Trusted Root Certificate so
  # App Gateway trusts the pods during the E2E TLS handshake. Kept OUT of
  # ignore_changes (Terraform-authoritative) — AGIC preserves it because the
  # ingresses reference it by name (appgw-trusted-root-certificate annotation),
  # mirroring how the HSTS rewrite_rule_set is preserved.
  dynamic "trusted_root_certificate" {
    for_each = var.enable_backend_https ? [1] : []
    content {
      name = var.backend_trusted_root_cert_name
      data = base64encode(tls_self_signed_cert.backend[0].cert_pem)
    }
  }

  gateway_ip_configuration {
    name      = "gateway-ip-config"
    subnet_id = var.subnet_id
  }

  frontend_port {
    name = local.frontend_port_http
    port = 80
  }

  frontend_ip_configuration {
    name                 = local.frontend_ip_name
    public_ip_address_id = azurerm_public_ip.agw.id
  }

  # ---- Placeholder data-plane config (AGIC manages the real values) ----
  backend_address_pool {
    name = local.backend_pool_name
  }

  backend_http_settings {
    name                  = local.http_setting_name
    cookie_based_affinity = "Disabled"
    port                  = 443
    protocol              = "Https"
    request_timeout       = 30
  }

  http_listener {
    name                           = local.listener_name
    frontend_ip_configuration_name = local.frontend_ip_name
    frontend_port_name             = local.frontend_port_http
    protocol                       = "Http"
  }

  request_routing_rule {
    name                       = local.request_rule_name
    rule_type                  = "Basic"
    priority                   = 100
    http_listener_name         = local.listener_name
    backend_address_pool_name  = local.backend_pool_name
    backend_http_settings_name = local.http_setting_name
  }

  # ---- Security response headers (HSTS) ----------------------------------
  # AGIC does not manage this rule set; it stays Terraform-owned and AGIC only
  # ATTACHES it to the routing rules it generates (via the
  # appgw.ingress.kubernetes.io/rewrite-rule-set annotation on the ingresses).
  # Injecting HSTS here satisfies the Accenture Application Security Standard
  # (max-age >= 31536000; includeSubDomains) so every environment is compliant
  # on (re)deploy without touching the app pods. Kept OUT of ignore_changes so
  # Terraform keeps the header value authoritative.
  rewrite_rule_set {
    name = var.rewrite_rule_set_name

    rewrite_rule {
      name          = "add-hsts-header"
      rule_sequence = 100

      response_header_configuration {
        header_name  = "Strict-Transport-Security"
        header_value = var.hsts_header_value
      }
    }

    # Keycloak's root "/" -> "/keycloak/" redirect is emitted by Quarkus using the
    # backend-hostname (backend.internal), which KC_HOSTNAME does not override.
    # Rewrite such Location headers to a host-relative path so the browser
    # resolves them against the public host instead of backend.internal.
    rewrite_rule {
      name          = "relative-backend-internal-location"
      rule_sequence = 90

      condition {
        variable    = "http_resp_Location"
        pattern     = ".*//backend\\.internal(.*)"
        ignore_case = true
        negate      = false
      }

      response_header_configuration {
        header_name  = "Location"
        header_value = "{http_resp_Location_1}"
      }
    }
  }

  lifecycle {
    ignore_changes = [
      # AGIC owns the data plane after creation.
      backend_address_pool,
      backend_http_settings,
      http_listener,
      probe,
      request_routing_rule,
      url_path_map,
      frontend_port,
      redirect_configuration,
      ssl_certificate,
      tags["managed-by-k8s-ingress"],
    ]
  }
}
