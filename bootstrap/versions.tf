terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }

  # Step 2 (after the first apply): uncomment, then `terraform init -migrate-state`.
  # backend "azurerm" {
  #   resource_group_name  = "rg-ubsend-tfstate"
  #   storage_account_name = "<state_storage_account_name>"
  #   container_name       = "tfstate-bootstrap"
  #   key                  = "bootstrap.tfstate"
  #   use_azuread_auth     = true
  # }
}

provider "azurerm" {
  subscription_id     = var.subscription_ids.platform
  storage_use_azuread = true # state storage has shared keys disabled

  features {
    resource_group {
      prevent_deletion_if_contains_resources = true
    }
  }
}
