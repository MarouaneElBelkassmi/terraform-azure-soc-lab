output "resource_group_name" {
  value = module.network.resource_group_name
}

output "log_analytics_workspace_id" {
  value = module.monitoring.workspace_id
}
