# Troubleshooting log

Problems that came up while building the pipeline and shaped the final design. Each entry records the symptom as it appeared, the root cause and the fix.

## Platform

| Symptom | Cause | Fix |
|---|---|---|
| Proxmox installer: *No hard disk found* | Gigabyte Z390 board in Intel RST Premium mode | BIOS → Settings → IO Ports → SATA And RST Configuration → **AHCI** |
| After moving the control node to a static address: `Could not resolve hostname github.com`, and the runner logged `Runner connect error` | Without DHCP, nothing wrote `/etc/resolv.conf` anymore; `dns-nameservers` in `interfaces` depends on the `resolvconf` package | DNS servers written directly to `/etc/resolv.conf` |

## Firewall

| Symptom | Cause | Fix |
|---|---|---|
| Rules on the VM network had no effect | A pass *any* rule at the top; first match accepted everything | Blocks moved above the final pass |
| Rule with source `*` | Accepted any source entering the interface, including spoofed addresses | Source set to the interface's own network |
| Ansible: `connect to host 10.100.60.x port 22: Connection timed out` | The control network rule still pointed at the management network only, so traffic to VLAN 60 fell into the block on private networks | Destination changed to the `lab_networks` alias |

## Terraform

| Symptom | Cause | Fix |
|---|---|---|
| Empty IP output and a 403 on `VM.GuestAgent.Audit` | The Terraform role lacked the privilege to read the guest agent | `pveum role modify TerraformProv -privs "VM.GuestAgent.Audit" -append 1`, then `terraform apply -refresh-only` |
| TFLint: `no file exists at /home/runner/.ssh/lab_ed25519.pub` | Key read with `file()` from a path that only exists on the control node | `ssh_public_keys` variable, set from `terraform.tfvars` or `TF_VAR_ssh_public_keys` |

## Pipeline

| Symptom | Cause | Fix |
|---|---|---|
| Apply: `open /tmp/terraform-provider-proxmox-id-gen.lock: permission denied` | The provider's ID-generator lock was created by a local apply as the admin user; the runner runs as `gh-runner` | File removed, and applies go through the pipeline only |
| Ansible in the pipeline: `Permission denied (publickey)` on a new VM | `SSH_PUBLIC_KEYS` also existed in the `homelab` environment, which takes precedence over the repository variable, so the apply received only the old key | Variables and secrets kept at repository level only; VM recreated to receive both keys |
| Ansible: `cloud-init status --wait` returned rc 2 with `status: done` | rc 2 means cloud-init finished with recoverable errors (warnings) | Playbook accepts rc 0 and 2 |
