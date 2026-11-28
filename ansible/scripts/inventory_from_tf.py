#!/usr/bin/env python3
"""Build the Ansible inventory from `terraform output -json vm_ipv4`.

Reads the {vm_name: ip} map and writes an inventory in JSON (which is also
valid YAML) with every VM in the `lab` group. VMs without an address reported
by the guest agent are left out, with a warning on stderr.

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

    hosts = {}
    for name, address in sorted(vm_ipv4.items()):
        if not address:
            print(f"warning: {name} has no IP in the Terraform output; left out of the inventory", file=sys.stderr)
            continue
        hosts[name] = {"ansible_host": address}

    inventory = {"all": {"children": {"lab": {"hosts": hosts}}}}
    json.dump(inventory, sys.stdout, indent=2)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
