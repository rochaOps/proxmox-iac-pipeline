# Kubernetes lab for CKA practice

The Terraform example provisions four Debian 13 cloud-init clones. Addresses below are illustrative and are derived from `lab_ipv4_cidr`, not copied from the private lab.

| Node | Example IPv4 | vCPU | RAM | Disk |
|---|---|---:|---:|---:|
| k8s-control-01 | 10.100.60.20 | 2 | 8 GiB | 30 GB |
| k8s-worker-01 | 10.100.60.21 | 2 | 6 GiB | 30 GB |
| k8s-worker-02 | 10.100.60.22 | 2 | 6 GiB | 30 GB |
| k8s-worker-03 | 10.100.60.23 | 2 | 6 GiB | 30 GB |

Total nominal capacity: 8 vCPUs, 26 GiB RAM and 120 GB disk. On a 32 GiB host this leaves 6 GiB nominally for Proxmox and overhead; monitor actual host memory. Check storage, available memory, address reservations and CPU compatibility before deployment.

```mermaid
flowchart TB
    GH[Private GitHub Actions runner] --> TF[Terraform: clone four Debian VMs]
    TF --> INV[Guest agent → generated inventory]
    INV --> ANS[Ansible: baseline, containerd, kubeadm, Calico]
    ANS --> CP[Control plane · 8 GiB]
    CP --> W1[Worker 01 · 6 GiB]
    CP --> W2[Worker 02 · 6 GiB]
    CP --> W3[Worker 03 · 6 GiB]
    W2 -. DNS + HTTP Service test .-> W1
```

## Configuration and deployment

1. In a separate **private** deployment repository, configure the S3 backend, GitHub OIDC, read/write Proxmox tokens and endpoint, `SSH_PUBLIC_KEYS` (JSON list of public keys only) and `LAB_IPV4_CIDR`. Never attach the lab runner to a public repository. Review the example module defaults (template, bridge, VLAN, storage and user) for your environment.
2. Reserve host offsets 20–23 outside DHCP; the Terraform example assumes the gateway is host offset 1. Set the actual lab CIDR and DNS resolvers rather than deploying the illustrative addresses blindly. Choose pod and Service CIDRs in [group variables](../ansible/inventories/lab/group_vars/kubernetes.yml) that do not overlap with any connected network. The public example uses 172.30.0.0/16 for pods and the kubeadm default 10.96.0.0/12 for Services.
3. Review the PR plan, then merge. The private workflow retrieves the saved artifact for the exact reviewed PR/tree and runs it with the protected write token. The guest agent reports VM addresses; the inventory generator rejects missing IPs or an incomplete Kubernetes topology.
4. Ansible applies the baseline, prepares the runtime, kernel modules, forwarding and swap, installs Kubernetes packages from the signed official APT repository, and holds packages for manual upgrade exercises. It initializes one control plane, applies the versioned Calico manifest and joins the three workers with temporary tokens and CA verification.
5. The playbook waits for registered and Ready nodes, Calico DaemonSet rollout and all CoreDNS replicas. It creates a uniquely named temporary namespace, places an nginx HTTP server and its Service on worker 01, and runs a BusyBox client on worker 02. The client must resolve the Kubernetes service name and reach nginx through the Service. Cleanup runs even if the smoke test fails.

## Failure modes addressed

- **Debian 13 APT:** `apt-key` is not available; use `deb822_repository`, `python3-debian` and a dedicated signed keyring.
- **Virtual CPU:** Calico v3.33.1 requires x86-64-v2 on AMD64. The default qemu64 CPU model can fail its init container; the nodes request `x86-64-v2-AES` and the role checks guest capabilities before installing Kubernetes. A CPU change on an existing VM can require a full power cycle.
- **CNI paths:** Debian 13's containerd 1.7 may search `/usr/lib/cni` while Calico installs binaries into `/opt/cni/bin`. Configure containerd with systemd cgroups, `bin_dir = "/opt/cni/bin"` and `conf_dir = "/etc/cni/net.d"`, restart as needed, and verify the effective configuration before kubeadm. This prevents CoreDNS sandbox creation failures.
- **Saved plan:** the PR number, exact Git tree, matching successful latest Plan run and artifact are checked. An empty lab explicitly skips the Ansible baseline after teardown.

## Usage and limitations

SSH to the control plane as the example user `ops`. Confirm the new SSH host fingerprint before replacing any known_hosts entry following a rebuild.

```sh
kubectl get nodes -o wide
kubectl get pods -A
```

The admin kubeconfig stays on the control plane in the administrator's home directory, permission 0600; do not publish it. Do not expose the Kubernetes API publicly. Firewall policy must allow required node-to-node traffic and registry/package downloads; review the relevant Kubernetes and Calico networking requirements for your chosen configuration.

The private lab was validated with Kubernetes v1.37.4, Calico v3.33.1 and containerd 1.7.24. The package repository is pinned to the Kubernetes minor version, not an exact patch; later installs may retrieve a newer patch release. Before changing minor version or runtime, review CRI compatibility. The single control plane has local etcd, no HA or automated backup. This is a study lab, not a production reference deployment.

The public CI does not provision VMs or run the live cluster smoke test. See the [validation record](validation.md) for measured results from the private lab and the scope of public checks.
