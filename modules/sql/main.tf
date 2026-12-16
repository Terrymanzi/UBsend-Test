# Managed relational database. Chosen over PostgreSQL because UBsend's data is
# already SQL Server: same engine & T-SQL means a *migration*, not an application rewrite.
#   - Entra-only authentication  -> there is NO SQL password to store or leak
#   - private endpoint only      -> not reachable from the internet
#   - zone-redundant             -> survives a datacentre (zone) failure, RPO 0
#   - failover group (optional)  -> survives a region failure, RPO ~5 s, in the EU pair region
#   - point-in-time restore 35 d + long-term retention

data "azurerm_client_config" "current" {}

resource "azurerm_mssql_server" "primary" {
  name                          = var.server_name
  resource_group_name           = var.resource_group_name
  location                      = var.location
  version                       = "12.0"
  minimum_tls_version           = "1.2"
  public_network_access_enabled = false
  tags                          = var.tags

  azuread_administrator {
    login_username              = var.admin_group_name
    object_id                   = var.admin_group_object_id
    tenant_id                   = data.azurerm_client_config.current.tenant_id
    azuread_authentication_only = true
  }

  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_mssql_database" "this" {
  name                 = var.database_name
  server_id            = azurerm_mssql_server.primary.id
  sku_name             = var.sku_name
  max_size_gb          = var.max_size_gb
  zone_redundant       = var.zone_redundant
  storage_account_type = var.zone_redundant ? "GeoZone" : "Geo"
  collation            = "SQL_Latin1_General_CP1_CI_AS"
  tags                 = var.tags

  short_term_retention_policy {
    retention_days           = 35 # point-in-time restore window
    backup_interval_in_hours = 12 # differential cadence; log backups run every ~5-10 min regardless
  }

  long_term_retention_policy {
    weekly_retention  = "P4W"
    monthly_retention = "P12M"
    yearly_retention  = "P5Y"
    week_of_year      = 1
  }

  lifecycle {
    prevent_destroy = true # an accidental `terraform destroy` must not delete 400 GB of customer data
  }
}

module "private_endpoint" {
  source              = "../private_endpoint"
  name                = "sql-${var.env}"
  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = var.pe_subnet_id
  vnet_id             = var.vnet_id
  target_resource_id  = azurerm_mssql_server.primary.id
  subresource         = "sqlServer"
  dns_zone_name       = "privatelink.database.windows.net"
  tags                = var.tags
}

# ------------------------------------------------------- regional disaster recovery
resource "azurerm_mssql_server" "secondary" {
  count                         = var.dr_location == null ? 0 : 1
  name                          = "${var.server_name}-dr"
  resource_group_name           = var.resource_group_name
  location                      = var.dr_location
  version                       = "12.0"
  minimum_tls_version           = "1.2"
  public_network_access_enabled = false
  tags                          = var.tags

  azuread_administrator {
    login_username              = var.admin_group_name
    object_id                   = var.admin_group_object_id
    tenant_id                   = data.azurerm_client_config.current.tenant_id
    azuread_authentication_only = true
  }

  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_mssql_failover_group" "this" {
  count     = var.dr_location == null ? 0 : 1
  name      = "fog-${var.server_name}"
  server_id = azurerm_mssql_server.primary.id
  databases = [azurerm_mssql_database.this.id]
  tags      = var.tags

  partner_server {
    id = azurerm_mssql_server.secondary[0].id
  }

  read_write_endpoint_failover_policy {
    mode          = "Automatic"
    grace_minutes = 60 # RTO budget is 2 h; avoid failing over on a short blip
  }
}

resource "azurerm_monitor_diagnostic_setting" "db" {
  name                       = "to-log-analytics"
  target_resource_id         = azurerm_mssql_database.this.id
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category_group = "allLogs"
  }
}
