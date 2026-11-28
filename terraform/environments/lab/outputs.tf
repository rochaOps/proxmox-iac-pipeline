output "vm_ipv4" {
  description = "IPv4 address of each VM, keyed by name"
  value       = { for name, vm in module.vm : name => vm.ipv4_address }
}
