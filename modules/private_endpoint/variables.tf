variable "name" {
  type = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "subnet_id" {
  type = string
}

variable "vnet_id" {
  type = string
}

variable "target_resource_id" {
  type = string
}

variable "subresource" {
  description = "e.g. vault, sqlServer"
  type        = string
}

variable "dns_zone_name" {
  description = "e.g. privatelink.vaultcore.azure.net"
  type        = string
}

variable "tags" {
  type    = map(string)
  default = {}
}
