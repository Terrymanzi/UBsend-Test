# Private, zone-redundant AKS cluster with Entra ID RBAC, workload identity and
# forced egress through the hub firewall. Stateless: all state lives in SQL / Files.

data "azurerm_client_config" "current" {}

resource "azurerm_user_assigned_identity" "cluster" {
  name                = "id-aks-${var.name}"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

# With user-defined routing AKS must be allowed to manage the subnet + route table.
resource "azurerm_role_assignment" "cluster_network" {
  for_each             = { subnet = var.subnet_id, route_table = var.route_table_id }
  scope                = each.value
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.cluster.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_kubernetes_cluster" "this" {
  name                = "aks-${var.name}"
  location            = var.location
  resource_group_name = var.resource_group_name
  dns_prefix          = "ubsend-${var.name}"
  kubernetes_version  = var.kubernetes_version
  sku_tier            = "Standard" # financially-backed API server SLA

  private_cluster_enabled = true # API server has no public endpoint
  # "System" = AKS-managed private DNS zone. Admin/pipeline access uses
  # `az aks command invoke`, so no network path to the API server is needed.
  private_dns_zone_id = "System"

  local_account_disabled            = true # no static admin kubeconfig; Entra ID only
  role_based_access_control_enabled = true
  oidc_issuer_enabled               = true
  workload_identity_enabled         = true
  azure_policy_enabled              = true

  automatic_upgrade_channel = "patch"
  node_os_upgrade_channel   = "NodeImage"

  maintenance_window_auto_upgrade {
    frequency   = "Weekly"
    interval    = 1
    duration    = 4
    day_of_week = "Sunday"
    start_time  = "01:00"
    utc_offset  = "+00:00"
  }

  maintenance_window_node_os {
    frequency   = "Weekly"
    interval    = 1
    duration    = 4
    day_of_week = "Sunday"
    start_time  = "01:00"
    utc_offset  = "+00:00"
  }

  default_node_pool {
    name                         = "system"
    vm_size                      = var.system_vm_size
    vnet_subnet_id               = var.subnet_id
    zones                        = ["1", "2", "3"]
    auto_scaling_enabled         = true
    min_count                    = 3 # one per zone
    max_count                    = 5
    only_critical_addons_enabled = true # app pods can never starve the control-plane add-ons
    temporary_name_for_rotation  = "systemtmp"

    upgrade_settings {
      max_surge = "33%"
    }
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.cluster.id]
  }

  azure_active_directory_role_based_access_control {
    tenant_id          = data.azurerm_client_config.current.tenant_id
    azure_rbac_enabled = true # Kubernetes authorisation through Azure role assignments
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay" # pods don't consume VNet IPs -> room to scale 5x
    network_data_plane  = "cilium"
    network_policy      = "cilium"
    pod_cidr            = "192.168.0.0/16"
    service_cidr        = "172.16.0.0/16"
    dns_service_ip      = "172.16.0.10"
    outbound_type       = "userDefinedRouting" # egress via the hub firewall
    load_balancer_sku   = "standard"
  }

  key_vault_secrets_provider {
    secret_rotation_enabled  = true
    secret_rotation_interval = "2m"
  }

  # Managed NGINX ingress (internal load balancer is configured in k8s/ manifests).
  web_app_routing {
    dns_zone_ids             = []
    default_nginx_controller = "None" # the default controller is PUBLIC and would bypass the WAF
  }

  oms_agent {
    log_analytics_workspace_id      = var.log_analytics_workspace_id
    msi_auth_for_monitoring_enabled = true
  }

  monitor_metrics {} # managed Prometheus scraping

  tags = var.tags

  depends_on = [azurerm_role_assignment.cluster_network]

  lifecycle {
    ignore_changes = [default_node_pool[0].node_count] # owned by the autoscaler
  }
}

# Worker pool for the application. Separate from "system" so it can scale 5x
# for November/December and be upgraded independently.
resource "azurerm_kubernetes_cluster_node_pool" "apps" {
  name                  = "apps"
  kubernetes_cluster_id = azurerm_kubernetes_cluster.this.id
  vm_size               = var.apps_vm_size
  vnet_subnet_id        = var.subnet_id
  zones                 = ["1", "2", "3"]
  auto_scaling_enabled  = true
  min_count             = var.apps_min_count
  max_count             = var.apps_max_count
  mode                  = "User"
  node_labels           = { workload = "apps" }
  tags                  = var.tags

  upgrade_settings {
    max_surge = "33%"
  }

  lifecycle {
    ignore_changes = [node_count]
  }
}

# Nodes pull images from the shared registry with their kubelet identity.
resource "azurerm_role_assignment" "acr_pull" {
  scope                            = var.acr_id
  role_definition_name             = "AcrPull"
  principal_id                     = azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

# The pipeline's deploy identity: may only deploy into the web namespace.
resource "azurerm_role_assignment" "deploy_cluster_user" {
  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service Cluster User Role"
  principal_id         = var.deploy_principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "deploy_run_command" {
  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service Contributor Role" # needed for `az aks command invoke`
  principal_id         = var.deploy_principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "deploy_namespace_writer" {
  for_each             = toset(var.deploy_namespaces)
  scope                = "${azurerm_kubernetes_cluster.this.id}/namespaces/${each.key}"
  role_definition_name = "Azure Kubernetes Service RBAC Writer"
  principal_id         = var.deploy_principal_id
  principal_type       = "ServicePrincipal"
}

# The INFRA pipeline (not the app pipeline) applies cluster-scoped objects in k8s/cluster/.
resource "azurerm_role_assignment" "infra_cluster_admin" {
  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = var.cluster_admin_principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "infra_run_command" {
  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service Contributor Role"
  principal_id         = var.cluster_admin_principal_id
  principal_type       = "ServicePrincipal"
}

# Human operators: read-only by default; break-glass cluster admin is a separate PIM-activated group.
resource "azurerm_role_assignment" "operators_reader" {
  count                = var.operators_group_object_id == null ? 0 : 1
  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service RBAC Reader"
  principal_id         = var.operators_group_object_id
  principal_type       = "Group"
}

resource "azurerm_monitor_diagnostic_setting" "aks" {
  name                       = "to-log-analytics"
  target_resource_id         = azurerm_kubernetes_cluster.this.id
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category_group = "allLogs"
  }
}
