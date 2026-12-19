# Validation record

## Public repository

Public CI runs Terraform formatting, backend-disabled validation and TFLint, plus Ansible syntax/lint and inventory unit tests. Refer to [Terraform CI](../.github/workflows/terraform-ci.yml) and [Ansible CI](../.github/workflows/ansible-ci.yml) for their current status. The public deployment jobs are skipped by design; no Proxmox access, private runner, state credentials or binary plans are available here.

## Observations from the private lab

The following is a sanitized summary of observed private workflow output, not public CI output. The public copy uses different example addresses and users. Private logs, run URLs, plan artifacts, key material, state and credentials are not published.

| Check | Observed result | What it establishes |
|---|---|---|
| Earlier baseline and no-change plan | Succeeded in November 2026 | Initial provision/configure flow and read-only planning worked. |
| Runner isolation smoke test | Proxmox API answered HTTP 401 before authentication; firewall GUI remained blocked | Reachability and intended isolation, not token authentication. |
| Clean teardown, December 2026 | Reviewed plan: 0 add, 0 change, 5 destroy. Apply: 5 destroyed; empty inventory; baseline skipped. | Exact reviewed-plan retrieval and controlled teardown worked. |
| Clean rebuild | Reviewed plan: 4 add, 0 change, 0 destroy. Apply: 4 added, 0 changed, 0 destroyed. | Complete automated reprovisioning of one control plane and three workers. |
| Kubernetes readiness | All four nodes Ready; Calico rollout and CoreDNS replica checks passed. | kubeadm initialization, worker join and CNI/DNS readiness. |
| Cross-node smoke test | DNS resolved the Kubernetes Service; HTTP via an nginx Service succeeded between distinct workers. Test namespace removed. | Pod DNS and Service networking actually worked after the rebuild. |
| Ansible recap | All four hosts: failed=0, unreachable=0. | Baseline and Kubernetes playbook completed on every node. |
| Desktop SSH | Confirmed by the lab owner after recreation. | Cloud-init installed the authorized desktop public key. |

The private pipeline was initially blocked by a missing write credential and by saved-plan lookup. Those issues were addressed before the clean teardown and rebuild. The private run also exposed Debian 13 APT, CPU capability and CNI path issues corrected in the public implementation.

The private run used Kubernetes v1.37.4, Calico v3.33.1, containerd 1.7.24 and Debian 13. The lab allocates 8 GiB RAM to the control plane and 6 GiB to each worker; no host memory pressure benchmark or HA/failover test is claimed.

For the implementation, see [PR planning](../.github/workflows/terraform-plan.yml), [saved-plan deployment](../.github/workflows/terraform-apply.yml), [inventory refresh](../.github/workflows/ansible-apply.yml) and the [Kubernetes guide](kubernetes-lab.md).
