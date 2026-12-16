output "state" {
  description = "Backend settings for every other stack."
  value = {
    resource_group_name  = azurerm_resource_group.state.name
    storage_account_name = azurerm_storage_account.state.name
    containers           = { for k, c in azurerm_storage_container.state : k => c.name }
  }
}

# These are IDs, not secrets. Store them as GitHub *variables* (not secrets).
output "github_variables" {
  description = "Values to put in GitHub repository/environment variables."
  value = {
    AZURE_TENANT_ID           = azurerm_user_assigned_identity.build.tenant_id
    AZURE_CLIENT_ID_BUILD     = azurerm_user_assigned_identity.build.client_id
    AZURE_CLIENT_ID_PLAN      = azurerm_user_assigned_identity.plan.client_id
    AZURE_CLIENT_ID_TERRAFORM = { for k, i in azurerm_user_assigned_identity.terraform : k => i.client_id }
    AZURE_CLIENT_ID_DEPLOY    = { for k, i in azurerm_user_assigned_identity.deploy : k => i.client_id }
    AZURE_SUBSCRIPTION_IDS    = var.subscription_ids
  }
}

# Principal (object) IDs are consumed by the platform/env stacks for role assignments.
output "principal_ids" {
  value = {
    build     = azurerm_user_assigned_identity.build.principal_id
    terraform = { for k, i in azurerm_user_assigned_identity.terraform : k => i.principal_id }
    deploy    = { for k, i in azurerm_user_assigned_identity.deploy : k => i.principal_id }
    plan      = azurerm_user_assigned_identity.plan.principal_id
  }
}
