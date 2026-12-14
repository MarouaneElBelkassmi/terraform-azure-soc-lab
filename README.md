# Terraform Azure SOC Lab

[![Terraform](https://img.shields.io/badge/Terraform-%3E%3D%201.5.0-623CE4?logo=terraform&logoColor=white)](https://www.terraform.io/)
[![Azure](https://img.shields.io/badge/Microsoft%20Azure-azurerm%20%3E%204.0-0078D4?logo=microsoftazure&logoColor=white)](https://azure.microsoft.com/)
[![Checkov](https://img.shields.io/badge/Checkov-0%20Failed-00B388)](https://www.checkov.io/)
[![WAF](https://img.shields.io/badge/WAF-ModSecurity%20v3%20%2B%20OWASP%20CRS-critical)](https://owasp.org/www-project-modsecurity-core-rule-set/)
[![SIEM](https://img.shields.io/badge/SIEM-Microsoft%20Sentinel-0078D4)](https://azure.microsoft.com/en-us/products/microsoft-sentinel)

Modular **Infrastructure as Code** deployment of a segmented network and a small **Security Operations Center (SOC) lab** on **Microsoft Azure**. It combines a ModSecurity web application firewall, network segmentation with NSGs, and Microsoft Sentinel detection, all declared in Terraform and statically scanned with **Checkov**.

> ⚠️ **Lab use only.** This project deploys deliberately exposed resources (public IPs, a WAF to attack). It is meant for learning and attack simulation, not for production.

---

## 📋 Project overview

This repository is the cloud deployment phase of an end-to-end network security project (*Conception, sécurisation et automatisation d'une infrastructure réseau d'entreprise : de la simulation GNS3 au déploiement sur Microsoft Azure avec Terraform*).

Instead of clicking through the Azure Portal, the whole environment is code:

- a Resource Group, a Virtual Network and three subnets
- Network Security Groups, including a restrictive one on the web tier
- three Ubuntu VMs: a WAF reverse proxy, a web server and a client
- Log Analytics, Microsoft Sentinel, the Azure Monitor Agent and a scheduled detection rule

---

## 🏗️ Architecture

Everything is deployed in the `stage-lab-iac` resource group (default region `swedencentral`), inside the virtual network `vnet-spoke-iac` (`10.10.0.0/16`).

| Subnet | CIDR | Contents | NSG |
|--------|------|----------|-----|
| `snet-dmz` | `10.10.1.0/24` | `vm-waf` (`10.10.1.4`, public IP) | `nsg-snet-dmz-iac` |
| `snet-lan1` | `10.10.2.0/24` | `vm-client` (dynamic private IP, public IP) | `nsg-snet-lan1-iac` |
| `snet-lan2` | `10.10.3.0/24` | `vm-webserver` (`10.10.3.4`, no public IP) | `nsg-snet-lan2-iac` |

```text
                       ┌───────────────────────────────────────────────┐
                       │        Azure VNet: vnet-spoke-iac             │
                       │              (10.10.0.0/16)                   │
                       │                                               │
 Internet ── HTTP ─────┼─► [ snet-dmz ]                                │
                       │    └─ vm-waf (10.10.1.4)                      │
                       │       Nginx + ModSecurity v3 + OWASP CRS      │
                       │              │                                │
                       │              │ proxy_pass :80                 │
                       │              ▼                                │
                       │      [ snet-lan2 ]        [ snet-lan1 ]       │
                       │       └─ vm-webserver      └─ vm-client       │
                       │          (10.10.3.4)          (test client)   │
                       └──────────────┬────────────────────────────────┘
                                      │ Syslog (Azure Monitor Agent + DCR)
                                      ▼
                       ┌───────────────────────────────────────────────┐
                       │   Log Analytics Workspace + Microsoft Sentinel│
                       │   • ModSecurity WAF Attack Attempt (KQL rule) │
                       └───────────────────────────────────────────────┘
```

### How it works

- **WAF reverse proxy**: `vm-waf` is configured at first boot by a `cloud-init` script. It installs Nginx with the ModSecurity v3 connector, sets `SecRuleEngine On`, loads **OWASP Core Rule Set v3.3.4** and proxies all traffic to `vm-webserver` (`10.10.3.4:80`). Malicious requests are blocked with `HTTP 403`.
- **Protected web tier**: `vm-webserver` has no public IP and runs Apache2. `nsg-snet-lan2-iac` allows `TCP/80` only from the WAF (`10.10.1.4`), explicitly denies HTTP from any other source, and limits SSH to one source address.
- **Log pipeline**: the Nginx error log (where ModSecurity writes its alerts) is forwarded by `rsyslog` to facility `local0`. A **Data Collection Rule** collects the `auth`, `authpriv`, `local0` and `syslog` facilities from `vm-waf` through the **Azure Monitor Agent** into the Log Analytics workspace.
- **Detection**: a scheduled **Sentinel analytics rule** raises a High-severity alert when WAF attack events appear.

---

## 📁 Repository structure

```text
terraform-azure-soc-lab/
├── main.tf                  # Root module: wires network, compute and monitoring together
├── providers.tf             # Terraform >= 1.5.0 and azurerm > 4.0
├── variables.tf             # Region, resource group, admin user, SSH key path
├── outputs.tf               # Resource group name and Log Analytics workspace ID
├── .gitignore               # Excludes state files, SSH keys, tfvars and local files
├── README.md
└── modules/
    ├── network/             # Resource group, VNet, 3 subnets, 3 NSGs and associations
    ├── compute/             # 3 Ubuntu 22.04 VMs, NICs, public IPs, WAF cloud-init
    └── monitoring/          # Log Analytics, Sentinel, DCR, AMA extensions, alert rule
```

Each module contains `main.tf`, `variables.tf` and `outputs.tf`.

### Resources deployed

| Module | Main resources |
|--------|----------------|
| `network` | `azurerm_resource_group`, `azurerm_virtual_network`, 3 × `azurerm_subnet`, 3 × `azurerm_network_security_group` and subnet associations |
| `compute` | 3 × `azurerm_linux_virtual_machine` (Ubuntu 22.04 LTS, `Standard_B2ts_v2`, SSH-key only), 3 NICs, 2 Standard static public IPs (client and WAF), `cloudinit_config` for the WAF |
| `monitoring` | Log Analytics workspace (`PerGB2018`, 30 days), Sentinel solution and onboarding, Data Collection Rule, Azure Monitor Agent on all 3 VMs, DCR association with `vm-waf`, scheduled alert rule |

---

## ⚙️ Configuration

Variables in `variables.tf`:

| Variable | Default | Description |
|----------|---------|-------------|
| `resource_group_name` | `stage-lab-iac` | Resource group created for the lab |
| `workload_location` | `swedencentral` | Region for network, compute and monitoring resources |
| `siem_location` | `germanywestcentral` | Declared, but not used by the current code (see notes below) |
| `admin_username` | `azureuser` | Admin user on all VMs |
| `ssh_public_key_path` | `~/.ssh/id_rsa.pub` | Public key installed on all VMs (password login is disabled) |

Override defaults with a `terraform.tfvars` file (already git-ignored) or `-var` flags.

**Outputs:** `resource_group_name`, `log_analytics_workspace_id`.

---

## 🛡️ Shift-left security validation (Checkov)

The code is scanned before deployment:

```bash
pip install checkov
checkov -d . --framework terraform
```

Result: **0 failed checks**. The number of passed checks depends on the Checkov version (module resources are expanded), so it is not pinned here.

Five checks are skipped with an inline `#checkov:skip` and a justification:

| Resource | Check | Reason |
|----------|-------|--------|
| `nic_client`, `nic_waf` | `CKV_AZURE_119` | Public IP needed for testing and for ingesting external web traffic |
| `vm_client`, `vm_waf`, `vm_webserver` | `CKV_AZURE_50` | VM extensions are required for the Azure Monitor Agent |

---

## 🚀 Prerequisites

- **Terraform** `>= 1.5.0`
- **Azure CLI** (`az`) logged in to a subscription where you can create resources and enable Sentinel
- An **SSH key pair** (default public key path `~/.ssh/id_rsa.pub`)
- **Checkov** (optional)

---

## ⚡ Deployment

```bash
git clone https://github.com/MarouaneElBelkassmi/terraform-azure-soc-lab.git
cd terraform-azure-soc-lab

az login
terraform init
terraform validate
terraform plan
terraform apply
```

Allow 2 to 3 minutes after `apply` for `cloud-init` on `vm-waf` to finish installing Nginx, ModSecurity and the Core Rule Set before testing.

Get the WAF public IP (it is not a Terraform output):

```bash
az network public-ip show -g stage-lab-iac -n pip-vm-waf --query ipAddress -o tsv
```

Clean up when finished, to avoid charges:

```bash
terraform destroy
```

> 💰 The lab creates three VMs, two Standard public IPs, a Log Analytics workspace and Microsoft Sentinel, all of which are billed while they exist.

---

## 🧪 Validation scenario: WAF SQL injection

```bash
# Normal request: proxied to the web server (Apache default page)
curl -i http://<WAF_PUBLIC_IP>/

# SQL injection attempt: blocked by ModSecurity + OWASP CRS
curl -i -G "http://<WAF_PUBLIC_IP>/" --data-urlencode "id=1' OR '1'='1'"
```

The second request should return `403 Forbidden`. ModSecurity logs the event to the Nginx error log, `rsyslog` forwards it to `local0`, and the Azure Monitor Agent ships it to Log Analytics. Within a few minutes Sentinel raises **ModSecurity WAF Attack Attempt Detected** (High, MITRE ATT&CK *Initial Access*).

Check the raw events in Log Analytics:

```kusto
Syslog
| where Computer contains "vm-waf"
| where Facility == "local0" or SyslogMessage contains "ModSecurity"
| order by TimeGenerated desc
```

### Sentinel analytics rule

| Property | Value |
|----------|-------|
| Name | ModSecurity WAF Attack Attempt Detected |
| Severity | High |
| Tactic | Initial Access |
| Schedule | Every 5 minutes, looking back 5 minutes |
| Trigger | More than 0 matching events on `vm-waf` |

---

## 📝 Notes and limitations

- **No inbound rules on the DMZ and LAN1 NSGs.** `nsg-snet-dmz-iac` and `nsg-snet-lan1-iac` are created empty, so Azure's default rules apply and inbound traffic from the Internet is denied. To reach `vm-waf` over HTTP (and SSH), add inbound allow rules to the DMZ NSG, ideally restricted to your own IP.
- **SSH source address.** The `Allow-SSH` rule on `nsg-snet-lan2-iac` is limited to a hard-coded IP in `modules/network/main.tf`. Replace it with your own public IP before deploying.
- **Log collection scope.** The Azure Monitor Agent is installed on all three VMs, but the Data Collection Rule is associated only with `vm-waf`, so only the WAF host sends Syslog to Sentinel.
- **Only one detection rule** is defined (WAF attacks).
- **Region.** The monitoring module uses the same region as the network module (`workload_location`); the `siem_location` variable is currently unused.
- The `.gitignore` excludes `*.json`, `*.txt` and `.terraform.lock.hcl`. Committing the lock file is recommended for reproducible provider versions.

---

## 🗺️ Possible improvements

- Add Terraform outputs for the WAF public IP and private IPs
- Add DMZ NSG rules (HTTP from anywhere, SSH from an admin IP) and an SSH jump-host flow through `vm-waf`
- Associate the DCR with all VMs and add an SSH brute-force detection rule (failed `auth` events)
- Remote state in an Azure Storage account
- CI pipeline running `terraform validate` and Checkov on every push

---

## 👤 Author

**Marouane EL BELKASSMI**
Engineering student in *Cybersécurité et Confiance Numérique*, ENSET Mohammedia (Université Hassan II de Casablanca)
