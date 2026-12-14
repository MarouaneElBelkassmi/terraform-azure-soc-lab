output "resource_group_name" { value = azurerm_resource_group.rg.name }
output "location" { value = azurerm_resource_group.rg.location }
output "snet_dmz_id" { value = azurerm_subnet.snet_dmz.id }
output "snet_lan1_id" { value = azurerm_subnet.snet_lan1.id }
output "snet_lan2_id" { value = azurerm_subnet.snet_lan2.id }
