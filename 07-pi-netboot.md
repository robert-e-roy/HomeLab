# Pi 3B off the SD card — hybrid NFS-root boot

Goal: stop SD-card wear on the Pi 3 workers by moving their root filesystem onto the
Synology, so the wear-heavy writes land on the NAS instead of the card.

First done for pirate (Pi 3 Model B Rev 1.2, serial last-8 106e29cc) on 2026-12-19.

## What did not work: pure network boot

The Pi 3B has netboot in its boot ROM, and OTP confirmed it armed:

```
vcgencmd otp_dump | grep 17:
17:3020000a
```

Despite that, with the SD removed the Pi put nothing on the wire, tcpdump on giga saw
zero DHCP from the Pi MAC (b8:27:eb) across power-cycles, link LED up, on a dumb
unmanaged switch (so no spanning-tree delay). The server side was proven fine the
whole time, a direct TFTP fetch worked:

```
curl -o /tmp/pitest tftp://192.168.12.10/106e29cc/config.txt
```

Conclusion: the Pi 3B (non-plus) boot-ROM netboot is unreliable and not worth
chasing. Use the hybrid below. The TFTP share and the giga dnsmasq proxyDHCP helper
built for pure netboot are unused by the hybrid, they can be left idle or disabled.

## The working method: hybrid (SD kernel + NFS root)

The SD boots the kernel (the part that always works), then the kernel mounts root over
NFS. No ROM netboot involved, so none of the 3B bugs apply.

### NAS side (Synology, 192.168.12.155)

- Shared folder nfsroot, exported over NFS to 192.168.12.0/24.
- Export options: No mapping (no_root_squash, so the Pi root stays root), allow
  connections from non-privileged ports, allow access to mounted subfolders.
- One subfolder per Pi, named by the serial last-8 (pirate: nfsroot/106e29cc).
- The Synology IP is 192.168.12.155, in-pool but stable; if it ever moves, the Pi
  roots break and must be repointed.

### Pi side

1. Install the NFS client (needed to mount root, and it is not in the base image):

```
sudo apt install -y nfs-common
```

2. Clone the running root to the NAS subfolder, agent stopped for consistency:

```
sudo systemctl stop k3s-agent
sudo mount -t nfs -o vers=3 192.168.12.155:/volume1/nfsroot /mnt/nas-root
sudo rsync -aAXv --numeric-ids --exclude="/proc/*" --exclude="/sys/*" --exclude="/dev/*" --exclude="/run/*" --exclude="/tmp/*" --exclude="/mnt/*" --exclude="/media/*" --exclude="/lost+found" / /mnt/nas-root/106e29cc/
```

   rsync exits code 23 (xattr/ACL not supported on NFS), harmless, all file data
   copies. Quote the exclude patterns or zsh expands the asterisks.

3. Point the SD boot at NFS root. Back up first, then rewrite cmdline.txt. Keep the
   k3s cgroup flags, swap only the SD root params:

```
sudo cp /boot/firmware/cmdline.txt /boot/firmware/cmdline.sd.bak
sudo tee /boot/firmware/cmdline.txt > /dev/null <<"EOF"
console=serial0,115200 console=tty1 root=/dev/nfs nfsroot=192.168.12.155:/volume1/nfsroot/106e29cc,vers=3,tcp ip=dhcp rootfstype=nfs rw rootwait cfg80211.ieee80211_regdom=US cgroup_memory=1 cgroup_enable=memory
EOF
```

4. Strip the SD mounts from the NFS root fstab (root is NFS now, boot came from SD):

```
sudo tee /mnt/nas-root/106e29cc/etc/fstab > /dev/null <<"EOF"
proc            /proc           proc    defaults          0       0
EOF
```

5. Reboot with the SD in. Verify root is on NFS:

```
findmnt /
```

   Target / should read 192.168.12.155:/volume1/nfsroot/106e29cc, type nfs.

### The overlay-on-NFS gotcha (required, or the node stays NotReady)

k3s runs containerd with the overlayfs snapshotter, and overlayfs cannot mount on an
NFS upperdir. The node boots but k3s-agent hangs activating with:

overlayfs snapshotter cannot be enabled for /var/lib/rancher/k3s/agent/containerd ...
failed to mount overlay ... err: invalid argument

Fix: give containerd a local ext4 home. The SD root partition (mmcblk0p2) is unused
now, so bind the containerd dir onto it:

```
sudo systemctl stop k3s-agent
sudo mkdir -p /localdisk
sudo mount /dev/mmcblk0p2 /localdisk
sudo mkdir -p /localdisk/k3s-containerd
sudo mount --bind /localdisk/k3s-containerd /var/lib/rancher/k3s/agent/containerd
printf "%s\n%s\n" "/dev/mmcblk0p2 /localdisk ext4 defaults,noatime 0 2" "/localdisk/k3s-containerd /var/lib/rancher/k3s/agent/containerd none bind 0 0" | sudo tee -a /etc/fstab
sudo systemctl restart k3s-agent
```

Verify:

```
systemctl is-active k3s-agent
findmnt /var/lib/rancher/k3s/agent/containerd
kubectl get nodes
kubectl get pods -A -o wide --field-selector spec.nodeName=pirate
```

Node Ready with pods running on it means containerd is healthy on local ext4.

## Final layout per Pi

SD: boots the kernel, plus the container overlay on its ext4 partition. NAS: the root
filesystem, logs, configs, and all the wear-heavy writes.

## Caveats

- The systemd message "Job failed, service did not take the steps required" on
  k3s-agent restart is a slow-Pi Type=notify start-timeout false alarm. Trust the node
  going Ready, not that message. Re-run restart only if is-active is not active.
- Kernel and firmware updates via apt update the NFS root copy of /boot/firmware, not
  the SD that actually boots (the SD boot partition is not mounted at runtime). After a
  kernel update, copy the new /boot/firmware files onto the SD by hand, or the Pi keeps
  booting the old kernel.
- Backout is instant: restore /boot/firmware/cmdline.sd.bak over cmdline.txt and the Pi
  boots entirely from SD again.

## Static IP and cgroups on an NFS-root Pi (hard-won)

Two traps bit hard when pinning these to static IPs and joining k3s.

### The boot cmdline lives on the SD, not /boot/firmware

On an NFS-root Pi, /boot/firmware is the clone copy on NFS and is NOT what boots. The
real kernel cmdline is cmdline.txt on the SD FAT partition (mmcblk0p1), not mounted at
runtime (fstab is proc-only, mmcblk0p2 is mounted at /localdisk for containerd). To
change the boot cmdline, mount the FAT and verify before editing:

```
sudo mkdir -p /mnt/sdboot
sudo mount /dev/mmcblk0p1 /mnt/sdboot
mount | grep sdboot
ls /mnt/sdboot
```

Edit only once mount confirms sdboot and ls shows start.elf, config.txt, cmdline.txt.
If the mount silently fails, a tee writes into the NFS dir instead and has no effect on
boot. After editing, cat the file back to confirm it is one complete line.

### Static IP must be set in the cmdline, not nmcli alone

ip=dhcp makes the kernel bring eth0 up on a DHCP address and mount NFS root over it. If
NetworkManager then holds a static profile, it changes eth0 after boot and pulls the
address out from under the live NFS mount, the root hangs and the node goes NotReady
(ip a shows the static while NFS is dead). The cure is a static in the kernel cmdline
so eth0 is static from the first second and NM never changes it, with a matching nmcli
manual profile. Full form:

```
ip=192.168.12.12::192.168.12.1:255.255.255.0:pirate:eth0:off
```

Never reconfigure eth0 live on an NFS-root box (no nmcli con up, no ip addr changes),
it freezes the root. All network changes apply at reboot. Wifi off is safe:
sudo nmcli radio wifi off.

### cgroup_enable=memory must survive to the end of the line

The Pi firmware prepends cgroup_disable=memory to the cmdline. The
cgroup_memory=1 cgroup_enable=memory you append overrides it (later wins), giving k3s
the memory controller. If the line is truncated and loses those flags,
cgroup_disable=memory stands and k3s breaks (failed to read memory.max). Verify:

```
cat /proc/cmdline
cat /sys/fs/cgroup/cgroup.controllers
```

/proc/cmdline must show the full static line ending in cgroup_enable=memory, and
cgroup.controllers must list memory.

### Final cmdline per Pi (one line each)

pirate:
console=serial0,115200 console=tty1 root=/dev/nfs nfsroot=192.168.12.155:/volume1/nfsroot/106e29cc,vers=3,tcp ip=192.168.12.12::192.168.12.1:255.255.255.0:pirate:eth0:off rootfstype=nfs rw rootwait cfg80211.ieee80211_regdom=US cgroup_memory=1 cgroup_enable=memory

pinode:
console=serial0,115200 console=tty1 root=/dev/nfs nfsroot=192.168.12.155:/volume1/nfsroot/d4f646f7,vers=3,tcp ip=192.168.12.14::192.168.12.1:255.255.255.0:pinode:eth0:off rootfstype=nfs rw rootwait cfg80211.ieee80211_regdom=US cgroup_memory=1 cgroup_enable=memory

## Serials and status

- pirate: 106e29cc, static 192.168.12.12, NFS-root hybrid (done 2026-12-19)
- pinode: d4f646f7, static 192.168.12.14, joined fresh as the 3rd worker (done
  2026-12-19)
- piusb: Pi 5, still SD-booted at static 192.168.12.11, not converted

Open item: pinode installed k3s v1.37.4 (get.k3s.io pulled latest) while the cluster is
v1.37.3. Patch-level skew, running fine, but pin it to v1.37.3 or upgrade the cluster
when convenient. Cosmetic: pinode ROLES shows none, label it with
kubectl label node pinode node-role.kubernetes.io/worker=worker.
