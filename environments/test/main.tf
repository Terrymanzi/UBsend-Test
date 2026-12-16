# TEST environment: a smaller but structurally identical copy of prod.
# Used to rehearse every change (including the go-live runbook) before prod.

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

  env           = "test"
  location      = "northeurope"
  dr_location   = null # no regional DR for test
  address_space = "10.20.0.0/16"
  name_suffix   = var.name_suffix
  hostname      = "test.ubsend.example" # TODO: real test host name

  hub                    = data.terraform_remote_state.platform.outputs.hub
  acr_id                 = data.terraform_remote_state.platform.outputs.acr_id
  deploy_principal_id    = var.deploy_principal_id
  terraform_principal_id = var.terraform_principal_id

  kubernetes_version = "1.31"
  apps_min_count     = 3 # one node per zone
  apps_max_count     = 6

  sql_sku_name       = "GP_Gen5_4"
  sql_max_size_gb    = 128 # anonymised subset, not the 400 GB production copy
  sql_zone_redundant = false
  sql_admin_group    = var.sql_admin_group

  waf_mode           = "Detection" # tune false positives here before enforcing in prod
  appgw_min_capacity = 0
  appgw_max_capacity = 4
  web_entry_enabled  = var.web_entry_enabled

  secret_officers_group_object_id = var.secret_officers_group_object_id
  operators_group_object_id       = var.operators_group_object_id
  alert_emails                    = var.alert_emails
}
