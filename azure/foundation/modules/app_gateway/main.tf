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
      version = ">= 4.0.0"
    }
  }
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
    port                  = 80
    protocol              = "Http"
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
