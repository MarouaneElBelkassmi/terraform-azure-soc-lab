variable "resource_group_name" {
  description = "Resource group for the new IaC security lab"
  type        = string
  default     = "stage-lab-iac" # Separate RG from stage-lab
}

variable "workload_location" {
  description = "Region for compute and network infrastructure"
  type        = string
  default     = "swedencentral"
}

variable "siem_location" {
  description = "Region for Sentinel and Log Analytics"
  type        = string
  default     = "germanywestcentral"
}

variable "admin_username" {
  description = "Admin username for all Linux VMs"
  type        = string
  default     = "azureuser"
}

variable "ssh_public_key_path" {
  description = "Path to SSH public key for VM authentication"
  type        = string
  default     = "~/.ssh/id_rsa.pub"
}
