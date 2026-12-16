# HUB network: the single, shared place where traffic is inspected and where
# connectivity to the outside world (old datacentre, partners) terminates.
#   - Azure Firewall  : controls ALL egress from the spokes + DNATs partner SFTP
#   - VPN Gateway     : private link to the old datacentre (needed for the migration)
#   - Bastion         : optional, only useful once a jump host exists
# Workloads never live in the hub.

locals {
  subnets = {
    firewall = cidrsubnet(var.address_space, 4, 0) # AzureFirewallSubnet  /26
    bastion  = cidrsubnet(var.address_space, 4, 1) # AzureBastionSubnet   /26
    gateway  = cidrsubnet(var.address_space, 5, 4) # GatewaySubnet        /27
  }

  spoke_cidrs = [for s in values(var.spokes) : s.address_space]

  # For every spoke: the CIDRs of all *other* spokes (test must never reach prod).
  spoke_isolation = {
    for name, s in var.spokes : name => {
      source      = s.address_space
      destination = [for n, o in var.spokes : o.address_space if n != name]
    } if length(var.spokes) > 1
  }
}

resource "azurerm_virtual_network" "hub" {
  name                = "vnet-hub-${var.name_suffix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  address_space       = [var.address_space]
  tags                = var.tags
}

resource "azurerm_subnet" "firewall" {
  name                 = "AzureFirewallSubnet" # name is mandatory
  resource_group_name  = var.resource_group_name
  virtual_network_name = azurerm_virtual_network.hub.name
  address_prefixes     = [local.subnets.firewall]
}

resource "azurerm_subnet" "bastion" {
  name                 = "AzureBastionSubnet" # name is mandatory
  resource_group_name  = var.resource_group_name
  virtual_network_name = azurerm_virtual_network.hub.name
  address_prefixes     = [local.subnets.bastion]
}

resource "azurerm_subnet" "gateway" {
  name                 = "GatewaySubnet" # name is mandatory
  resource_group_name  = var.resource_group_name
  virtual_network_name = azurerm_virtual_network.hub.name
  address_prefixes     = [local.subnets.gateway]
}

# ------------------------------------------------------------------- firewall
resource "azurerm_public_ip" "firewall" {
  name                = "pip-fw-${var.name_suffix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = ["1", "2", "3"]
  tags                = var.tags
}

resource "azurerm_firewall_policy" "this" {
  name                     = "fwp-${var.name_suffix}"
  location                 = var.location
  resource_group_name      = var.resource_group_name
  sku                      = "Standard"
  threat_intelligence_mode = "Deny"
  tags                     = var.tags

  dns {
    proxy_enabled = true
  }
}

resource "azurerm_firewall_policy_rule_collection_group" "platform" {
  name               = "rcg-platform"
  firewall_policy_id = azurerm_firewall_policy.this.id
  priority           = 100

  # 1. Environments are isolated from each other (default is deny anyway; this
  #    makes the intent explicit and shows up in the firewall logs).
  dynamic "network_rule_collection" {
    for_each = length(local.spoke_isolation) > 0 ? [1] : []
    content {
      name     = "deny-spoke-to-spoke"
      priority = 100
      action   = "Deny"

      dynamic "rule" {
        for_each = local.spoke_isolation
        content {
          name                  = "deny-${rule.key}-to-other-spokes"
          protocols             = ["Any"]
          source_addresses      = [rule.value.source]
          destination_addresses = rule.value.destination
          destination_ports     = ["*"]
        }
      }
    }
  }

  # 2. Time sync is the only non-HTTP(S) egress AKS nodes need.
  network_rule_collection {
    name     = "allow-node-basics"
    priority = 200
    action   = "Allow"

    rule {
      name                  = "ntp"
      protocols             = ["UDP"]
      source_addresses      = local.spoke_cidrs
      destination_addresses = ["*"]
      destination_ports     = ["123"]
    }
  }

  # 3. HTTP(S) egress by FQDN allow-list (everything else is blocked).
  application_rule_collection {
    name     = "allow-platform-egress"
    priority = 300
    action   = "Allow"

    rule {
      name                  = "aks-required"
      source_addresses      = local.spoke_cidrs
      destination_fqdn_tags = ["AzureKubernetesService"]
      protocols {
        type = "Https"
        port = 443
      }
      protocols {
        type = "Http"
        port = 80
      }
    }

    rule {
      name              = "container-images-and-identity"
      source_addresses  = local.spoke_cidrs
      destination_fqdns = var.allowed_egress_fqdns
      protocols {
        type = "Https"
        port = 443
      }
    }
  }

  # 4. Partner SFTP: the firewall's public IP:22 is forwarded to the SFTP
  #    internal load balancer in the prod spoke. This is the ONLY inbound path
  #    that is not the web WAF.
  dynamic "nat_rule_collection" {
    for_each = var.sftp_ilb_ip == null ? [] : [1]
    content {
      name     = "dnat-partner-sftp"
      priority = 400
      action   = "Dnat"

      rule {
        name                = "sftp-from-partners"
        protocols           = ["TCP"]
        source_addresses    = var.sftp_allowed_source_ips
        destination_address = azurerm_public_ip.firewall.ip_address
        destination_ports   = ["22"]
        translated_address  = var.sftp_ilb_ip
        translated_port     = "22"
      }
    }
  }
}

resource "azurerm_firewall" "this" {
  name                = "afw-${var.name_suffix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  sku_name            = "AZFW_VNet"
  sku_tier            = "Standard"
  firewall_policy_id  = azurerm_firewall_policy.this.id
  zones               = ["1", "2", "3"]
  tags                = var.tags

  ip_configuration {
    name                 = "primary"
    subnet_id            = azurerm_subnet.firewall.id
    public_ip_address_id = azurerm_public_ip.firewall.id
  }
}

resource "azurerm_monitor_diagnostic_setting" "firewall" {
  count                          = var.log_analytics_workspace_id == null ? 0 : 1
  name                           = "to-log-analytics"
  target_resource_id             = azurerm_firewall.this.id
  log_analytics_workspace_id     = var.log_analytics_workspace_id
  log_analytics_destination_type = "Dedicated"

  enabled_log {
    category_group = "allLogs"
  }
}

# -------------------------------------------------------- on-prem connectivity
resource "azurerm_public_ip" "vpn" {
  count               = var.enable_vpn_gateway ? 1 : 0
  name                = "pip-vgw-${var.name_suffix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = ["1", "2", "3"]
  tags                = var.tags
}

resource "azurerm_virtual_network_gateway" "vpn" {
  count               = var.enable_vpn_gateway ? 1 : 0
  name                = "vgw-${var.name_suffix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  type                = "Vpn"
  vpn_type            = "RouteBased"
  sku                 = "VpnGw2AZ"
  generation          = "Generation2"
  active_active       = false
  tags                = var.tags

  ip_configuration {
    name                          = "primary"
    public_ip_address_id          = azurerm_public_ip.vpn[0].id
    private_ip_address_allocation = "Dynamic"
    subnet_id                     = azurerm_subnet.gateway.id
  }
  # The local network gateway + connection to the old datacentre are created
  # once UBsend supplies the on-prem device details (see README, open questions).
}

# ------------------------------------------------------------------- bastion
resource "azurerm_public_ip" "bastion" {
  count               = var.enable_bastion ? 1 : 0
  name                = "pip-bas-${var.name_suffix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = var.tags
}

resource "azurerm_bastion_host" "this" {
  count               = var.enable_bastion ? 1 : 0
  name                = "bas-${var.name_suffix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  sku                 = "Basic"
  tags                = var.tags

  ip_configuration {
    name                 = "primary"
    subnet_id            = azurerm_subnet.bastion.id
    public_ip_address_id = azurerm_public_ip.bastion[0].id
  }
}
