variable "env" {
  description = "test | prod"
  type        = string

  validation {
    condition     = contains(["test", "prod"], var.env)
    error_message = "env must be test or prod."
  }
}

variable "location" {
  description = "Primary EU region."
  type        = string
  default     = "northeurope"
}

variable "dr_location" {
  description = "EU disaster-recovery region for the database failover group; null = single region."
  type        = string
  default     = null
}

variable "address_space" {
  description = "Spoke /16."
  type        = string
}

variable "name_suffix" {
  description = "Short unique string that makes globally-unique names (Key Vault, SQL) collision-free."
  type        = string
}

variable "hub" {
  description = "Outputs of the platform stack."
  type = object({
    address_space       = string
    vnet_id             = string
    vnet_name           = string
    resource_group_name = string
    firewall_private_ip = string
    has_vpn_gateway     = bool
  })
}

variable "acr_id" {
  type = string
}

variable "deploy_principal_id" {
  description = "Object ID of this environment's GitHub deploy identity (from bootstrap)."
  type        = string
}

variable "terraform_principal_id" {
  description = "Object ID of the Terraform/infra pipeline identity of this environment (bootstrap output)."
  type        = string
}

variable "kubernetes_version" {
  type = string
}

variable "system_vm_size" {
  type    = string
  default = "Standard_D2ds_v5"
}

variable "apps_vm_size" {
  type    = string
  default = "Standard_D4ds_v5"
}

variable "apps_min_count" {
  type = number
}

variable "apps_max_count" {
  type = number
}

variable "sql_sku_name" {
  type = string
}

variable "sql_max_size_gb" {
  type    = number
  default = 512
}

variable "sql_zone_redundant" {
  type    = bool
  default = true
}

variable "sql_admin_group" {
  description = "Entra group that administers SQL."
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

variable "hostname" {
  description = "Public host name of this environment, e.g. app.ubsend.example or test.ubsend.example."
  type        = string
}

variable "certificate_name" {
  description = "Name of the TLS certificate object in this environment's Key Vault."
  type        = string
  default     = "frontend-cert"
}

variable "web_entry_enabled" {
  description = "Create the WAF + alerts. Set false on the very first apply, until the certificate is in Key Vault."
  type        = bool
  default     = true
}

variable "waf_mode" {
  type    = string
  default = "Prevention"
}

variable "appgw_min_capacity" {
  type    = number
  default = 2
}

variable "appgw_max_capacity" {
  type    = number
  default = 20
}

variable "tags" {
  type    = map(string)
  default = {}
}
