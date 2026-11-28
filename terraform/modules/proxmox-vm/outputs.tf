output "id" {
  description = "VM ID in Proxmox"
  value       = proxmox_virtual_environment_vm.this.vm_id
}

output "name" {
  description = "VM name"
  value       = proxmox_virtual_environment_vm.this.name
}

output "ipv4_address" {
  description = "First non-loopback IPv4 address reported by the guest agent; null until the agent responds"
  value = try(
    [for address in flatten(proxmox_virtual_environment_vm.this.ipv4_addresses) : address if !startswith(address, "127.")][0],
    null
  )
}
