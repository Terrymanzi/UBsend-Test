variable "name" {
  description = "Environment name: test | prod."
  type        = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "address_space" {
  description = "Spoke CIDR, must be a /16. Must not overlap the hub, the other spoke or the old datacentre."
  type        = string

  validation {
    condition     = endswith(var.address_space, "/16")
    error_message = "The spoke address space must be a /16."
  }
}

variable "hub_address_space" {
  type = string
}

variable "hub_vnet_id" {
  type = string
}

variable "hub_vnet_name" {
  type = string
}

variable "hub_resource_group_name" {
  type = string
}

variable "hub_firewall_private_ip" {
  type = string
}

variable "hub_has_vpn_gateway" {
  type    = bool
  default = false
}

variable "tags" {
  type    = map(string)
  default = {}
}
