output "id" {
  value = azurerm_application_gateway.this.id
}

output "public_ip" {
  description = "Point the customer-facing DNS record here at go-live."
  value       = azurerm_public_ip.this.ip_address
}
