output "vnet_id" {
  value = azurerm_virtual_network.spoke.id
}

output "vnet_name" {
  value = azurerm_virtual_network.spoke.name
}

output "aks_subnet_id" {
  value = azurerm_subnet.aks.id
}

output "aks_subnet_cidr" {
  value = local.subnets.aks
}

output "appgw_subnet_id" {
  value = azurerm_subnet.appgw.id
}

output "pe_subnet_id" {
  value = azurerm_subnet.pe.id
}

output "route_table_id" {
  value = azurerm_route_table.aks.id
}
