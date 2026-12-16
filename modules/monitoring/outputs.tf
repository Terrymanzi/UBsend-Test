output "log_analytics_workspace_id" {
  value = azurerm_log_analytics_workspace.this.id
}

output "application_insights_id" {
  value = azurerm_application_insights.this.id
}

output "application_insights_connection_string" {
  description = "Not a credential (ingestion-only), but still kept out of logs."
  value       = azurerm_application_insights.this.connection_string
  sensitive   = true
}

output "action_group_id" {
  value = azurerm_monitor_action_group.oncall.id
}

output "prometheus_dcr_id" {
  value = azurerm_monitor_data_collection_rule.prometheus.id
}

output "prometheus_workspace_id" {
  value = azurerm_monitor_workspace.prometheus.id
}
