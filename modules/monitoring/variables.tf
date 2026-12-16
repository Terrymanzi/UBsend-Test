variable "env" {
  type = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "retention_days" {
  type    = number
  default = 90
}

variable "alert_emails" {
  type = list(string)
}

variable "tags" {
  type    = map(string)
  default = {}
}
