# PRODUCTION environment. Sized for 5x normal traffic in November/December and for
# RPO <= 15 min / RTO <= 2 h (zone-redundant everything + regional DB failover group).

data "terraform_remote_state" "platform" {
  backend = "azurerm"
  config = {
    resource_group_name  = var.state.resource_group_name
    storage_account_name = var.state.storage_account_name
    container_name       = "tfstate-platform"
    key                  = "platform.tfstate"
    use_azuread_auth     = true
    subscription_id      = var.platform_subscription_id
  }
}

module "environment" {
  source = "../../modules/environment"
  providers = {
    azurerm     = azurerm
    azurerm.hub = azurerm.hub
  }

  env           = "prod"
  location      = "northeurope"
  dr_location   = "westeurope" # EU paired region: SQL failover group (RPO ~5 s)
  address_space = "10.30.0.0/16"
  name_suffix   = var.name_suffix
  hostname      = "app.ubsend.example" # TODO: real customer host name

  hub                    = data.terraform_remote_state.platform.outputs.hub
  acr_id                 = data.terraform_remote_state.platform.outputs.acr_id
  deploy_principal_id    = var.deploy_principal_id
  terraform_principal_id = var.terraform_principal_id

  kubernetes_version = "1.31"
  # Capacity plan: baseline = today's load with N+1 headroom across 3 zones.
  # Ceiling = 5x peak. The autoscaler grows into it; raise the floor to ~9 in late October.
  apps_min_count = 3
  apps_max_count = 18

  sql_sku_name       = "GP_Gen5_8" # re-baseline from the old VM's real CPU/IO before go-live
  sql_max_size_gb    = 512
  sql_zone_redundant = true
  sql_admin_group    = var.sql_admin_group

  waf_mode           = "Prevention"
  appgw_min_capacity = 2
  appgw_max_capacity = 20
  web_entry_enabled  = var.web_entry_enabled

  secret_officers_group_object_id = var.secret_officers_group_object_id
  operators_group_object_id       = var.operators_group_object_id
  alert_emails                    = var.alert_emails
}
