# Network

> [!NOTE]
> Addresses in this document are illustrative. The real addressing plan stays out of the public repository; the structure, VLANs and rules are the ones in use.

## Addressing

| Network | OPNsense interface | Port / VLAN | Subnet | Gateway | Addressing |
|---|---|---|---|---|---|
| Control | OPT4 | `em0` | 10.100.10.0/24 | 10.100.10.1 | DHCP .100–.200; `controlnode` static at .2, outside the pool |
| Proxmox management | OPT3 | `igb0`, untagged | 10.100.254.0/24 | 10.100.254.1 | No DHCP; `pve` static at .2 |
| Lab VMs | ProxmoxLan | `igb0`, VLAN 60 | 10.100.60.0/24 | 10.100.60.1 | DHCP .100–.200; example Kubernetes addresses .20–.23 reserved outside DHCP |

- `igb0` is a trunk: management untagged, VMs on VLAN 60. Management stays untagged because the Proxmox installer does not configure VLANs.
- On Proxmox, the `vmbr0` bridge is *VLAN aware*, and each VM gets `vlan_id = 60` on its network device.
- The lab DHCP hands out public DNS servers (`1.1.1.1`, `8.8.8.8`) through option 6.

## Firewall rules

OPNsense evaluates rules by first match, so the order is part of the rule. Two aliases carry the rule set:

- `private_networks`: `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`
- `lab_networks`: the three lab subnets above

Order applied on OPT3, OPT4 and ProxmoxLan, with the source always set to the interface's own network:

| # | Action | Destination | Why |
|---|---|---|---|
| 1 | Pass | OPT4 address, 53/TCP+UDP | DNS on the firewall (OPT4 only; optional, since DHCP hands out public DNS) |
| 2 | Block | This Firewall | No lab access to the OPNsense GUI or SSH |
| 3 | Pass | `lab_networks` | Lab networks talk to each other |
| 4 | Block | `private_networks` | No lab access to the home network or other VLANs |
| 5 | Pass | any | What is left is the internet |

The block on *This Firewall* comes before the pass to `lab_networks` because the firewall's own addresses (the `.1` of each lab subnet) are inside `lab_networks`. With the order reversed, the lab could reach the firewall GUI.

Setting the source to the interface's own network, instead of `*`, also drops packets with spoofed source addresses entering that interface.

The home network still reaches the lab: the firewall is stateful, so replies return through the connection opened from the home side.

## Isolation tests

From the control node:

```sh
ping -c 3 deb.debian.org                 # replies: internet + DNS
ping -c 3 <home network host>            # fails: isolation
curl -k -m 5 https://10.100.10.1         # times out: OPNsense GUI blocked
curl -k -m 5 https://10.100.254.2:8006   # replies: path to Proxmox
```

The last two checks also run in the pipeline as the [runner smoke test](../.github/workflows/runner-smoke-test.yml).

## Kubernetes

Use a stable control-plane IP and reserve the worker addresses outside DHCP. The example derives them from the configurable `lab_ipv4_cidr`. Confirm that pod and Service CIDRs do not overlap the VM subnet, management, VPN or home networks. The nodes communicate within the lab network; do not publish the Kubernetes API on the internet. See [Kubernetes lab](kubernetes-lab.md) for details.
