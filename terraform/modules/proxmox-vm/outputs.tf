locals {
  vm = proxmox_virtual_environment_vm.this

  # MAC of the network device this module creates; the agent reports MACs in uppercase.
  nic_mac = upper(local.vm.network_device[0].mac_address)

  # The guest agent reports interfaces as parallel lists: mac_addresses[i]
  # matches ipv4_addresses[i]. Only addresses from interfaces carrying the VM's
  # own MAC are kept, so lo, docker0, cni0 and the like are ignored whatever
  # their order. try() covers an agent that has not answered yet (empty lists).
  nic_ipv4_addresses = try(flatten([for i, mac in local.vm.mac_addresses : local.vm.ipv4_addresses[i] if upper(mac) == local.nic_mac]), [])
}

output "id" {
  description = "VM ID in Proxmox"
  value       = proxmox_virtual_environment_vm.this.vm_id
}

output "name" {
  description = "VM name"
  value       = proxmox_virtual_environment_vm.this.name
}

output "ipv4_address" {
  description = "IPv4 address of the VM's network device, matched by MAC, as reported by the guest agent; null until the agent responds"
  value = try(one(distinct([
    for address in local.nic_ipv4_addresses : address
    if try(cidrhost("${address}/${split("/", var.inventory_ipv4_cidr)[1]}", 0) == cidrhost(var.inventory_ipv4_cidr, 0), false)
  ])), null)
}
