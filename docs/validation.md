# Validation record for the public mirror

The [Terraform CI run for b05c5f6](https://github.com/rochaOps/proxmox-iac-pipeline/actions/runs/46146358725) passed format checking, configuration validation and TFLint. The [apply job for that commit](https://github.com/rochaOps/proxmox-iac-pipeline/actions/runs/46146358782) was skipped. These runs establish static validation of the published configuration.

To inspect the implementation, follow [PR planning](../.github/workflows/terraform-plan.yml), [application of the saved plan](../.github/workflows/terraform-apply.yml) and [inventory generation](../ansible/scripts/inventory_from_tf.py).
