# Ansible for the HomeLab cluster

Run from the Mac. Workers patch one at a time, control plane (giga) last.

## Setup

    brew install ansible
    ssh-copy-id robroy@192.168.12.10
    ssh-copy-id robroy@192.168.12.11
    ssh-copy-id robroy@192.168.12.12
    ssh-copy-id robroy@192.168.12.14

## Use

    cd ~/Projects/HomeLab/ansible
    ansible-playbook playbooks/ping.yml -K
    ansible-playbook playbooks/patch.yml -K --check
    ansible-playbook playbooks/patch.yml -K
    ansible-playbook playbooks/patch.yml -K --limit pirate

`-K` asks for the sudo password once. Drop it after setting up passwordless sudo.

## Node types

| Group | Nodes | initramfs MODULES |
|---|---|---|
| control_plane | giga | left alone (Ubuntu) |
| workers_ssd | piusb | dep |
| workers_netboot | pirate, pinode | netboot (NFS root, see 07-pi-netboot.md) |

The netboot setting prevents the "failed to determine device for /" kernel install failure from 2026-12-20.

## Netboot kernel sync

On pirate and pinode the kernel boots from the SD card (mmcblk0p1), while apt updates the NFS copy of /boot/firmware. The playbook mounts the SD boot partition and syncs kernel, initramfs, dtbs and overlays to it, leaving the SD cmdline.txt and config.txt untouched. Without this the Pi keeps booting the old kernel against new modules.

## k3s agents

`playbooks/k3s-agent.yml` reads the server version and join token from giga, then installs or re-pins each worker to that exact version. Nodes already on the right version are skipped. Existing nodes are drained first, and new nodes are joined, labeled as workers, and waited on until Ready. The token never prints.

    ansible-playbook playbooks/k3s-agent.yml -K --limit giga,pinode
    ansible-playbook playbooks/k3s-agent.yml -K

To force a version, add `-e k3s_version=v1.37.3+k3s1`. To add a new Pi, put it in inventory.ini under the right workers group and run with `--limit giga,NEWNAME`.
