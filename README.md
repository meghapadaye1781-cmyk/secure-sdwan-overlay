# Secure SD-WAN Overlay with Automated Policy Enforcement

## Project Overview
This project implements a multi-site enterprise SD-WAN overlay connecting a central Data Center Hub (`hub`) with three distributed branch sites (`br1`, `br2`, `br3`) across dual WAN transports (MPLS and Broadband). The architecture enforces end-to-end WireGuard/IPSec encryption, Corporate vs. Guest traffic segmentation, stateful firewall isolation, automated branch onboarding via Ansible, and real-time SLA-driven path selection via Python.

---

## Architecture & Topology

| Node | Role | MPLS Underlay | Broadband Underlay | Overlay Tunnel IPs | Corporate LAN | Guest LAN |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **`hub`** | Data Center Hub | `10.10.1.1/30` | `203.0.113.1/30` | `172.31.1.1/30`, `172.31.2.1/30` | `10.100.0.1/24` | — |
| **`br1`** | Branch Edge 1 | `10.10.1.5/30` | `203.0.113.5/30` | `172.31.1.2/30`, `172.31.2.2/30` | `10.101.0.1/24` | `192.168.101.1/24` |
| **`br2`** | Branch Edge 2 | `10.10.1.9/30` | `203.0.113.9/30` | — | — | — |
| **`br3`** | Automated Branch | — | `203.0.113.13/30` | — | `10.103.0.1/24` | `192.168.103.1/24` |

---

## Implementation Highlights

1. **Overlay Deployment (`scripts/deploy_sdwan.sh`):**
   - Provisions isolated network namespaces (`wan`, `hub`, `br1`, `br2`, `br3`) with dual encrypted overlay tunnels (`wg_mpls` and `wg_bb`).
   - Enforces stateful `iptables` firewall rules blocking Guest subnets (`192.168.101.0/24`) from accessing Corporate networks (`10.0.0.0/8`).
2. **Automated Branch Provisioning (`ansible/onboard_branch3.yml`):**
   - Zero-touch onboarding of Branch 3 (`br3`), configuring WAN links, segmented Corporate/Guest LANs, and stateful firewall isolation rules.
3. **Dynamic Path Selection (`scripts/sdwan_controller.py`):**
   - Continuously monitors primary MPLS tunnel RTT and packet loss, automatically failing corporate traffic over to the Broadband tunnel (`wg_bb`) when latency exceeds `50 ms` and restoring the primary path upon recovery.

---

## Verification & Results

### 1. Automated Branch 3 Provisioning & Firewall Enforcement (Ansible)
![Ansible Provisioning](screenshots/01_ansible_provisioning.png)

### 2. Encrypted Tunnels & Corporate vs. Guest Segmentation
![Encryption and Segmentation](screenshots/02_encryption_segmentation.png)

### 3. Dynamic Path Failover Under Link Degradation (150ms NetEm Delay)
![Dynamic Path Failover](screenshots/03_dynamic_path_failover.png)
