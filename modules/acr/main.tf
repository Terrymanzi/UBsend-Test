# ONE shared registry. The image is built once and the *same digest* is deployed to
# test and then prod (promotion = "deploy the same bytes", not "rebuild").
# Premium is required for zone redundancy and geo-replication.

resource "azurerm_container_registry" "this" {
  name                          = var.name
  resource_group_name           = var.resource_group_name
  location                      = var.location
  sku                           = "Premium"
  admin_enabled                 = false # no shared registry password exists
  anonymous_pull_enabled        = false
  zone_redundancy_enabled       = true
  public_network_access_enabled = true # TODO hardening: private endpoint + self-hosted runners (see docs/ASSESSMENT.md)
  tags                          = var.tags

  dynamic "georeplications" {
    for_each = var.replica_locations
    content {
      location                = georeplications.value
      zone_redundancy_enabled = true
    }
  }

  retention_policy_in_days = 30 # untagged manifests are purged after 30 days
}
