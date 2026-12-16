terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }

  backend "azurerm" {
    use_azuread_auth = true
  }
}

# This environment's own subscription.
provider "azurerm" {
  subscription_id     = var.subscription_id
  storage_use_azuread = true

  features {
    resource_group {
      prevent_deletion_if_contains_resources = true
    }
    key_vault {
      purge_soft_delete_on_destroy = false
    }
  }
}

# The platform (hub) subscription: only used to create the hub-side VNet peering.
provider "azurerm" {
  alias               = "hub"
  subscription_id     = var.platform_subscription_id
  storage_use_azuread = true
  features {}
}
