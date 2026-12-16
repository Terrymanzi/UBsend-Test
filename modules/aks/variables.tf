variable "name" {
  type = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "kubernetes_version" {
  description = "Minor version, e.g. 1.31. Patch versions are upgraded automatically."
  type        = string
}

variable "subnet_id" {
  type = string
}

variable "route_table_id" {
  type = string
}

variable "acr_id" {
  type = string
}

variable "log_analytics_workspace_id" {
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
  description = "Baseline nodes (a multiple of 3 for even zone spread)."
  type        = number
}

variable "apps_max_count" {
  description = "Ceiling the cluster autoscaler may reach. Sized for 5x peak traffic."
  type        = number
}

variable "deploy_principal_id" {
  description = "Object ID of the GitHub deploy identity for this environment."
  type        = string
}

variable "cluster_admin_principal_id" {
  description = "Infrastructure pipeline identity: applies cluster-scoped objects (namespaces, storage class, ingress controller)."
  type        = string
}

variable "deploy_namespaces" {
  type    = list(string)
  default = ["ubsend-web", "ubsend-sftp"]
}

variable "operators_group_object_id" {
  description = "Entra group of engineers that get read-only access."
  type        = string
  default     = null
}

variable "tags" {
  type    = map(string)
  default = {}
}
