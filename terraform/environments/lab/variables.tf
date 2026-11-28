variable "ssh_public_keys" {
  description = "Public SSH keys injected into the VMs by cloud-init; set in terraform.tfvars (ignored by Git) or TF_VAR_ssh_public_keys"
  type        = list(string)

  validation {
    condition     = length(var.ssh_public_keys) > 0
    error_message = "Provide at least one public SSH key."
  }
}
