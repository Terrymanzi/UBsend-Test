output "server_id" {
  value = azurerm_mssql_server.primary.id
}

output "server_fqdn" {
  description = "Applications connect to the failover-group listener when DR is on, so a failover needs no config change."
  value       = var.dr_location == null ? azurerm_mssql_server.primary.fully_qualified_domain_name : "${azurerm_mssql_failover_group.this[0].name}.database.windows.net"
}

output "database_id" {
  value = azurerm_mssql_database.this.id
}

output "database_name" {
  value = azurerm_mssql_database.this.name
}
