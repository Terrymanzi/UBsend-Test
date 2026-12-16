# One complete UBsend environment (spoke). `test` and `prod` call THIS module with
# different sizes, so test is a faithful rehearsal of prod (same code, smaller scale).
#
#   Internet -> WAF (App Gateway) -> internal ingress LB -> pods (AKS) -> SQL / Key Vault (private endpoints)
#   Partners -> hub firewall (DNAT :22) -> SFTP internal LB -> SFTP pods -> Azure Files -> nightly batch -> SQL

terraform {
  required_providers {
    azurerm = {
      source                = "hashicorp/azurerm"
      version               = "~> 4.0"
      configuration_aliases = [azurerm.hub]
    }
  }
}

locals {
  tags = merge(var.tags, { environment = var.env })

  # Static private IPs for the two internal load balancers (high in the subnet so
  # they never collide with node IPs, which are allocated from the bottom).
  ingress_ilb_ip = cidrhost(module.spoke.aks_subnet_cidr, 250)
  sftp_ilb_ip    = cidrhost(module.spoke.aks_subnet_cidr, 251)
}

resource "azurerm_resource_group" "this" {
  name     = "rg-ubsend-${var.env}"
  location = var.location
  tags     = local.tags
}

# ------------------------------------------------------------------ networking
module "spoke" {
  source = "../spoke"
  providers = {
    azurerm     = azurerm
    azurerm.hub = azurerm.hub
  }

  name                    = var.env
  location                = var.location
  resource_group_name     = azurerm_resource_group.this.name
  address_space           = var.address_space
  hub_address_space       = var.hub.address_space
  hub_vnet_id             = var.hub.vnet_id
  hub_vnet_name           = var.hub.vnet_name
  hub_resource_group_name = var.hub.resource_group_name
  hub_firewall_private_ip = var.hub.firewall_private_ip
  hub_has_vpn_gateway     = var.hub.has_vpn_gateway
  tags                    = local.tags
}

# ------------------------------------------------------------------ observability
module "monitoring" {
  source              = "../monitoring"
  env                 = var.env
  location            = var.location
  resource_group_name = azurerm_resource_group.this.name
  alert_emails        = var.alert_emails
  tags                = local.tags
}

# --------------------------------------------------------------------- cluster
module "aks" {
  source = "../aks"

  name                       = var.env
  location                   = var.location
  resource_group_name        = azurerm_resource_group.this.name
  kubernetes_version         = var.kubernetes_version
  subnet_id                  = module.spoke.aks_subnet_id
  route_table_id             = module.spoke.route_table_id
  acr_id                     = var.acr_id
  log_analytics_workspace_id = module.monitoring.log_analytics_workspace_id
  system_vm_size             = var.system_vm_size
  apps_vm_size               = var.apps_vm_size
  apps_min_count             = var.apps_min_count
  apps_max_count             = var.apps_max_count
  deploy_principal_id        = var.deploy_principal_id
  cluster_admin_principal_id = var.terraform_principal_id
  operators_group_object_id  = var.operators_group_object_id
  tags                       = local.tags
}

# Connect the cluster to the managed Prometheus store.
resource "azurerm_monitor_data_collection_rule_association" "prometheus" {
  name                    = "dcra-prom-${var.env}"
  target_resource_id      = module.aks.id
  data_collection_rule_id = module.monitoring.prometheus_dcr_id
}

# ------------------------------------------------------ workload identities
# One identity per workload, each trusted ONLY for its own namespace/serviceaccount.
module "identity_web" {
  source              = "../app_identity"
  name                = "ubsend-web-${var.env}"
  location            = var.location
  resource_group_name = azurerm_resource_group.this.name
  oidc_issuer_url     = module.aks.oidc_issuer_url
  namespace           = "ubsend-web"
  service_account     = "ubsend-web"
  tags                = local.tags
}

module "identity_sftp" {
  source              = "../app_identity"
  name                = "ubsend-sftp-${var.env}"
  location            = var.location
  resource_group_name = azurerm_resource_group.this.name
  oidc_issuer_url     = module.aks.oidc_issuer_url
  namespace           = "ubsend-sftp"
  service_account     = "ubsend-sftp"
  tags                = local.tags
}

module "identity_batch" {
  source              = "../app_identity"
  name                = "ubsend-batch-${var.env}"
  location            = var.location
  resource_group_name = azurerm_resource_group.this.name
  oidc_issuer_url     = module.aks.oidc_issuer_url
  namespace           = "ubsend-sftp"
  service_account     = "ubsend-batch"
  tags                = local.tags
}

resource "azurerm_user_assigned_identity" "appgw" {
  name                = "id-appgw-${var.env}"
  location            = var.location
  resource_group_name = azurerm_resource_group.this.name
  tags                = local.tags
}

# ------------------------------------------------------------------- secrets
module "keyvault" {
  source = "../keyvault"

  name                            = "kv-ubsend-${var.env}-${var.name_suffix}"
  env                             = var.env
  location                        = var.location
  resource_group_name             = azurerm_resource_group.this.name
  pe_subnet_id                    = module.spoke.pe_subnet_id
  vnet_id                         = module.spoke.vnet_id
  log_analytics_workspace_id      = module.monitoring.log_analytics_workspace_id
  secret_officers_group_object_id = var.secret_officers_group_object_id
  tags                            = local.tags

  secret_reader_principal_ids = {
    web   = module.identity_web.principal_id
    sftp  = module.identity_sftp.principal_id
    batch = module.identity_batch.principal_id
    appgw = azurerm_user_assigned_identity.appgw.principal_id
  }
}

# ------------------------------------------------------------------ database
module "sql" {
  source = "../sql"

  env                        = var.env
  server_name                = "sql-ubsend-${var.env}-${var.name_suffix}"
  location                   = var.location
  dr_location                = var.dr_location
  resource_group_name        = azurerm_resource_group.this.name
  sku_name                   = var.sql_sku_name
  max_size_gb                = var.sql_max_size_gb
  zone_redundant             = var.sql_zone_redundant
  admin_group_name           = var.sql_admin_group.name
  admin_group_object_id      = var.sql_admin_group.object_id
  pe_subnet_id               = module.spoke.pe_subnet_id
  vnet_id                    = module.spoke.vnet_id
  log_analytics_workspace_id = module.monitoring.log_analytics_workspace_id
  tags                       = local.tags
}

# --------------------------------------------------------------- web entry (WAF)
# Two-phase first deploy: apply with web_entry_enabled=false, upload the TLS
# certificate to Key Vault, then apply again with true (docs/environment-setup.md).
module "appgw" {
  count  = var.web_entry_enabled ? 1 : 0
  source = "../appgw"

  env                        = var.env
  location                   = var.location
  resource_group_name        = azurerm_resource_group.this.name
  subnet_id                  = module.spoke.appgw_subnet_id
  identity_id                = azurerm_user_assigned_identity.appgw.id
  hostname                   = var.hostname
  backend_ip                 = local.ingress_ilb_ip
  certificate_secret_id      = "${trimsuffix(module.keyvault.vault_uri, "/")}/secrets/${var.certificate_name}"
  waf_mode                   = var.waf_mode
  min_capacity               = var.appgw_min_capacity
  max_capacity               = var.appgw_max_capacity
  log_analytics_workspace_id = module.monitoring.log_analytics_workspace_id
  tags                       = local.tags

  depends_on = [module.keyvault] # role assignment for the certificate read must exist first
}

module "alerts" {
  count  = var.web_entry_enabled ? 1 : 0
  source = "../alerts"

  env                     = var.env
  location                = var.location
  resource_group_name     = azurerm_resource_group.this.name
  hostname                = var.hostname
  application_insights_id = module.monitoring.application_insights_id
  action_group_id         = module.monitoring.action_group_id
  appgw_id                = module.appgw[0].id
  sql_database_id         = module.sql.database_id
  aks_id                  = module.aks.id
  tags                    = local.tags
}
