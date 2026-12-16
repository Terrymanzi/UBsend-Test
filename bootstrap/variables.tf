variable "subscription_ids" {
  description = "One Azure subscription per blast-radius: platform (hub, shared services, state), test and prod."
  type = object({
    platform = string
    test     = string
    prod     = string
  })
}

variable "github_repository" {
  description = "GitHub repository in the form owner/name. Used as the OIDC trust subject."
  type        = string
}

variable "state_storage_account_name" {
  description = "Globally unique, 3-24 lowercase letters/digits, e.g. stubsendtfstate01."
  type        = string
}

variable "location" {
  description = "Primary EU region."
  type        = string
  default     = "northeurope"

  validation {
    condition     = contains(["northeurope", "westeurope", "swedencentral", "francecentral", "germanywestcentral"], var.location)
    error_message = "Data must stay in the EU. Choose an EU region."
  }
}

variable "allowed_locations" {
  description = "Regions the guard-rail policy allows (primary + disaster-recovery region)."
  type        = list(string)
  default     = ["northeurope", "westeurope"]
}

variable "tags" {
  type = map(string)
  default = {
    application = "ubsend"
    managed_by  = "terraform"
    layer       = "bootstrap"
  }
}
