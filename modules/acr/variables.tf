variable "name" {
  description = "Globally unique registry name (letters and digits only)."
  type        = string
}

variable "resource_group_name" {
  type = string
}

variable "location" {
  type = string
}

variable "replica_locations" {
  description = "Extra EU regions to replicate images to (the DR region)."
  type        = list(string)
  default     = ["westeurope"]
}

variable "tags" {
  type    = map(string)
  default = {}
}
