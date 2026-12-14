module "network" {
  source              = "./modules/network"
  resource_group_name = var.resource_group_name
  location            = var.workload_location
}

module "compute" {
  source              = "./modules/compute"
  resource_group_name = module.network.resource_group_name
  location            = module.network.location
  snet_dmz_id         = module.network.snet_dmz_id
  snet_lan1_id        = module.network.snet_lan1_id
  snet_lan2_id        = module.network.snet_lan2_id
  admin_username      = var.admin_username
  ssh_public_key_path = var.ssh_public_key_path
}

module "monitoring" {
  source              = "./modules/monitoring"
  resource_group_name = module.network.resource_group_name
  location            = module.network.location # Inherits swedencentral to prevent cross-region mismatch
  vm_client_id        = module.compute.vm_client_id
  vm_waf_id           = module.compute.vm_waf_id
  vm_web_id           = module.compute.vm_web_id
}
