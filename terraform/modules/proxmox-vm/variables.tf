variable "name" {
  description = "VM name in Proxmox"
  type        = string
}

variable "node_name" {
  description = "Proxmox node where the VM is created"
  type        = string
  default     = "pve"
}

variable "template_id" {
  description = "ID of the cloud-init template used as the clone source"
  type        = number
  default     = 9000
}

variable "cores" {
  description = "Number of vCPUs"
  type        = number
  default     = 2
}

variable "memory" {
  description = "Memory in MB"
  type        = number
  default     = 2048
}

variable "disk_size" {
  description = "Disk size in GB; cannot be smaller than the template disk"
  type        = number
  default     = 10
}

variable "datastore_id" {
  description = "Storage for the disk and the cloud-init drive"
  type        = string
  default     = "local-lvm"
}

variable "bridge" {
  description = "Proxmox bridge"
  type        = string
  default     = "vmbr0"
}

variable "vlan_id" {
  description = "VLAN tag of the network device"
  type        = number
  default     = 60
}

variable "username" {
  description = "User created by cloud-init"
  type        = string
  default     = "ops"
}

variable "ssh_public_keys" {
  description = "Public SSH keys authorized for the user"
  type        = list(string)
}

variable "tags" {
  description = "VM tags in Proxmox"
  type        = list(string)
  default     = []
}

variable "inventory_ipv4_cidr" {
  description = "IPv4 subnet reachable by the Ansible runner"
  type        = string
  default     = "10.100.60.0/24"

  validation {
    condition     = can(cidrnetmask(var.inventory_ipv4_cidr))
    error_message = "Provide an IPv4 CIDR for the lab network."
  }
}

variable "cpu_type" {
  description = "Virtual CPU model presented to the guest. Kubernetes nodes select x86-64-v2-AES."
  type        = string
  default     = "qemu64"
}

variable "ipv4_address" {
  description = "Static IPv4 address in CIDR notation or dhcp."
  type        = string
  default     = "dhcp"
}

variable "ipv4_gateway" {
  description = "Gateway for static IPv4; null for DHCP."
  type        = string
  default     = null
}

variable "dns_servers" {
  description = "Optional DNS resolvers for cloud-init."
  type        = list(string)
  default     = []
}
