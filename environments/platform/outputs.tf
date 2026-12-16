# Consumed by the test and prod stacks through terraform_remote_state.
output "hub" {
  value = {
    address_space       = var.hub_address_space
    vnet_id             = module.hub.vnet_id
    vnet_name           = module.hub.vnet_name
    resource_group_name = azurerm_resource_group.hub.name
    firewall_private_ip = module.hub.firewall_private_ip
    has_vpn_gateway     = module.hub.has_vpn_gateway
  }
}

output "acr_id" {
  value = module.acr.id
}

output "acr_login_server" {
  description = "Image registry host for the pipeline (GitHub variable ACR_LOGIN_SERVER)."
  value       = module.acr.login_server
}

output "sftp_public_ip" {
  description = "Partners' new SFTP destination IP. The DNS name they already use is repointed here at go-live."
  value       = module.hub.firewall_public_ip
}
