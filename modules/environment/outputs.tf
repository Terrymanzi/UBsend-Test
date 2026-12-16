output "resource_group_name" {
  value = azurerm_resource_group.this.name
}

output "aks_name" {
  value = module.aks.name
}

output "key_vault_name" {
  value = module.keyvault.name
}

output "sql_server_fqdn" {
  value = module.sql.server_fqdn
}

output "ingress_ilb_ip" {
  description = "Put in the NginxIngressController manifest (k8s/overlays/<env>)."
  value       = local.ingress_ilb_ip
}

output "sftp_ilb_ip" {
  description = "Put in the SFTP Service manifest; the hub firewall DNATs to it (prod only)."
  value       = local.sftp_ilb_ip
}

output "web_public_ip" {
  value = var.web_entry_enabled ? module.appgw[0].public_ip : null
}

output "workload_identity_client_ids" {
  description = "Client IDs for the ServiceAccount annotations in k8s/overlays/<env>. Not secrets."
  value = {
    web   = module.identity_web.client_id
    sftp  = module.identity_sftp.client_id
    batch = module.identity_batch.client_id
  }
}

output "log_analytics_workspace_id" {
  value = module.monitoring.log_analytics_workspace_id
}
