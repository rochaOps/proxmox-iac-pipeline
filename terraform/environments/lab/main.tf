locals {
  # Kubernetes uses stable addresses outside the example DHCP pool (.100-.200).
  # Removing an entry destroys that VM; review the plan before merging.
  vms = {
    "k8s-control-01" = {
      cores       = 2
      memory      = 8192
      disk_size   = 30
      cpu_type    = "x86-64-v2-AES"
      host_number = 20
    }
    "k8s-worker-01" = {
      cores       = 2
      memory      = 6144
      disk_size   = 30
      cpu_type    = "x86-64-v2-AES"
      host_number = 21
    }
    "k8s-worker-02" = {
      cores       = 2
      memory      = 6144
      disk_size   = 30
      cpu_type    = "x86-64-v2-AES"
      host_number = 22
    }
    "k8s-worker-03" = {
      cores       = 2
      memory      = 6144
      disk_size   = 30
      cpu_type    = "x86-64-v2-AES"
      host_number = 23
    }
  }
}

module "vm" {
  source   = "../../modules/proxmox-vm"
  for_each = local.vms

  name                = each.key
  cores               = each.value.cores
  cpu_type            = try(each.value.cpu_type, "qemu64")
  memory              = each.value.memory
  disk_size           = each.value.disk_size
  ssh_public_keys     = var.ssh_public_keys
  inventory_ipv4_cidr = var.lab_ipv4_cidr
  ipv4_address        = try("${cidrhost(var.lab_ipv4_cidr, each.value.host_number)}/${split("/", var.lab_ipv4_cidr)[1]}", "dhcp")
  ipv4_gateway        = try(each.value.host_number, null) != null ? cidrhost(var.lab_ipv4_cidr, 1) : null
  dns_servers         = try(each.value.host_number, null) != null ? var.dns_servers : []
  tags                = startswith(each.key, "k8s-") ? ["lab", "terraform", "kubernetes"] : ["lab", "terraform"]
}
