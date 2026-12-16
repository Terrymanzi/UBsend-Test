# PLATFORM stack: the shared hub that both environments attach to.
#   hub network + firewall + VPN | shared container registry | platform logs
# Apply order: bootstrap -> platform -> test -> prod  (docs/environment-setup.md)

locals {
  tags = {
    application = "ubsend"
    managed_by  = "terraform"
    layer       = "platform"
  }

  # Must match the formula in modules/environment (host .251 of the AKS subnet).
  prod_sftp_ilb_ip = cidrhost(cidrsubnet(var.spoke_address_spaces["prod"], 7, 0), 251)

  # AcrPull is the only role the spoke pipelines may hand out on the registry.
  acr_pull_role_id = "7f951dda-4ed3-4680-a7ca-43fe172d538d"
  acr_pull_only_condition = join("", [
    "((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR ",
    "(@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${local.acr_pull_role_id}})) AND ",
    "((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR ",
    "(@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${local.acr_pull_role_id}}))",
  ])
}

resource "azurerm_resource_group" "hub" {
  name     = "rg-ubsend-hub"
  location = var.location
  tags     = local.tags
}

resource "azurerm_resource_group" "shared" {
  name     = "rg-ubsend-shared"
  location = var.location
  tags     = local.tags
}

resource "azurerm_log_analytics_workspace" "platform" {
  name                = "log-ubsend-platform"
  location            = var.location
  resource_group_name = azurerm_resource_group.shared.name
  sku                 = "PerGB2018"
  retention_in_days   = 90
  tags                = local.tags
}

module "hub" {
  source = "../../modules/hub"

  name_suffix                = "ubsend-neu"
  location                   = var.location
  resource_group_name        = azurerm_resource_group.hub.name
  address_space              = var.hub_address_space
  spokes                     = { for k, v in var.spoke_address_spaces : k => { address_space = v } }
  sftp_ilb_ip                = local.prod_sftp_ilb_ip
  sftp_allowed_source_ips    = var.sftp_allowed_source_ips
  enable_vpn_gateway         = var.enable_vpn_gateway
  log_analytics_workspace_id = azurerm_log_analytics_workspace.platform.id
  tags                       = local.tags
}

module "acr" {
  source = "../../modules/acr"

  name                = var.acr_name
  resource_group_name = azurerm_resource_group.shared.name
  location            = var.location
  replica_locations   = [var.dr_location]
  tags                = local.tags
}

# ------------------------------------------------- cross-stack permissions
# Spoke pipelines create the spoke<->hub peering, so they need write access on the hub VNet (only).
resource "azurerm_role_assignment" "spoke_peering" {
  for_each             = { for k, v in var.principal_ids.terraform : k => v if k != "platform" }
  scope                = module.hub.vnet_id
  role_definition_name = "Network Contributor"
  principal_id         = each.value
  principal_type       = "ServicePrincipal"
}

# Spoke pipelines attach AKS kubelet identities to the registry: they may assign AcrPull and NOTHING else.
resource "azurerm_role_assignment" "spoke_grants_acr_pull" {
  for_each             = { for k, v in var.principal_ids.terraform : k => v if k != "platform" }
  scope                = module.acr.id
  role_definition_name = "Role Based Access Control Administrator"
  principal_id         = each.value
  principal_type       = "ServicePrincipal"
  condition_version    = "2.0"
  condition            = local.acr_pull_only_condition
}

# The build identity (main branch only) may push images; nothing else.
resource "azurerm_role_assignment" "build_acr_push" {
  scope                = module.acr.id
  role_definition_name = "AcrPush"
  principal_id         = var.principal_ids.build
  principal_type       = "ServicePrincipal"
}
