# Workload identity: a pod proves who it is with a short-lived Kubernetes
# service-account token that Entra ID exchanges for an Azure token.
# No password, no client secret, nothing to leak or rotate.
#
#   pod --(SA token, audience api://AzureADTokenExchange)--> Entra ID
#       --(trusts ONLY this cluster issuer + this exact namespace/serviceaccount)--> Azure token

resource "azurerm_user_assigned_identity" "this" {
  name                = "id-${var.name}"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_federated_identity_credential" "this" {
  name                = "aks-${var.namespace}-${var.service_account}"
  resource_group_name = var.resource_group_name
  parent_id           = azurerm_user_assigned_identity.this.id
  issuer              = var.oidc_issuer_url
  audience            = ["api://AzureADTokenExchange"]
  subject             = "system:serviceaccount:${var.namespace}:${var.service_account}"
}
