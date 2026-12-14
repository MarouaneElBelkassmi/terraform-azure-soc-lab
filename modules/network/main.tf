

resource "azurerm_resource_group" "rg" {
  name     = var.resource_group_name
  location = var.location
}

# Virtual Network (New Address Space)
resource "azurerm_virtual_network" "vnet" {
  name                = "vnet-spoke-iac"
  address_space       = ["10.10.0.0/16"]
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
}

# Subnets
resource "azurerm_subnet" "snet_dmz" {
  name                 = "snet-dmz"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.10.1.0/24"]
}

resource "azurerm_subnet" "snet_lan1" {
  name                 = "snet-lan1"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.10.2.0/24"]
}

resource "azurerm_subnet" "snet_lan2" {
  name                 = "snet-lan2"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.10.3.0/24"]
}

# NSG for LAN2 Subnet (Zero-Trust)
resource "azurerm_network_security_group" "nsg_lan2" {
  name                = "nsg-snet-lan2-iac"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  # Allow HTTP ONLY from WAF (10.10.1.4)
  security_rule {
    name                       = "Allow-HTTP-From-WAF-Only"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "80"
    source_address_prefix      = "10.10.1.4"
    destination_address_prefix = "10.10.3.4"
  }

  # Block Direct HTTP from all other sources
  security_rule {
    name                       = "Deny-Direct-HTTP"
    priority                   = 200
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "80"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }

  # Allow SSH for management - - Restrict to specific admin source or document suppression
  security_rule {
    name                       = "Allow-SSH"
    priority                   = 300
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = "196.200.180.211"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "lan2_assoc" {
  subnet_id                 = azurerm_subnet.snet_lan2.id
  network_security_group_id = azurerm_network_security_group.nsg_lan2.id
}
# NSG for DMZ Subnet
resource "azurerm_network_security_group" "nsg_dmz" {
  name                = "nsg-snet-dmz-iac"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
}

resource "azurerm_subnet_network_security_group_association" "dmz_assoc" {
  subnet_id                 = azurerm_subnet.snet_dmz.id
  network_security_group_id = azurerm_network_security_group.nsg_dmz.id
}

# NSG for LAN1 Subnet
resource "azurerm_network_security_group" "nsg_lan1" {
  name                = "nsg-snet-lan1-iac"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
}

resource "azurerm_subnet_network_security_group_association" "lan1_assoc" {
  subnet_id                 = azurerm_subnet.snet_lan1.id
  network_security_group_id = azurerm_network_security_group.nsg_lan1.id
}
