variable "subscription_id" {
  description = "Platform (connectivity + shared services) subscription."
  type        = string
}

variable "location" {
  type    = string
  default = "northeurope"
}

variable "dr_location" {
  type    = string
  default = "westeurope"
}

variable "hub_address_space" {
  type    = string
  default = "10.0.0.0/22"
}

variable "spoke_address_spaces" {
  description = "One /16 per environment. Must not overlap the hub or UBsend's existing datacentre."
  type        = map(string)
  default = {
    test = "10.20.0.0/16"
    prod = "10.30.0.0/16"
  }
}

variable "acr_name" {
  description = "Globally unique registry name, letters/digits only."
  type        = string
}

variable "sftp_allowed_source_ips" {
  description = "Partner IPs allowed to reach SFTP. '*' only until the partner list is known."
  type        = list(string)
  default     = ["*"]
}

variable "enable_vpn_gateway" {
  type    = bool
  default = true
}

variable "principal_ids" {
  description = "Output `principal_ids` of the bootstrap stack."
  type = object({
    build     = string
    terraform = map(string)
    deploy    = map(string)
    plan      = string
  })
}
