# HomeLab

A small, real private-AI platform built on hardware at home: a k3s Kubernetes cluster of an x86 control plane and Raspberry Pi workers, a Synology NAS for storage and network boot, and a Mac Mini serving an open model. It is a working scale model of a secure, self-hosted AI platform, built and documented as infrastructure as code.

## Cluster

| Node | Role | Hardware | OS | Address |
|---|---|---|---|---|
| giga | k3s server (control plane) | 4-core / 16 GB x86 | Ubuntu 26.10 | 192.168.12.10 |
| piusb | k3s agent | Raspberry Pi 5, 8 GB, SSD boot | Raspberry Pi OS (trixie) | 192.168.12.11 |
| pirate | k3s agent | Raspberry Pi 3 B, SD kernel + NFS root | Raspberry Pi OS (trixie) | 192.168.12.12 |
| pinode | k3s agent | Raspberry Pi 3 B, SD kernel + NFS root | Raspberry Pi OS (trixie) | 192.168.12.14 |
| free | Inference host and monitor (outside the cluster) | Mac Mini, 32 GB | macOS | 192.168.12.13 |
| NAS | Storage, NFS roots, backups | Synology, 5 disks | DSM | 192.168.12.155 |

All nodes use static addresses on a wired network.

## Repository layout

| Path | Contents |
|---|---|
| `00-roadmap.md` | Goals and the build order of tools |
| `01-install-log.md` | What was actually done, rough edges included |
| `02-runbook.md` | How to stand the lab up cleanly |
| `03-architecture.md` | Design and decisions |
| `04-troubleshooting.md` | Problems hit and their fixes |
| `05-kubectl-cheatsheet.md` | Everyday kubectl commands |
| `06-enterprise-workloads.md` | How the lab maps to enterprise workloads |
| `07-pi-netboot.md` | Hybrid SD-kernel / NFS-root boot for the Pi 3 workers |
| `ansible/` | Rolling OS patching and k3s agent install/pinning |
| `manifests/` | Kubernetes manifests |
| `scripts/` | Node-down monitoring and alert scripts for the Mac |

## Operations

Run from the Mac in `ansible/`:

    ansible-playbook playbooks/ping.yml -K
    ansible-playbook playbooks/patch.yml -K
    ansible-playbook playbooks/k3s-agent.yml -K

`patch.yml` upgrades one node at a time, workers first, draining and rebooting only when a new kernel or reboot flag requires it. On the NFS-root Pis it also syncs the new kernel to the SD boot partition. `k3s-agent.yml` keeps every worker on the control plane's exact k3s version and joins new nodes. See `ansible/README.md`.

## Secrets

Nothing secret is committed. The k3s join token is read from the control plane at run time, and `.gitignore` excludes kubeconfigs, tokens, keys and state files.

## License

MIT. See `LICENSE`.
