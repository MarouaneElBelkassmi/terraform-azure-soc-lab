# 1. Log Analytics Workspace (Germany West Central)
resource "azurerm_log_analytics_workspace" "law" {
  name                = "law-cyber-lab-sentinel"
  location            = var.location
  resource_group_name = var.resource_group_name
  sku                 = "PerGB2018"
  retention_in_days   = 30
}

# 2. Enable Microsoft Sentinel Solution
resource "azurerm_log_analytics_solution" "sentinel" {
  solution_name         = "SecurityInsights"
  location              = var.location
  resource_group_name   = var.resource_group_name
  workspace_resource_id = azurerm_log_analytics_workspace.law.id
  workspace_name        = azurerm_log_analytics_workspace.law.name

  plan {
    publisher = "Microsoft"
    product   = "OMSGallery/SecurityInsights"
  }

  depends_on = [azurerm_log_analytics_workspace.law]
}

# 2b. Explicit Sentinel Onboarding State (Prevents API Race Condition)
resource "azurerm_sentinel_log_analytics_workspace_onboarding" "sentinel_onboarding" {
  workspace_id = azurerm_log_analytics_workspace.law.id

  depends_on = [azurerm_log_analytics_solution.sentinel]
}

# 3. Data Collection Rule (DCR) for Syslog & WAF Telemetry
resource "azurerm_monitor_data_collection_rule" "dcr_syslog" {
  name                = "dcr-linux-syslog"
  resource_group_name = var.resource_group_name
  location            = var.location

  destinations {
    log_analytics {
      workspace_resource_id = azurerm_log_analytics_workspace.law.id
      name                  = "law-destination"
    }
  }

  data_flow {
    streams      = ["Microsoft-Syslog"]
    destinations = ["law-destination"]
  }

  data_sources {
    syslog {
      name           = "syslog-datasource"
      streams        = ["Microsoft-Syslog"]
      facility_names = ["auth", "authpriv", "local0", "syslog"]
      log_levels     = ["Info", "Warning", "Error", "Critical"]
    }
  }

  depends_on = [
    azurerm_log_analytics_workspace.law
  ]
}

# 4. Azure Monitor Agent (AMA) Extensions for VMs
resource "azurerm_virtual_machine_extension" "ama_client" {
  name                       = "AzureMonitorLinuxAgent"
  virtual_machine_id         = var.vm_client_id
  publisher                  = "Microsoft.Azure.Monitor"
  type                       = "AzureMonitorLinuxAgent"
  type_handler_version       = "1.28"
  auto_upgrade_minor_version = true
}

resource "azurerm_virtual_machine_extension" "ama_waf" {
  name                       = "AzureMonitorLinuxAgent"
  virtual_machine_id         = var.vm_waf_id
  publisher                  = "Microsoft.Azure.Monitor"
  type                       = "AzureMonitorLinuxAgent"
  type_handler_version       = "1.28"
  auto_upgrade_minor_version = true
}

resource "azurerm_virtual_machine_extension" "ama_web" {
  name                       = "AzureMonitorLinuxAgent"
  virtual_machine_id         = var.vm_web_id
  publisher                  = "Microsoft.Azure.Monitor"
  type                       = "AzureMonitorLinuxAgent"
  type_handler_version       = "1.28"
  auto_upgrade_minor_version = true
}

# 5. DCR Association with vm-waf
resource "azurerm_monitor_data_collection_rule_association" "waf_assoc" {
  name                    = "assoc-vm-waf-dcr"
  target_resource_id      = var.vm_waf_id
  data_collection_rule_id = azurerm_monitor_data_collection_rule.dcr_syslog.id

  depends_on = [azurerm_virtual_machine_extension.ama_waf]
}

# 6. Sentinel Scheduled Alert Rule: ModSecurity Attacks
resource "azurerm_sentinel_alert_rule_scheduled" "modsec_attack" {
  # Use a deterministic UUID or hashed string for the resource ID to prevent 409 soft-delete locks
  name                       = uuidv5("dns", "modsec-waf-attack-rule")
  log_analytics_workspace_id = azurerm_log_analytics_workspace.law.id
  display_name               = "ModSecurity WAF Attack Attempt Detected"
  severity                   = "High"

  query = <<-QUERY
    Syslog
    | where Computer contains "vm-waf"
    | where Facility == "local0" or SyslogMessage contains "ModSecurity" or SyslogMessage contains "Access denied"
    | summarize AttackCount = count(), FirstSeen = min(TimeGenerated), LastSeen = max(TimeGenerated) by Computer
    | where AttackCount >= 1
  QUERY

  query_frequency      = "PT5M"
  query_period         = "PT5M"
  trigger_operator     = "GreaterThan"
  trigger_threshold    = 0
  suppression_duration = "PT5M"
  suppression_enabled  = false

  tactics = ["InitialAccess"]

  depends_on = [
    azurerm_sentinel_log_analytics_workspace_onboarding.sentinel_onboarding
  ]
}
