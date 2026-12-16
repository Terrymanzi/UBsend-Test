variable "env" {
  type = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "hostname" {
  type = string
}

variable "application_insights_id" {
  type = string
}

variable "action_group_id" {
  type = string
}

variable "appgw_id" {
  type = string
}

variable "sql_database_id" {
  type = string
}

variable "aks_id" {
  type = string
}

variable "tags" {
  type    = map(string)
  default = {}
}
