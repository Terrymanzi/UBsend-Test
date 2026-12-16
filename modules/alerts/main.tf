# Alerts that page a human BEFORE customers notice. Symptom-based (is the
# service healthy?) first, then cause-based (is something about to break?).

# 1. Synthetic check from outside Azure: the "customer's view" of the site.
resource "azurerm_application_insights_standard_web_test" "ready" {
  name                    = "webtest-ready-${var.env}"
  location                = var.location
  resource_group_name     = var.resource_group_name
  application_insights_id = var.application_insights_id
  geo_locations           = ["emea-nl-ams-azr", "emea-gb-db3-azr", "emea-fr-pra-edge"]
  frequency               = 300
  timeout                 = 30
  enabled                 = true
  tags                    = merge(var.tags, { "hidden-link:${var.application_insights_id}" = "Resource" })

  request {
    url = "https://${var.hostname}/healthz/ready"
  }

  validation_rules {
    expected_status_code = 200
  }
}

resource "azurerm_monitor_metric_alert" "site_down" {
  name                = "alert-${var.env}-site-down"
  resource_group_name = var.resource_group_name
  scopes              = [var.application_insights_id, azurerm_application_insights_standard_web_test.ready.id]
  description         = "The website fails its health check from outside Azure. Customers are affected."
  severity            = 0
  frequency           = "PT1M"
  window_size         = "PT5M"
  tags                = var.tags

  application_insights_web_test_location_availability_criteria {
    web_test_id           = azurerm_application_insights_standard_web_test.ready.id
    component_id          = var.application_insights_id
    failed_location_count = 2
  }

  action {
    action_group_id = var.action_group_id
  }
}

# 2. Web entry: backends unhealthy / 5xx.
resource "azurerm_monitor_metric_alert" "appgw_unhealthy" {
  name                = "alert-${var.env}-appgw-unhealthy-backends"
  resource_group_name = var.resource_group_name
  scopes              = [var.appgw_id]
  description         = "Application Gateway reports unhealthy AKS backends."
  severity            = 1
  frequency           = "PT1M"
  window_size         = "PT5M"
  tags                = var.tags

  criteria {
    metric_namespace = "Microsoft.Network/applicationGateways"
    metric_name      = "UnhealthyHostCount"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 0
  }

  action {
    action_group_id = var.action_group_id
  }
}

# 3. Database: saturation and capacity (before they cause an outage).
resource "azurerm_monitor_metric_alert" "sql_cpu" {
  name                = "alert-${var.env}-sql-cpu"
  resource_group_name = var.resource_group_name
  scopes              = [var.sql_database_id]
  description         = "Sustained database CPU above 80%. Scale up before the peak season."
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = var.tags

  criteria {
    metric_namespace = "Microsoft.Sql/servers/databases"
    metric_name      = "cpu_percent"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 80
  }

  action {
    action_group_id = var.action_group_id
  }
}

resource "azurerm_monitor_metric_alert" "sql_storage" {
  name                = "alert-${var.env}-sql-storage"
  resource_group_name = var.resource_group_name
  scopes              = [var.sql_database_id]
  description         = "Database is above 85% of its maximum size."
  severity            = 2
  frequency           = "PT15M"
  window_size         = "PT1H"
  tags                = var.tags

  criteria {
    metric_namespace = "Microsoft.Sql/servers/databases"
    metric_name      = "storage_percent"
    aggregation      = "Maximum"
    operator         = "GreaterThan"
    threshold        = 85
  }

  action {
    action_group_id = var.action_group_id
  }
}

# 4. Cluster: nodes not ready / autoscaler at its ceiling.
resource "azurerm_monitor_metric_alert" "aks_not_ready" {
  name                = "alert-${var.env}-aks-nodes-not-ready"
  resource_group_name = var.resource_group_name
  scopes              = [var.aks_id]
  description         = "One or more AKS nodes are NotReady."
  severity            = 1
  frequency           = "PT1M"
  window_size         = "PT5M"
  tags                = var.tags

  criteria {
    metric_namespace = "Insights.Container/nodes"
    metric_name      = "nodesCount"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 0

    dimension {
      name     = "status"
      operator = "Include"
      values   = ["NotReady"]
    }
  }

  action {
    action_group_id = var.action_group_id
  }
}
