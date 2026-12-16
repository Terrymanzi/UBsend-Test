variable "env" {
  type = string
}

variable "server_name" {
  description = "Globally unique logical server name."
  type        = string
}

variable "database_name" {
  type    = string
  default = "ubsend"
}

variable "location" {
  type = string
}

variable "dr_location" {
  description = "EU paired region for the failover group, or null to disable."
  type        = string
  default     = null
}

variable "resource_group_name" {
  type = string
}

variable "sku_name" {
  description = "e.g. GP_Gen5_8 (General Purpose) or BC_Gen5_8 (Business Critical)."
  type        = string
}

variable "max_size_gb" {
  description = "Current data is ~400 GB; leave growth headroom."
  type        = number
  default     = 512
}

variable "zone_redundant" {
  type    = bool
  default = true
}

variable "admin_group_name" {
  description = "Entra group that administers SQL (humans via PIM, not individuals)."
  type        = string
}

variable "admin_group_object_id" {
  type = string
}

variable "pe_subnet_id" {
  type = string
}

variable "vnet_id" {
  type = string
}

variable "log_analytics_workspace_id" {
  type = string
}

variable "tags" {
  type    = map(string)
  default = {}
}
