#!/usr/bin/env python3
"""Build the Ansible inventory from `terraform output -json vm_ipv4`.

Reads the {vm_name: ip} map and writes an inventory in JSON (which is also
valid YAML) with every VM in the `lab` group. If any declared VM has no
address, it exits with code 1: an incomplete inventory would make the playbook
skip that VM and the pipeline finish green without configuring it.

Usage: inventory_from_tf.py <json_file> > inventories/lab/hosts.yml
"""

import json
import sys


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2

    with open(sys.argv[1], encoding="utf-8") as handle:
        vm_ipv4 = json.load(handle)

    missing = sorted(name for name, address in vm_ipv4.items() if not address)
    if missing:
        print(
            f"error: VMs without an IP in the Terraform output: {', '.join(missing)}. "
            "Check that the guest agent responds and run Terraform Apply again.",
            file=sys.stderr,
        )
        return 1

    hosts = {name: {"ansible_host": address} for name, address in sorted(vm_ipv4.items())}
    control = {"k8s-control-01"}
    workers = {f"k8s-worker-{i:02d}" for i in range(1, 4)}
    expected = control | workers
    present = expected & hosts.keys()
    if present and present != expected:
        print("error: incomplete Kubernetes inventory: " + ", ".join(sorted(expected - present)), file=sys.stderr)
        return 1
    ordinary = {name: value for name, value in hosts.items() if name not in expected}
    kubernetes = {
        "children": {
            "kube_control_plane": {"hosts": {name: hosts[name] for name in sorted(control & present)}},
            "kube_workers": {"hosts": {name: hosts[name] for name in sorted(workers & present)}},
        }
    }
    inventory = {"all": {"children": {"lab": {"hosts": ordinary, "children": {"kubernetes": kubernetes}}}}}
    json.dump(inventory, sys.stdout, indent=2)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
