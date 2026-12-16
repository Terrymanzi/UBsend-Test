output "environment" {
  description = "Values needed to render k8s/overlays and for operators."
  value = {
    resource_group_name          = module.environment.resource_group_name
    aks_name                     = module.environment.aks_name
    key_vault_name               = module.environment.key_vault_name
    sql_server_fqdn              = module.environment.sql_server_fqdn
    ingress_ilb_ip               = module.environment.ingress_ilb_ip
    sftp_ilb_ip                  = module.environment.sftp_ilb_ip
    web_public_ip                = module.environment.web_public_ip
    workload_identity_client_ids = module.environment.workload_identity_client_ids
  }
}
