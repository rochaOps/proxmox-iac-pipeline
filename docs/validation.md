# Validation record

## Public repository

- [Terraform CI](https://github.com/rochaOps/proxmox-iac-pipeline/actions/runs/46146358725) passed format checking, configuration validation and TFLint.
- [Ansible CI](https://github.com/rochaOps/proxmox-iac-pipeline/actions/runs/46108937631) passed syntax checking and Ansible lint.
- The [public Apply job](https://github.com/rochaOps/proxmox-iac-pipeline/actions/runs/46146358782) was skipped by design. These are static checks, not a deployment of this public copy.

## Observations from the private lab

| Check | Observed result | What it establishes |
|---|---|---|
| Terraform Apply and Ansible baseline, Nov 28, 2026 | Both completed successfully on an earlier pipeline version. | The earlier provision/configure workflow ran end to end; this is not evidence for the current saved-plan Apply. |
| Terraform Plan, Nov 28, 2026 | `No changes`; the review artifact was uploaded. | The plan workflow completed with the read-only Proxmox token and S3 backend. |
| Runner smoke test, Dec 2, 2026 (UTC) | The unauthenticated Proxmox request returned HTTP 401; the firewall GUI remained unreachable from the runner. | Network reachability and the expected isolation, not token authentication. |
| Later Apply attempt | AWS OIDC, `terraform init` and `terraform validate` passed; the step stopped because the write secret was missing. | The current saved-plan Apply and subsequent Ansible handoff are not verified end to end. |

Private logs and artifacts are not published. Repository variables represent the endpoint and backend settings; token values are never committed. The read-only token (`PROXMOX_VE_PLAN_TOKEN`) is separate from the protected write token (`PROXMOX_VE_APPLY_TOKEN`).

For the implementation, see [PR planning](../.github/workflows/terraform-plan.yml), [saved-plan deployment](../.github/workflows/terraform-apply.yml), [inventory refresh](../.github/workflows/ansible-apply.yml) and the [runner smoke test](../.github/workflows/runner-smoke-test.yml).
