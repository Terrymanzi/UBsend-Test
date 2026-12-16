# Public web entry for customers: Layer-7 load balancer + Web Application Firewall.
# (Replaces the hardware load balancer.) TLS is terminated here with a certificate
# read from Key Vault by a managed identity; the WAF blocks OWASP-class attacks and
# rate-limits abusive clients before anything reaches the cluster.
# Autoscaling capacity absorbs the 5x November/December peak.

resource "azurerm_public_ip" "this" {
  name                = "pip-appgw-${var.env}"
  location            = var.location
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = ["1", "2", "3"]
  tags                = var.tags
}

resource "azurerm_web_application_firewall_policy" "this" {
  name                = "waf-${var.env}"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  policy_settings {
    enabled                     = true
    mode                        = var.waf_mode
    request_body_check          = true
    max_request_body_size_in_kb = 128
  }

  managed_rules {
    managed_rule_set {
      type    = "Microsoft_DefaultRuleSet"
      version = "2.1"
    }
    managed_rule_set {
      type    = "Microsoft_BotManagerRuleSet"
      version = "1.1"
    }
  }

  custom_rules {
    name                 = "rate-limit-per-client"
    priority             = 10
    rule_type            = "RateLimitRule"
    action               = "Block"
    rate_limit_duration  = "OneMin"
    rate_limit_threshold = var.rate_limit_per_minute

    group_rate_limit_by = "ClientAddr"

    match_conditions {
      operator           = "IPMatch"
      negation_condition = true
      match_variables {
        variable_name = "RemoteAddr"
      }
      match_values = ["127.0.0.1/32"]
    }
  }
}

locals {
  frontend_ip  = "public"
  backend_pool = "aks-ingress-ilb"
  backend_http = "ingress-http"
  probe        = "ingress-ready"
  https_listen = "https"
  http_listen  = "http"
}

resource "azurerm_application_gateway" "this" {
  name                = "agw-${var.env}"
  location            = var.location
  resource_group_name = var.resource_group_name
  zones               = ["1", "2", "3"]
  firewall_policy_id  = azurerm_web_application_firewall_policy.this.id
  tags                = var.tags

  sku {
    name = "WAF_v2"
    tier = "WAF_v2"
  }

  autoscale_configuration {
    min_capacity = var.min_capacity
    max_capacity = var.max_capacity
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [var.identity_id]
  }

  ssl_policy {
    policy_type = "Predefined"
    policy_name = "AppGwSslPolicy20220101S" # TLS 1.2+
  }

  gateway_ip_configuration {
    name      = "gateway-ip"
    subnet_id = var.subnet_id
  }

  frontend_ip_configuration {
    name                 = local.frontend_ip
    public_ip_address_id = azurerm_public_ip.this.id
  }

  frontend_port {
    name = "port-443"
    port = 443
  }

  frontend_port {
    name = "port-80"
    port = 80
  }

  # Versionless secret id => Application Gateway picks up renewed certificates automatically.
  ssl_certificate {
    name                = "frontend-cert"
    key_vault_secret_id = var.certificate_secret_id
  }

  backend_address_pool {
    name         = local.backend_pool
    ip_addresses = [var.backend_ip] # static private IP of the AKS internal ingress load balancer
  }

  probe {
    name                = local.probe
    protocol            = "Http"
    host                = var.hostname
    path                = "/healthz/ready"
    interval            = 15
    timeout             = 10
    unhealthy_threshold = 3
    match {
      status_code = ["200-299"]
    }
  }

  backend_http_settings {
    name                  = local.backend_http
    port                  = 80
    protocol              = "Http"
    cookie_based_affinity = "Disabled"
    request_timeout       = 60
    host_name             = var.hostname
    probe_name            = local.probe
  }

  http_listener {
    name                           = local.https_listen
    frontend_ip_configuration_name = local.frontend_ip
    frontend_port_name             = "port-443"
    protocol                       = "Https"
    ssl_certificate_name           = "frontend-cert"
    host_name                      = var.hostname
  }

  http_listener {
    name                           = local.http_listen
    frontend_ip_configuration_name = local.frontend_ip
    frontend_port_name             = "port-80"
    protocol                       = "Http"
    host_name                      = var.hostname
  }

  redirect_configuration {
    name                 = "http-to-https"
    redirect_type        = "Permanent"
    target_listener_name = local.https_listen
    include_path         = true
    include_query_string = true
  }

  request_routing_rule {
    name                       = "https-to-aks"
    priority                   = 100
    rule_type                  = "Basic"
    http_listener_name         = local.https_listen
    backend_address_pool_name  = local.backend_pool
    backend_http_settings_name = local.backend_http
  }

  request_routing_rule {
    name                        = "http-redirect"
    priority                    = 200
    rule_type                   = "Basic"
    http_listener_name          = local.http_listen
    redirect_configuration_name = "http-to-https"
  }
}

resource "azurerm_monitor_diagnostic_setting" "this" {
  name                       = "to-log-analytics"
  target_resource_id         = azurerm_application_gateway.this.id
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category_group = "allLogs"
  }
}
