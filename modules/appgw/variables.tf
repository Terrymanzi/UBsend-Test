variable "env" {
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

variable "identity_id" {
  description = "User-assigned identity (with Key Vault Secrets User) used to read the TLS certificate."
  type        = string
}

variable "hostname" {
  description = "Public host name customers use, e.g. app.ubsend.example."
  type        = string
}

variable "backend_ip" {
  description = "Static private IP of the internal ingress load balancer in the AKS subnet."
  type        = string
}

variable "certificate_secret_id" {
  description = "Versionless Key Vault secret id of the TLS certificate (…/secrets/<name>, no version)."
  type        = string
}

variable "waf_mode" {
  description = "Start with Detection in test to tune false positives, Prevention in prod."
  type        = string
  default     = "Prevention"

  validation {
    condition     = contains(["Detection", "Prevention"], var.waf_mode)
    error_message = "waf_mode must be Detection or Prevention."
  }
}

variable "min_capacity" {
  description = "Autoscale floor. Raise before known peaks to avoid scale-up lag."
  type        = number
  default     = 2
}

variable "max_capacity" {
  type    = number
  default = 20
}

variable "rate_limit_per_minute" {
  type    = number
  default = 600
}

variable "log_analytics_workspace_id" {
  type = string
}

variable "tags" {
  type    = map(string)
  default = {}
}
