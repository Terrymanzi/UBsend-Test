# -----------------------------------------------------------------------------
# BOOTSTRAP - run ONCE by a human (Owner) from an empty tenant, with LOCAL state.
#
# It creates the things every other stack depends on and that cannot create
# themselves (the chicken-and-egg layer):
#   1. Terraform remote-state storage (one container per stack, Entra auth only)
#   2. Pipeline identities with OIDC federation to GitHub (NO secrets, NO keys)
#   3. Least-privilege role assignments for those identities
#   4. A guard-rail policy: resources may only be created in EU regions
#
# After the first apply, uncomment the backend block in versions.tf and run
# `terraform init -migrate-state` so this layer's own state is protected too.
# See docs/environment-setup.md for the order and the reasoning.
# -----------------------------------------------------------------------------

locals {
  # Stacks that have their own state + their own pipeline identity.
  stacks = {
    platform = { subscription_id = var.subscription_ids.platform, github_environment = "infra-platform" }
    test     = { subscription_id = var.subscription_ids.test, github_environment = "infra-test" }
    prod     = { subscription_id = var.subscription_ids.prod, github_environment = "infra-prod" }
  }

  # Application deploy identities: only deploy to their own env's cluster.
  deploy_envs = {
    test = { github_environment = "test" }
    prod = { github_environment = "production" }
  }

  github_issuer = "https://token.actions.githubusercontent.com"
  github_aud    = ["api://AzureADTokenExchange"]

  # Built-in role definition used for the EU-only guard-rail ("Allowed locations").
  allowed_locations_policy_id = "/providers/Microsoft.Authorization/policyDefinitions/e56962a6-4747-49cd-b67b-bf8b01975c4c"
}

# ---------------------------------------------------------------- state storage
resource "azurerm_resource_group" "state" {
  name     = "rg-ubsend-tfstate"
  location = var.location
  tags     = var.tags
}

resource "azurerm_storage_account" "state" {
  name                     = var.state_storage_account_name
  resource_group_name      = azurerm_resource_group.state.name
  location                 = azurerm_resource_group.state.location
  account_tier             = "Standard"
  account_replication_type = "GZRS" # zone + paired-region redundancy, both regions inside the EU

  min_tls_version                 = "TLS1_2"
  https_traffic_only_enabled      = true
  allow_nested_items_to_be_public = false
  shared_access_key_enabled       = false # no storage keys exist -> only Entra identities can touch state
  default_to_oauth_authentication = true

  blob_properties {
    versioning_enabled = true # roll back a corrupted state file
    delete_retention_policy {
      days = 30
    }
    container_delete_retention_policy {
      days = 30
    }
  }

  tags = var.tags
}

resource "azurerm_storage_container" "state" {
  for_each              = toset(concat(keys(local.stacks), ["bootstrap"]))
  name                  = "tfstate-${each.key}"
  storage_account_id    = azurerm_storage_account.state.id
  container_access_type = "private"
}

resource "azurerm_management_lock" "state" {
  name       = "do-not-delete-tfstate"
  scope      = azurerm_resource_group.state.id
  lock_level = "CanNotDelete"
  notes      = "Terraform state. Deleting this loses the record of every resource."
}

# ------------------------------------------------- pipeline identities (OIDC)
# One identity per stack for `terraform apply`. The federated credential is bound
# to a GitHub *environment*, so only a job that passed that environment's
# protection rules (e.g. required reviewers for infra-prod) can obtain a token.
resource "azurerm_resource_group" "identity" {
  name     = "rg-ubsend-identity"
  location = var.location
  tags     = var.tags
}

resource "azurerm_user_assigned_identity" "terraform" {
  for_each            = local.stacks
  name                = "id-gh-terraform-${each.key}"
  resource_group_name = azurerm_resource_group.identity.name
  location            = azurerm_resource_group.identity.location
  tags                = var.tags
}

resource "azurerm_federated_identity_credential" "terraform" {
  for_each            = local.stacks
  name                = "github-${each.value.github_environment}"
  resource_group_name = azurerm_resource_group.identity.name
  parent_id           = azurerm_user_assigned_identity.terraform[each.key].id
  issuer              = local.github_issuer
  audience            = local.github_aud
  subject             = "repo:${var.github_repository}:environment:${each.value.github_environment}"
}

# `terraform plan` on pull requests: read-only on Azure, can only read/lock state.
resource "azurerm_user_assigned_identity" "plan" {
  name                = "id-gh-terraform-plan"
  resource_group_name = azurerm_resource_group.identity.name
  location            = azurerm_resource_group.identity.location
  tags                = var.tags
}

resource "azurerm_federated_identity_credential" "plan" {
  name                = "github-pull-request"
  resource_group_name = azurerm_resource_group.identity.name
  parent_id           = azurerm_user_assigned_identity.plan.id
  issuer              = local.github_issuer
  audience            = local.github_aud
  subject             = "repo:${var.github_repository}:pull_request"
}

# Build identity: may only push images, and only from the main branch.
resource "azurerm_user_assigned_identity" "build" {
  name                = "id-gh-build"
  resource_group_name = azurerm_resource_group.identity.name
  location            = azurerm_resource_group.identity.location
  tags                = var.tags
}

resource "azurerm_federated_identity_credential" "build" {
  name                = "github-main-branch"
  resource_group_name = azurerm_resource_group.identity.name
  parent_id           = azurerm_user_assigned_identity.build.id
  issuer              = local.github_issuer
  audience            = local.github_aud
  subject             = "repo:${var.github_repository}:ref:refs/heads/main"
}

# Deploy identities: may only deploy the application into their own cluster.
resource "azurerm_user_assigned_identity" "deploy" {
  for_each            = local.deploy_envs
  name                = "id-gh-deploy-${each.key}"
  resource_group_name = azurerm_resource_group.identity.name
  location            = azurerm_resource_group.identity.location
  tags                = var.tags
}

resource "azurerm_federated_identity_credential" "deploy" {
  for_each            = local.deploy_envs
  name                = "github-${each.value.github_environment}"
  resource_group_name = azurerm_resource_group.identity.name
  parent_id           = azurerm_user_assigned_identity.deploy[each.key].id
  issuer              = local.github_issuer
  audience            = local.github_aud
  subject             = "repo:${var.github_repository}:environment:${each.value.github_environment}"
}

# ------------------------------------------------------------- role assignments
# Terraform identities: Contributor + RBAC Administrator on THEIR subscription only.
# (RBAC Administrator, not Owner: can assign roles but cannot e.g. change billing
# or delete the subscription. Narrow it further with a condition once stable.)
resource "azurerm_role_assignment" "terraform_contributor" {
  for_each             = local.stacks
  scope                = "/subscriptions/${each.value.subscription_id}"
  role_definition_name = "Contributor"
  principal_id         = azurerm_user_assigned_identity.terraform[each.key].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "terraform_rbac_admin" {
  for_each             = local.stacks
  scope                = "/subscriptions/${each.value.subscription_id}"
  role_definition_name = "Role Based Access Control Administrator"
  principal_id         = azurerm_user_assigned_identity.terraform[each.key].principal_id
  principal_type       = "ServicePrincipal"
}

# Each terraform identity can only read/write the state container of its own stack.
resource "azurerm_role_assignment" "terraform_state" {
  for_each             = local.stacks
  scope                = azurerm_storage_container.state[each.key].resource_manager_id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.terraform[each.key].principal_id
  principal_type       = "ServicePrincipal"
}

# Spokes read the platform outputs (firewall IP, hub VNet id) from its state.
resource "azurerm_role_assignment" "spoke_reads_platform_state" {
  for_each             = toset(["test", "prod"])
  scope                = azurerm_storage_container.state["platform"].resource_manager_id
  role_definition_name = "Storage Blob Data Reader"
  principal_id         = azurerm_user_assigned_identity.terraform[each.key].principal_id
  principal_type       = "ServicePrincipal"
}

# Plan identity: Reader everywhere + lock/read state.
resource "azurerm_role_assignment" "plan_reader" {
  for_each             = local.stacks
  scope                = "/subscriptions/${each.value.subscription_id}"
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.plan.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "plan_state" {
  for_each             = local.stacks
  scope                = azurerm_storage_container.state[each.key].resource_manager_id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.plan.principal_id
  principal_type       = "ServicePrincipal"
}

# ----------------------------------------------------------- EU-only guard-rail
resource "azurerm_subscription_policy_assignment" "eu_only" {
  for_each             = local.stacks
  name                 = "eu-only-locations"
  display_name         = "UBsend: resources only in EU regions"
  subscription_id      = "/subscriptions/${each.value.subscription_id}"
  policy_definition_id = local.allowed_locations_policy_id
  parameters = jsonencode({
    # "global" is needed for location-less resources such as private DNS zones.
    listOfAllowedLocations = { value = concat(var.allowed_locations, ["global"]) }
  })
}
