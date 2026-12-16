# One Key Vault per environment. Access is by Azure RBAC only (no access policies),
# network access is private-only, and deletion is recoverable (soft delete + purge protection).
# Secret VALUES are never created by Terraform (they would land in state):
# they are set out-of-band, see docs/secrets-and-security.md.

data "azurerm_client_config" "current" {}

resource "azurerm_key_vault" "this" {
  name                = var.name
  location            = var.location
  resource_group_name = var.resource_group_name
  tenant_id           = data.azurerm_client_config.current.tenant_id
  sku_name            = "standard"

  rbac_authorization_enabled    = true
  purge_protection_enabled      = true
  soft_delete_retention_days    = 90
  public_network_access_enabled = false
  tags                          = var.tags

  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
  }
}

module "private_endpoint" {
  source              = "../private_endpoint"
  name                = "kv-${var.env}"
  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = var.pe_subnet_id
  vnet_id             = var.vnet_id
  target_resource_id  = azurerm_key_vault.this.id
  subresource         = "vault"
  dns_zone_name       = "privatelink.vaultcore.azure.net"
  tags                = var.tags
}

# Identities that may READ secrets (never write): app workload identities, App Gateway.
resource "azurerm_role_assignment" "readers" {
  for_each             = var.secret_reader_principal_ids
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = each.value
  principal_type       = "ServicePrincipal"
}

# Humans who rotate/create secrets (a small group, activated via PIM).
resource "azurerm_role_assignment" "officers" {
  count                = var.secret_officers_group_object_id == null ? 0 : 1
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = var.secret_officers_group_object_id
  principal_type       = "Group"
}

resource "azurerm_monitor_diagnostic_setting" "audit" {
  name                       = "audit-to-log-analytics"
  target_resource_id         = azurerm_key_vault.this.id
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category = "AuditEvent" # who read which secret, when
  }
}
