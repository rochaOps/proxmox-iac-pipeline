# proxmox-iac-pipeline

[![Terraform CI](https://github.com/rochaOps/proxmox-iac-pipeline/actions/workflows/terraform-ci.yml/badge.svg)](https://github.com/rochaOps/proxmox-iac-pipeline/actions/workflows/terraform-ci.yml)
[![Ansible CI](https://github.com/rochaOps/proxmox-iac-pipeline/actions/workflows/ansible-ci.yml/badge.svg)](https://github.com/rochaOps/proxmox-iac-pipeline/actions/workflows/ansible-ci.yml)

GitOps pipeline for an on-premises Proxmox VE lab. Virtual machines are declared in Terraform, configured by Ansible and delivered by GitHub Actions: every pull request gets a `terraform plan`, and every merge to `main` runs `terraform apply` followed by the Ansible baseline on the new VMs. Terraform state lives in Amazon S3 and the pipeline reaches AWS through OIDC, so there are no long-lived cloud keys anywhere.

The lab is where I practice for the CKA, Linux administration and Kubernetes, using the same workflow a team would use in production: everything in Git, changes through pull requests, short-lived credentials and no secrets in the repository.

> [!NOTE]
> This repository is a sanitized reference implementation. Its workflows can differ from the private deployment pipeline. Saved-plan deployment and refresh-only inventory in this version have been statically checked; their end-to-end status must be verified on the private runner. IP addresses and hostnames in the docs are illustrative, account identifiers live in GitHub variables, and the jobs that need the self-hosted runner are skipped here on purpose (see [Self-hosted runner in a public repository](#self-hosted-runner-in-a-public-repository)).

## Highlights

- **Plan on pull request, apply on merge.** No one runs `terraform apply` by hand: the merge to `main` applies the change and configures the new VMs in the same job.
- **Ansible-only merges never touch infrastructure.** A change under `ansible/` runs the playbook alone; `terraform apply` only runs for Terraform changes, whose plan was reviewed in the pull request.
- **Daily drift check.** A scheduled `terraform plan -detailed-exitcode` fails when Proxmox no longer matches `main`, so a manual change shows up before a merge silently reverts it.
- **No static cloud credentials.** GitHub OIDC with two IAM roles. The plan role only trusts pull requests opened by the repository owner and can only write the lock file; the apply role only trusts jobs running in the protected `homelab` environment.
- **Remote state with native locking.** S3 backend with `use_lockfile = true`, no DynamoDB table.
- **Least privilege on Proxmox.** A dedicated `terraform@pve` user, never `root`, with two API tokens: a read-only one for pull request plans and the drift check, and a write one that only jobs in the protected environment receive.
- **Terraform hands off to Ansible.** The QEMU guest agent reports the VM's interfaces, Terraform picks the address of the VM's own network device by MAC, and the pipeline turns `terraform output` into the Ansible inventory. A VM without an address fails the job instead of being skipped.
- **Isolated lab network.** OPNsense keeps the lab away from the home network and from the firewall's own GUI, with first-match rules and per-interface sources.
- **Control plane outside the hypervisor.** Terraform, Ansible and the self-hosted runner live on a separate mini PC, so the tooling that rebuilds Proxmox survives a Proxmox failure.

## Architecture

```mermaid
flowchart LR
    GH[GitHub Actions]

    subgraph OPN[OPNsense]
        FW[Firewall + Dnsmasq DHCP]
    end

    subgraph CTRL[Control network]
        CN[controlnode<br/>mini PC N95 · Debian 13<br/>Terraform · Ansible · runner]
    end

    subgraph MGMT[Proxmox management · untagged]
        PVE[pve<br/>i7-8700K · Proxmox VE]
    end

    subgraph VMS[Lab VMs · VLAN 60]
        VM[Lab VMs<br/>cloned from template 9000]
    end

    CN -. pulls jobs .-> GH
    CN -. state via OIDC .-> S3[(AWS S3)]
    CN -- API 8006 --> PVE
    CN -- SSH / Ansible --> VM
    PVE --- VMS
    CTRL --- FW
    MGMT --- FW
    VMS --- FW
    FW --> NET((Internet))
```

| Component | Hardware | Role |
|---|---|---|
| `controlnode` | Mini PC, Intel N95, 16 GB | Control node outside Proxmox: Terraform, Ansible, SSH keys and the self-hosted GitHub Actions runner |
| `pve` | i7-8700K, 32 GB DDR4, 512 GB NVMe | Proxmox VE hypervisor |
| OPNsense | OptiPlex 7060 + Intel I350-T4 | Gateway, firewall, DHCP (Dnsmasq) and isolation of the lab networks |

The three lab networks (control, Proxmox management and the VM VLAN) are routed and filtered by OPNsense. Addressing, VLANs and the full rule set are in [docs/network.md](docs/network.md).

## How a change flows

```mermaid
flowchart LR
    PR[Pull request] --> CI[terraform-ci / ansible-ci<br/>fmt · validate · TFLint · ansible-lint<br/>GitHub-hosted runner]
    PR --> PLAN[terraform-plan<br/>self-hosted runner<br/>read-only token]
    MTF[Merge to main<br/>terraform/] --> APPLY[terraform-apply<br/>environment: homelab<br/>write token]
    MANS[Merge to main<br/>ansible/] --> AAPPLY[ansible-apply<br/>no terraform apply]
    CRON[Daily schedule] --> DRIFT[terraform-drift<br/>plan -detailed-exitcode]
    APPLY --> INV[Inventory from<br/>terraform output]
    AAPPLY --> INV
    INV --> ANS[ansible-playbook<br/>baseline]
    PLAN -->|reads state, writes lock| S3[(S3 state)]
    APPLY -->|reads and writes state| S3
    DRIFT -->|reads state, writes lock| S3
    PLAN --> PVE[Proxmox API]
    APPLY --> PVE
    DRIFT --> PVE
    ANS -->|SSH| VMS[Lab VMs]
```

1. A pull request that touches `terraform/` runs `terraform-ci` on a GitHub-hosted runner and `terraform-plan` on the control node. Changes under `ansible/` run `ansible-ci`.
2. The plan job assumes the plan role through OIDC, reads the state from S3 with the read-only Proxmox token and publishes the plan in the job summary for review.
3. A merge to `main` that touches `terraform/` starts `terraform-apply` in the `homelab` environment. It assumes the apply role, applies the change, builds the inventory from `terraform output -json vm_ipv4` and runs the `baseline` playbook on every VM.
4. A merge that touches `ansible/` starts `ansible-apply`, which refreshes the guest-agent addresses in memory and builds the inventory and runs the playbook, without `terraform apply`.
5. Every day, `terraform-drift` plans against `main` and fails if the infrastructure has drifted.

| Workflow | Trigger | Runner | What it does |
|---|---|---|---|
| [`terraform-ci.yml`](.github/workflows/terraform-ci.yml) | Pull request or push to `main` touching `terraform/` | GitHub-hosted | `fmt -check`, `init -backend=false` + `validate`, TFLint |
| [`terraform-plan.yml`](.github/workflows/terraform-plan.yml) | Pull request to `main` touching `terraform/` | Self-hosted | `plan` against the S3 state with the read-only token; result in the job summary |
| [`terraform-apply.yml`](.github/workflows/terraform-apply.yml) | Push to `main` touching `terraform/`, or manual | Self-hosted | `apply` in the `homelab` environment, inventory from outputs, `baseline` playbook |
| [`ansible-apply.yml`](.github/workflows/ansible-apply.yml) | Push to `main` touching `ansible/`, or manual | Self-hosted | Inventory from a refresh-only plan and `baseline` playbook, without `terraform apply` |
| [`terraform-drift.yml`](.github/workflows/terraform-drift.yml) | Daily at 06:17 JST, or manual | Self-hosted | `plan -detailed-exitcode`; fails and shows the plan in the job summary when the infrastructure differs from `main` |
| [`ansible-ci.yml`](.github/workflows/ansible-ci.yml) | Pull request or push to `main` touching `ansible/` | GitHub-hosted | `--syntax-check` and ansible-lint |
| [`runner-smoke-test.yml`](.github/workflows/runner-smoke-test.yml) | Manual | Self-hosted | Checks tools, access to the Proxmox API and that the firewall GUI stays blocked |

Only the jobs that must reach Proxmox run on the self-hosted runner; static checks stay on GitHub's runners.

## Security model

| Access | Mechanism | Where it lives |
|---|---|---|
| AWS (state only) | GitHub OIDC, no access keys | Roles `homelab-github-plan` and `homelab-github-apply`, defined in [`cloudcontent-infrastructure/bootstrap/github-oidc`](https://github.com/rochaOps/cloudcontent-infrastructure/tree/main/bootstrap/github-oidc), reusing that account's OIDC provider and state bucket |
| Proxmox API | Two API tokens: `terraform@pve!plan` (read-only, privilege-separated) and `terraform@pve!tf` (write) | Repository secret `PROXMOX_VE_PLAN_TOKEN` for plans and the drift check; secret `PROXMOX_VE_APPLY_TOKEN` of the `homelab` environment for applies. Token secrets are shown once and kept in a password manager (Vaultwarden) |
| Lab VMs | SSH public keys injected by cloud-init | GitHub variable `SSH_PUBLIC_KEYS`; private keys never leave the control node |

- **Plan role**: trusts only pull requests opened by the repository owner, and can only write the `.tflock` object.
- **Apply role**: trusts only the OIDC subject `...:environment:homelab`. The environment only accepts deployments from `main`.
- **Proxmox write token**: an environment secret, so no pull request job ever receives it. The plan job runs code from the pull request, and gets only the read-only token.
- **Runner**: runs as the dedicated `gh-runner` user, without sudo, so a compromised job stays confined to that account.
- **Repository hygiene**: `.gitignore` keeps state, `*.tfvars`, the local backend config and the generated inventory out of Git.

### Self-hosted runner in a public repository

GitHub advises against attaching self-hosted runners to public repositories: a pull request from a fork brings its own workflow files, so it could run arbitrary code on the runner's machine. The runner is registered only to the private repository. In this copy, the jobs that need it check `HOMELAB_RUNNER_ENABLED` and are skipped while the variable is unset, and the plan and smoke-test jobs also refuse pull requests from forks. Those conditions are a second layer: the real boundary is that no runner is attached here.

## Design decisions

**The control node lives outside Proxmox.** If the hypervisor fails or is reinstalled, the machine that rebuilds it is still up.

**The guest agent is baked into the template image.** The Debian *genericcloud* image ships without `qemu-guest-agent`. Installing it with `virt-customize` before creating the template, instead of through a cloud-init snippet, means the provider never needs SSH access to the Proxmox host. The same step truncates `/etc/machine-id`, so each clone generates its own ID on first boot; with a shared ID, clones can compete for the same DHCP lease.

**DHCP plus guest agent instead of fixed IPs per VM.** VMs take addresses from the lab DHCP and Terraform learns them from the agent, so there is no IP bookkeeping in the code. The trade-off: VMs are recreated and addresses reused, so SSH host keys change for the same IP. Ansible discards `known_hosts`, only in its own config and only because the lab network is isolated.

**The address is matched by MAC, and the inventory fails closed.** The agent reports every interface: the loopback, and later things like `docker0` or a CNI bridge. Taking the first non-loopback address depended on interface order, so the module keeps only the addresses of the interface that carries the MAC of the network device it created; the provider returns the agent's MAC and address lists aligned per interface. If a declared VM still has no address, the inventory script exits with an error. Before, the VM was dropped, Ansible matched no hosts and the job finished green without configuring anything.

**Separate plan and apply roles.** A plan only needs to read the state and take the lock; only a job in the protected environment can write state.

**Two Proxmox tokens.** The plan job runs code from the pull request, so it gets a privilege-separated token whose ACL only grants `Datastore.Audit`, `Sys.Audit`, `VM.Audit` and `VM.GuestAgent.Audit`. The write token is a secret of the `homelab` environment, which only accepts `main`.

**Apply only through the pipeline.** A local `apply` left the provider's ID-generator lock (`/tmp/terraform-provider-proxmox-id-gen.lock`) owned by the admin user, and the next pipeline run, as `gh-runner`, failed on it. One identity applies, and it is the pipeline.

**Ansible-only merges never run `terraform apply`.** `apply -auto-approve` computes a fresh plan at merge time. When a pull request only changed `ansible/`, nobody had reviewed any plan, so drift accumulated in Proxmox would be reverted without notice. Ansible changes run the playbook alone, using current addresses from a refresh-only plan.

**Drift is reported, not silently corrected.** A daily plan with `-detailed-exitcode` fails when Proxmox differs from `main` and shows the plan in the job summary. A test VM powered off by hand, for example, showed up as `started = false -> true` in the next plan.

**No name at both levels.** Environment values override repository values with the same name. A stale `SSH_PUBLIC_KEYS` in the `homelab` environment silently shadowed the repository variable, and a new VM came up without the runner's key. Variables live at repository level; the environment holds only the branch rule and the write token, under a name that exists nowhere else.

**SSH keys as a variable, not `file()`.** Reading `~/.ssh/lab_ed25519.pub` with `file()` worked on the control node and broke everywhere else, starting with TFLint on GitHub's runner. Keys come from `terraform.tfvars` locally and from `TF_VAR_ssh_public_keys` in CI.

**Firewall rule order is part of the rule.** OPNsense evaluates rules by first match. The firewall's own addresses sit inside the lab networks alias, so the block on *This Firewall* must come before the pass between lab networks; otherwise the lab could reach the firewall GUI.

## Repository layout

```
.
├── .github/workflows/
│   ├── terraform-ci.yml          # fmt, validate, TFLint (GitHub-hosted)
│   ├── terraform-plan.yml        # plan on pull request (self-hosted)
│   ├── terraform-apply.yml       # apply + Ansible baseline on merge (self-hosted)
│   ├── ansible-apply.yml         # baseline only, for merges touching ansible/ (self-hosted)
│   ├── terraform-drift.yml       # daily plan that fails on drift (self-hosted)
│   ├── ansible-ci.yml            # syntax-check, ansible-lint (GitHub-hosted)
│   └── runner-smoke-test.yml     # control node reaches Proxmox, firewall GUI stays blocked
├── terraform/
│   ├── modules/proxmox-vm/       # clone from the template with cloud-init, agent and IP output
│   └── environments/lab/         # provider, S3 backend, VM map, outputs
├── ansible/
│   ├── ansible.cfg               # default inventory, remote user, SSH options
│   ├── inventories/lab/          # hosts.example.yml; hosts.yml is generated
│   ├── playbooks/baseline.yml    # waits for SSH and cloud-init, applies the role
│   ├── roles/baseline/           # base packages, timezone, key-only SSH
│   └── scripts/inventory_from_tf.py
└── docs/
    ├── network.md                # addressing, VLANs, firewall rules
    ├── setup.md                  # control node, Proxmox, template, runner
    └── troubleshooting.md        # problems that shaped the design
```

### Terraform module `proxmox-vm`

One VM per call, cloned from template 9000 onto VLAN 60, with a DHCP address and the user and SSH keys set by cloud-init.

| Variable | Default | Description |
|---|---|---|
| `name` | required | VM name |
| `ssh_public_keys` | required | Keys authorized for the user |
| `node_name` | `pve` | Proxmox node |
| `template_id` | `9000` | Source template |
| `cores` | `2` | vCPUs |
| `memory` | `2048` | Memory in MB |
| `disk_size` | `10` | Disk in GB, never smaller than the template's |
| `datastore_id` | `local-lvm` | Storage for the disk and the cloud-init drive |
| `bridge` / `vlan_id` | `vmbr0` / `60` | Network |
| `username` | `ops` | User created by cloud-init |
| `tags` | `[]` | Proxmox tags |

Outputs: `id`, `name` and `ipv4_address`, the address of the VM's own network device, matched by MAC among the interfaces the guest agent reports.

Versions are pinned: Terraform `~> 1.17.0` and provider [`bpg/proxmox`](https://registry.terraform.io/providers/bpg/proxmox/latest) `~> 0.122` in the environment (0.122.0 in the lock file); the module only declares the minimum it supports.

### Ansible role `baseline`

- Installs base packages and sets the timezone.
- Drops `/etc/ssh/sshd_config.d/10-baseline.conf` with `PermitRootLogin no` and `PasswordAuthentication no`; `sshd -t` validates the configuration before the restart handler runs.
- The playbook waits for SSH and for cloud-init before gathering facts, accepting cloud-init's rc 2 (finished with warnings).

### Deploy requirements

The private runner needs GitHub CLI and jq. The PR workflow stores its binary plan for three days as a private Actions artifact. Treat access to repository artifacts as access to sensitive plan data. Terraform Apply requires a successful PR plan for the exact merged Git tree and applies that file. An expired, missing or stale plan requires a fresh PR plan and review. For concurrent merges, update the PR against current main before reviewing its plan.

Mixed pushes run the baseline in Terraform Apply. Ansible-only pushes refresh VM addresses without persisting state. Configure the module input `inventory_ipv4_cidr` for the actual lab subnet before deployment. The example uses `10.100.60.0/24`. Each VM must report exactly one distinct address on its configured interface within that subnet.

## Usage

### Adding or removing a VM

VMs are a map in [`terraform/environments/lab/main.tf`](terraform/environments/lab/main.tf). Adding an entry creates a VM; removing it destroys only that VM.

```hcl
vms = {
  "tf-test-01" = { cores = 2, memory = 2048, disk_size = 10 }
}
```

Open a pull request, review the plan in the job summary and merge. The pipeline applies the change and runs the baseline on the VMs.

### Running locally

On the control node, with an AWS profile that can reach the state bucket:

```sh
cd terraform/environments/lab
cp terraform.tfvars.example terraform.tfvars                  # paste your public key
cp backend.local.tfbackend.example backend.local.tfbackend    # bucket, key, profile

export PROXMOX_VE_ENDPOINT='https://<proxmox-host>:8006/'
read -s -p "Token secret: " S && export PROXMOX_VE_API_TOKEN='terraform@pve!plan='"$S" && unset S && echo

terraform init -backend-config=backend.local.tfbackend
terraform plan
```

The token is read without echo, so it never lands in a file or in the shell history. The single quotes matter: inside double quotes, bash treats `!` as history expansion.

Local plans use the read-only token; in the live setup, changes are applied by the pipeline only (see the design decisions above).

Running the baseline by hand:

```sh
cd ansible
cp inventories/lab/hosts.example.yml inventories/lab/hosts.yml   # adjust the addresses
ansible-playbook playbooks/baseline.yml --private-key ~/.ssh/lab_ed25519
```

### GitHub configuration

| Where | Name | Value |
|---|---|---|
| Environments | `homelab` | Deployment branches limited to `main`, and one secret: `PROXMOX_VE_APPLY_TOKEN` = `terraform@pve!tf=<secret>` |
| Actions → Variables | `AWS_ACCOUNT_ID` | AWS account that holds the state bucket |
| Actions → Variables | `TF_STATE_BUCKET` | `tf-state-<account_id>` |
| Actions → Variables | `TF_STATE_KEY` | `homelab/lab/terraform.tfstate` |
| Actions → Variables | `PROXMOX_VE_ENDPOINT` | `https://<proxmox-host>:8006/` |
| Actions → Variables | `SSH_PUBLIC_KEYS` | HCL list with the admin and runner keys, e.g. `["ssh-ed25519 AAAA... controlnode-lab", "ssh-ed25519 AAAA... gh-runner"]` |
| Actions → Variables | `FIREWALL_GUI_URL` | Firewall GUI address the smoke test expects to be blocked |
| Actions → Variables | `HOMELAB_RUNNER_ENABLED` | `true`, only in the repository the self-hosted runner is registered to |
| Actions → Secrets | `PROXMOX_VE_PLAN_TOKEN` | `terraform@pve!plan=<secret>`, read-only |

## Cost and teardown

- **AWS**: the only footprint is one small state file in an existing S3 bucket, plus IAM roles and an OIDC provider, which carry no charge. Native S3 locking removes the need for a DynamoDB table.
- **Compute**: everything runs on my own hardware; there is no cloud compute.
- **Removing a VM**: delete its entry from `locals.vms` and merge.
- **Removing everything**: `terraform destroy` removes all lab VMs (validated). The Proxmox token can then be revoked with `pveum user token remove terraform@pve tf`.

## Validated

- `terraform apply` creates the VM on VLAN 60 with a DHCP address and returns the IP through the guest agent; `terraform destroy` removes everything.
- Pull requests run the static checks and the plan; merges to `main` run the apply and the Ansible baseline on the new VMs.
- The address picked by MAC is the VM's VLAN 60 address, and a merge touching `ansible/` ran the baseline through `ansible-apply` without `terraform apply`.
- The drift check ran with the read-only token, read the guest agent of the running VM and reported no changes.
- The smoke test confirms that the control node reaches the Proxmox API and cannot reach the firewall GUI.

## Tech stack

| Layer | Tooling |
|---|---|
| Hypervisor | Proxmox VE, Debian 13 cloud image with cloud-init and `qemu-guest-agent` |
| Provisioning | Terraform 1.17.2, provider `bpg/proxmox` 0.122.0 |
| Configuration | Ansible 12.0.0 (ansible-core 2.19.11), ansible-lint |
| CI/CD | GitHub Actions, GitHub-hosted and self-hosted runners, TFLint |
| State and identity | Amazon S3 (native locking), IAM roles via GitHub OIDC |
| Network | OPNsense, VLANs, Dnsmasq DHCP |

## Documentation

- [docs/network.md](docs/network.md): addressing plan, VLANs, firewall rules and isolation tests.
- [docs/setup.md](docs/setup.md): build guide for the control node, Proxmox, the Terraform user and token, the cloud-init template and the self-hosted runner.
- [docs/troubleshooting.md](docs/troubleshooting.md): problems found while building the pipeline, with cause and fix.

## Roadmap

- [x] Isolated lab network on OPNsense (control, management, VLAN 60)
- [x] Control node with Terraform and Ansible
- [x] Proxmox with a dedicated Terraform user and token
- [x] Debian 13 template with cloud-init
- [x] First Terraform root: clone, apply and destroy validated
- [x] `proxmox-vm` module and `lab` environment with `for_each`
- [x] `qemu-guest-agent` baked into the template; Terraform returns the VM's IP
- [x] Self-hosted GitHub Actions runner on the control node, with smoke test
- [x] Pull request CI: fmt, validate and TFLint
- [x] Remote state in S3 with native locking and OIDC plan/apply roles, following the [CloudContent](https://github.com/rochaOps/cloudcontent-infrastructure) pattern
- [x] Plan (pull request) and apply (merge to `main`) workflows on the self-hosted runner
- [x] Inventory from Terraform and `baseline` role, running in the pipeline after the apply
- [x] VM address matched by MAC, and an inventory that fails when a VM has no address
- [x] Ansible-only path without `terraform apply`, and a daily drift check
- [x] Read-only Proxmox token for plans and drift; write token limited to the `homelab` environment
- [ ] Kubernetes nodes for CKA practice

## Related

- [cloudcontent-infrastructure](https://github.com/rochaOps/cloudcontent-infrastructure): AWS content platform in Terraform. This lab reuses its OIDC bootstrap and state bucket.
