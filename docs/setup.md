# Build guide

How the lab was built, in the order it was built. Addresses follow the illustrative plan in [network.md](network.md).

## Control node

Minimal Debian 13 (trixie): in software selection, only *SSH server* and *standard system utilities*, no desktop.

1. Static address in `/etc/network/interfaces`, outside the DHCP pool:

   ```
   allow-hotplug enp1s0
   iface enp1s0 inet static
           address 10.100.10.2/24
           gateway 10.100.10.1
   ```

   DNS goes straight into `/etc/resolv.conf`, with the same servers the DHCP used to hand out. The `dns-*` lines in `interfaces` only work with the `resolvconf` package, which is not installed by default:

   ```
   nameserver 1.1.1.1
   nameserver 8.8.8.8
   ```

2. `sudo` installed and the admin user added to the group:

   ```sh
   su -
   apt update && apt install -y sudo
   usermod -aG sudo <admin-user>
   ```

3. Terraform from HashiCorp's official repository and Ansible from Debian's:

   ```sh
   sudo apt install -y gpg wget
   wget -O - https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
   echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(. /etc/os-release && echo $VERSION_CODENAME) main" | sudo tee /etc/apt/sources.list.d/hashicorp.list
   sudo apt update && sudo apt install -y terraform ansible
   ```

   Installed versions: Terraform 1.17.2, Ansible 12.0.0 (ansible-core 2.19.11).

4. SSH keys split by purpose:

   | Key | Use |
   |---|---|
   | `~/.ssh/lab_ed25519` | Injected into the VMs by cloud-init |
   | `~/.ssh/github_ed25519` | Deploy key for the repository, with write access, limited to it |

   ```sh
   ssh-keygen -t ed25519 -C "controlnode-lab" -f ~/.ssh/lab_ed25519
   ssh-keygen -t ed25519 -C "controlnode-github" -f ~/.ssh/github_ed25519
   ```

   `~/.ssh/config`:

   ```
   Host github.com
     IdentityFile ~/.ssh/github_ed25519
     IdentitiesOnly yes
   ```

## Proxmox VE

Graphical install with:

| Field | Value |
|---|---|
| Disk | 512 GB NVMe |
| Hostname | `pve.lab.internal` |
| IP | 10.100.254.2/24 |
| Gateway | 10.100.254.1 |
| DNS | 8.8.8.8 |

Post-install:

1. Enterprise repositories disabled and the *No-Subscription* repository added; `apt update && apt full-upgrade -y`.
2. *VLAN aware* enabled on `vmbr0`, then *Apply Configuration*.

### Terraform user and token

Terraform does not use `root`. It gets a dedicated user, a role with only the privileges it needs and a token without privilege separation, which inherits the user's permissions:

```sh
pveum role add TerraformProv -privs "Datastore.Allocate Datastore.AllocateSpace Datastore.AllocateTemplate Datastore.Audit Pool.Allocate Sys.Audit Sys.Console Sys.Modify SDN.Use VM.Allocate VM.Audit VM.Clone VM.Config.CDROM VM.Config.Cloudinit VM.Config.CPU VM.Config.Disk VM.Config.HWType VM.Config.Memory VM.Config.Network VM.Config.Options VM.Migrate VM.PowerMgmt VM.GuestAgent.Audit"
pveum user add terraform@pve --comment "Terraform on the control node"
pveum aclmod / -user terraform@pve -role TerraformProv
pveum user token add terraform@pve tf --privsep 0
```

`VM.GuestAgent.Audit` lets Terraform read the VM addresses through the guest agent. On an existing role it can be added without dropping the others with `pveum role modify TerraformProv -privs "VM.GuestAgent.Audit" -append 1`.

The `tf` token is the write token, and only jobs from `main` receive it, through the `homelab` environment. Pull request plans run code from the pull request, so they use a second, read-only token. With privilege separation (`-privsep 1`), the token is limited to its own ACL, and a token's permissions never exceed those of its user:

```sh
pveum role add TerraformPlan -privs "Datastore.Audit Sys.Audit VM.Audit VM.GuestAgent.Audit"
pveum user token add terraform@pve plan -privsep 1 -comment "terraform plan, read-only"
pveum acl modify / -token 'terraform@pve!plan' -role TerraformPlan
pveum user token permissions terraform@pve plan
```

These four privileges cover the plan's refresh, including reading the guest agent of a running VM. If a plan ever fails with a 403 for a missing read privilege, it can be added without dropping the others with `pveum role modify TerraformPlan -privs "<privilege>" -append 1`.

Token secrets are shown only once. They are kept in a password manager (Vaultwarden) and in GitHub (`PROXMOX_VE_PLAN_TOKEN` at repository level, `PROXMOX_VE_APPLY_TOKEN` in the `homelab` environment), never in the repository.

### Cloud-init template (ID 9000)

Base for every clone, built from the official Debian 13 cloud image. The *genericcloud* image does not include `qemu-guest-agent`, so the agent is installed into a copy of the image before the template is created:

```sh
apt install -y libguestfs-tools
wget https://cloud.debian.org/images/cloud/trixie/latest/debian-13-genericcloud-amd64.qcow2
cp debian-13-genericcloud-amd64.qcow2 debian-13-agent.qcow2
virt-customize -a debian-13-agent.qcow2 --install qemu-guest-agent --truncate /etc/machine-id

qm create 9000 --name debian13-cloud --memory 2048 --cores 2 --net0 virtio,bridge=vmbr0,tag=60 --scsihw virtio-scsi-pci --ostype l26 --agent enabled=1
qm set 9000 --scsi0 local-lvm:0,import-from=/root/debian-13-agent.qcow2
qm set 9000 --ide2 local-lvm:cloudinit --boot order=scsi0 --serial0 socket --vga serial0 --ipconfig0 ip=dhcp
qm template 9000
```

- The agent goes into the image, not into a cloud-init snippet, so the provider never needs SSH access to the Proxmox host.
- `--truncate /etc/machine-id` makes each clone generate its own machine ID on first boot; with a shared one, clones can compete for the same DHCP lease.
- With the agent running, Terraform receives the VM's interfaces as parallel lists (`mac_addresses`, `ipv4_addresses`); the module uses the MAC of the network device it created to pick the right address.

User, SSH keys, CPU, memory and disk size are set by Terraform on each clone.

## Self-hosted runner

The control node runs a GitHub Actions runner (labels `self-hosted`, `Linux`, `X64`, `homelab`) for the jobs that must reach Proxmox. Everything else stays on GitHub-hosted runners.

- Dedicated `gh-runner` user without sudo: a compromised job is confined to that account.
- Installed as a systemd service, so it starts with the machine.
- Registered only to the private repository that runs the pipeline. GitHub advises against self-hosted runners on public repositories.

```sh
sudo useradd -m -s /bin/bash gh-runner
sudo -iu gh-runner
# as gh-runner: download, verify the hash and extract the package listed under
# Settings > Actions > Runners > New self-hosted runner (Linux x64), then:
./config.sh --url https://github.com/<owner>/<private-repo> --token <token from the page>
exit
# as the admin user:
sudo /home/gh-runner/actions-runner/bin/installdependencies.sh
sudo bash -c 'cd /home/gh-runner/actions-runner && ./svc.sh install gh-runner && ./svc.sh start'
```

Debian 13 closes home directories to other users by default, so the admin user enters the runner's folder inside a `sudo bash -c`.

In the pipeline, the runner connects to the VMs with its own key (`/home/gh-runner/.ssh/id_ed25519`), whose public half goes into `SSH_PUBLIC_KEYS` next to the admin key. The [runner smoke test](../.github/workflows/runner-smoke-test.yml) checks the runner's identity, the installed tools, that the Proxmox API answers and that the firewall GUI stays blocked. It is triggered by hand from the Actions tab.
