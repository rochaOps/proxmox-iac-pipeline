variable "ssh_public_keys" {
  description = "Public SSH keys injected into the VMs by cloud-init; set in terraform.tfvars (ignored by Git) or TF_VAR_ssh_public_keys"
  type        = list(string)

  validation {
    condition     = length(var.ssh_public_keys) > 0
    error_message = "Provide at least one public SSH key."
  }
}

variable "lab_ipv4_cidr" {
  description = "Lab IPv4 subnet. The example is illustrative; set the actual subnet locally or through LAB_IPV4_CIDR in the private deployment repository."
  type        = string
  default     = "10.100.60.0/24"

  validation {
    condition     = can(cidrnetmask(var.lab_ipv4_cidr)) && can(cidrhost(var.lab_ipv4_cidr, 23)) && try(tonumber(split("/", var.lab_ipv4_cidr)[1]) <= 27, false)
    error_message = "Provide an IPv4 subnet with usable host offsets 1 and 20 through 23 (at least a /27)."
  }
}

variable "dns_servers" {
  description = "DNS resolvers given to statically addressed VMs; override for your network."
  type        = list(string)
  default     = ["1.1.1.1", "8.8.8.8"]
}
