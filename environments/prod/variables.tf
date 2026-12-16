variable "subscription_id" {
  description = "Subscription of this environment."
  type        = string
}

variable "platform_subscription_id" {
  type = string
}

variable "state" {
  description = "Where the platform stack keeps its state (output `state` of bootstrap)."
  type = object({
    resource_group_name  = string
    storage_account_name = string
  })
}

variable "name_suffix" {
  description = "Short unique string for globally-unique names (2-6 lowercase letters/digits)."
  type        = string
}

variable "deploy_principal_id" {
  description = "Object ID of the GitHub deploy identity for this environment (bootstrap output)."
  type        = string
}

variable "terraform_principal_id" {
  description = "Object ID of the id-gh-terraform-prod identity (bootstrap output)."
  type        = string
}

variable "sql_admin_group" {
  type = object({
    name      = string
    object_id = string
  })
}

variable "secret_officers_group_object_id" {
  type    = string
  default = null
}

variable "operators_group_object_id" {
  type    = string
  default = null
}

variable "alert_emails" {
  type = list(string)
}

variable "web_entry_enabled" {
  description = "false on the very first apply (no TLS certificate in Key Vault yet)."
  type        = bool
  default     = true
}
