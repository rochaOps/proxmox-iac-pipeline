locals {
  # One entry per VM; each one needs cores, memory and disk_size.
  # Adding an entry creates a VM, removing it destroys only that VM.
  vms = {
    "tf-test-01" = {
      cores     = 2
      memory    = 2048
      disk_size = 10
    }
  }
}

module "vm" {
  source   = "../../modules/proxmox-vm"
  for_each = local.vms

  name            = each.key
  cores           = each.value.cores
  memory          = each.value.memory
  disk_size       = each.value.disk_size
  ssh_public_keys = var.ssh_public_keys
  tags            = ["lab", "terraform"]
}
