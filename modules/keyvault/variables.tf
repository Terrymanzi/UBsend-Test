variable "name" {
  description = "Globally unique, 3-24 chars."
  type        = string
}

variable "env" {
  type = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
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

variable "secret_reader_principal_ids" {
  description = "Map of label => principal id that can read secrets. Keys must be known at plan time."
  type        = map(string)
}

variable "secret_officers_group_object_id" {
  type    = string
  default = null
}

variable "tags" {
  type    = map(string)
  default = {}
}
