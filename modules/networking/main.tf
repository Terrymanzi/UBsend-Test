resource "azure_virtual_network" "vnet" {
    name = "vnet-aks-${var.environment}"
    location = var.location
    resource_group_name = var.resource_group_name
    address_space = var.vnet_address_space
}

resource "azurerm_subnet" "aks" {
    name = "snet-aks"
    resource_group_name = var.resource_group_name
    virtual_network_name = azurem_virtual_network.vnet.name
    address_prefixes = var.ask_subnet_prefix
}