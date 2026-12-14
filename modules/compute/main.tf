# --- 1. cloud-init Script to Automatically Configure vm-waf ---
data "cloudinit_config" "waf_init" {
  gzip          = false
  base64_encode = false

  part {
    content_type = "text/x-shellscript"
    content      = <<-EOF
      #!/bin/bash
      apt update && apt upgrade -y
      apt install nginx libapache2-mod-security2 libnginx-mod-http-modsecurity -y

      cp /etc/modsecurity/modsecurity.conf-recommended /etc/modsecurity/modsecurity.conf
      sed -i 's/SecRuleEngine DetectionOnly/SecRuleEngine On/' /etc/modsecurity/modsecurity.conf
      sed -i 's|/var/log/apache2/modsec_audit.log|/var/log/modsec_audit.log|' /etc/modsecurity/modsecurity.conf
      sed -i 's/^SecRequestBodyInMemoryLimit/#SecRequestBodyInMemoryLimit/' /etc/modsecurity/modsecurity.conf

      wget https://github.com/coreruleset/coreruleset/archive/refs/tags/v3.3.4.tar.gz -O /tmp/crs.tar.gz
      tar -xvf /tmp/crs.tar.gz -C /etc/modsecurity/
      mv /etc/modsecurity/coreruleset-3.3.4 /etc/modsecurity/owasp-crs
      cp /etc/modsecurity/owasp-crs/crs-setup.conf.example /etc/modsecurity/owasp-crs/crs-setup.conf

      bash -c 'cat <<EOT >> /etc/modsecurity/modsecurity.conf
      Include /etc/modsecurity/owasp-crs/crs-setup.conf
      Include /etc/modsecurity/owasp-crs/rules/*.conf
      EOT'

      cat <<EOT > /etc/nginx/sites-available/default
      server {
          listen 80 default_server;
          listen [::]:80 default_server;
          server_name _;

          modsecurity on;
          modsecurity_rules_file /etc/modsecurity/modsecurity.conf;

          location / {
              proxy_pass http://10.10.3.4:80;
              proxy_set_header Host \$host;
              proxy_set_header X-Real-IP \$remote_addr;
              proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
              proxy_set_header X-Forwarded-Proto \$scheme;
          }
      }
      EOT

      cat <<EOT > /etc/rsyslog.d/10-nginx-modsec.conf
      module(load="imfile")
      input(type="imfile"
            File="/var/log/nginx/error.log"
            Tag="modsecurity"
            Severity="error"
            Facility="local0")
      EOT

      usermod -aG adm syslog
      chmod 755 /var/log/nginx
      chmod 644 /var/log/nginx/error.log
      systemctl restart rsyslog
      systemctl restart nginx
    EOF
  }
}

# --- 2. VM-CLIENT ---
resource "azurerm_public_ip" "pip_client" {
  name                = "pip-vm-client"
  location            = var.location
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_network_interface" "nic_client" {
  #checkov:skip=CKV_AZURE_119: "Public IP required on client NIC for testing and orchestration"
  name                = "nic-vm-client"
  location            = var.location
  resource_group_name = var.resource_group_name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = var.snet_lan1_id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.pip_client.id
  }
}

resource "azurerm_linux_virtual_machine" "vm_client" {
  #checkov:skip=CKV_AZURE_50: "VM Extensions allowed for Azure Monitor Agent telemetry collection"
  name                  = "vm-client"
  resource_group_name   = var.resource_group_name
  location              = var.location
  size                  = "Standard_B2ts_v2"
  admin_username        = var.admin_username
  network_interface_ids = [azurerm_network_interface.nic_client.id]

  admin_ssh_key {
    username   = var.admin_username
    public_key = file(var.ssh_public_key_path)
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts-gen2"
    version   = "latest"
  }
}

# --- 3. VM-WAF ---
resource "azurerm_public_ip" "pip_waf" {
  name                = "pip-vm-waf"
  location            = var.location
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_network_interface" "nic_waf" {
  #checkov:skip=CKV_AZURE_119: "Public IP required on WAF NIC to ingest external web traffic"
  name                = "nic-vm-waf"
  location            = var.location
  resource_group_name = var.resource_group_name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = var.snet_dmz_id
    private_ip_address_allocation = "Static"
    private_ip_address            = "10.10.1.4"
    public_ip_address_id          = azurerm_public_ip.pip_waf.id
  }
}

resource "azurerm_linux_virtual_machine" "vm_waf" {
  #checkov:skip=CKV_AZURE_50: "VM Extensions allowed for Azure Monitor Agent telemetry collection"
  name                  = "vm-waf"
  resource_group_name   = var.resource_group_name
  location              = var.location
  size                  = "Standard_B2ts_v2"
  admin_username        = var.admin_username
  custom_data           = base64encode(data.cloudinit_config.waf_init.rendered)
  network_interface_ids = [azurerm_network_interface.nic_waf.id]

  admin_ssh_key {
    username   = var.admin_username
    public_key = file(var.ssh_public_key_path)
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts-gen2"
    version   = "latest"
  }
}

# --- 4. VM-WEBSERVER ---
resource "azurerm_network_interface" "nic_web" {
  name                = "nic-vm-webserver"
  location            = var.location
  resource_group_name = var.resource_group_name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = var.snet_lan2_id
    private_ip_address_allocation = "Static"
    private_ip_address            = "10.10.3.4"
  }
}

resource "azurerm_linux_virtual_machine" "vm_webserver" {
  #checkov:skip=CKV_AZURE_50: "VM Extensions allowed for Azure Monitor Agent telemetry collection"
  name                  = "vm-webserver"
  resource_group_name   = var.resource_group_name
  location              = var.location
  size                  = "Standard_B2ts_v2"
  admin_username        = var.admin_username
  custom_data           = base64encode("#!/bin/bash\napt update && apt install apache2 -y\nsystemctl enable apache2")
  network_interface_ids = [azurerm_network_interface.nic_web.id]

  admin_ssh_key {
    username   = var.admin_username
    public_key = file(var.ssh_public_key_path)
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts-gen2"
    version   = "latest"
  }
}
