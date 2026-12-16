output "vnet_id" {
  value = azurerm_virtual_network.hub.id
}

output "vnet_name" {
  value = azurerm_virtual_network.hub.name
}

output "firewall_private_ip" {
  value = azurerm_firewall.this.ip_configuration[0].private_ip_address
}

output "firewall_public_ip" {
  description = "Public IP that partners connect to for SFTP. Give this to UBsend's DNS owner."
  value       = azurerm_public_ip.firewall.ip_address
}

output "has_vpn_gateway" {
  value = var.enable_vpn_gateway
}
