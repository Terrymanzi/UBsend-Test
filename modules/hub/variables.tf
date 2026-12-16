variable "name_suffix" {
  description = "Naming suffix, e.g. 'ubsend-neu'."
  type        = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "address_space" {
  description = "Hub CIDR, must be a /22 (carved into firewall, bastion and gateway subnets)."
  type        = string

  validation {
    condition     = endswith(var.address_space, "/22")
    error_message = "The hub address space must be a /22."
  }
}

variable "spokes" {
  description = "Spoke networks that are routed through this hub."
  type        = map(object({ address_space = string }))
}

variable "allowed_egress_fqdns" {
  description = "HTTPS destinations nodes/pods may reach (besides the AKS FQDN tag). Keep it short."
  type        = list(string)
  default = [
    "*.azurecr.io",             # our container registry
    "*.data.mcr.microsoft.com", # Microsoft Container Registry layers
    "mcr.microsoft.com",
    "login.microsoftonline.com", # Entra ID tokens (workload identity)
    "management.azure.com",
    "*.vault.azure.net",          # fallback if a Key Vault private endpoint is not used
    "*.ods.opinsights.azure.com", # Container Insights
    "*.oms.opinsights.azure.com",
    "*.monitoring.azure.com",
    "*.ingest.monitor.azure.com", # managed Prometheus
    "*.handler.control.monitor.azure.com",
  ]
}

variable "sftp_ilb_ip" {
  description = "Private IP of the SFTP internal load balancer in the prod spoke. null = no DNAT rule."
  type        = string
  default     = null
}

variable "sftp_allowed_source_ips" {
  description = "Partner source IPs/CIDRs allowed to reach SFTP. Use partner list once known; '*' is a placeholder."
  type        = list(string)
  default     = ["*"]
}

variable "enable_vpn_gateway" {
  description = "VPN gateway to the old datacentre (needed for database migration). 30-45 min to deploy."
  type        = bool
  default     = true
}

variable "enable_bastion" {
  description = "Bastion is only useful with a jump host in the hub; off by default (see docs)."
  type        = bool
  default     = false
}

variable "log_analytics_workspace_id" {
  type    = string
  default = null
}

variable "tags" {
  type    = map(string)
  default = {}
}
