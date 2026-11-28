terraform {
  required_version = "~> 1.17.0"

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.122"
    }
  }
}

# Endpoint and API token come from the environment (PROXMOX_VE_ENDPOINT and
# PROXMOX_VE_API_TOKEN), so no lab address or credential lives in the code.
provider "proxmox" {
  # The Proxmox API keeps its self-signed certificate on the isolated
  # management network.
  insecure = true
}
