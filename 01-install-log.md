# Install Log

The raw record: what was actually done, in order, with the real commands and the
problems hit and how they were solved. This is the honest version, mistakes and all.
The cleaned-up procedure derived from it lives in `02-runbook.md`.

Keep entries newest-first by date. For each problem, note the symptom, the cause,
and the fix, so the runbook can be updated from it.

---

## 2026-12-17 — Static IP addressing

T-Mobile Home Internet gateway: the DHCP range cannot be changed, and the pool starts
at 192.168.12.100 (confirmed in the T-Life app, all current clients are .100 and up).
So 192.168.12.2 through .99 are never leased by the gateway and are safe for OS-level
static assignment, a ping sweep of that range came back clean. No router reservations
are available or needed.

Scheme (all static, below the pool):

- giga   192.168.12.10  control plane (was .202)
- piusb  192.168.12.11  worker (was .116)
- pirate 192.168.12.12  worker (was .229)
- free   192.168.12.13  Mac, model host; needs a fixed IP because the in-cluster
  inference Service targets it by address, not hostname

Change order, so nothing drops while giga moves off .202:

1. On giga, add both IPs to the API cert via tls-san in /etc/rancher/k3s/config.yaml,
   then restart k3s. The cert is then valid for .10 and .202.
2. Set giga static to .10 and reboot.
3. Re-point each Pi agent K3S_URL to https://192.168.12.10:6443, restart k3s-agent.
4. Update the Mac kubeconfig server to .10.
5. Set piusb, pirate and free static (.11, .12, .13).

Status (2026-12-17): cluster done. Final internal IPs confirmed via
kubectl get nodes -o wide: giga 192.168.12.10, piusb 192.168.12.11,
pirate 192.168.12.12. giga moved via netplan (it was already static at .202,
in-pool); Pi statics set with nmcli (ipv4.method manual); Pi agents re-pointed to
https://192.168.12.10:6443 via K3S_URL in /etc/systemd/system/k3s-agent.service.env;
Mac kubeconfig updated to .10. Mac pinned to 192.168.12.13 (networksetup -setmanual on the wired service; was
.211). Lab vault variable notify_mac_host updated to robroy@192.168.12.13. All four
devices are now pinned below the DHCP pool, migration complete.

Host references live in the lab vault (keychain-backed), per host: free, giga, piusb.
notify_mac_host = robroy@192.168.12.13 is the Mac SSH target (a host reference, not a
credential). After any future address change, update the vault alongside the device.

free (the Mac) is also the Ollama inference host. References moved from the old .211:
OLLAMA_API_BASE = http://192.168.12.13:11434 for clients. On the Mac, bind the server
with OLLAMA_HOST=0.0.0.0:11434 so a future IP change does not break it (or pin it to
192.168.12.13). After any host move, grep configs and .env files for the old IP:
grep -rn "192.168.12.211" ~/.zshrc ~/.zshenv ~/.profile ~/Projects

Lessons from this move:

- A node keeps advertising the IP it registered at its last kubelet start. After
  changing a node's IP you must restart k3s (server) or k3s-agent (worker) for the
  node object INTERNAL-IP to update. The Pis updated because their agents were
  restarted; giga kept showing the old .202 until k3s on giga was restarted.
- On the Pis, restarting k3s-agent can report "failed" from a systemd notify timeout
  while the process is actually still coming up (more likely on the slow Pi 3). Wait
  and re-check systemctl is-active, or restart once more; it settles to active.
- tls-san was left listing both .10 and .202; harmless, can be trimmed later.

## 2026-12-15 — Kubernetes cluster install

### Nodes

- giga: Linux server, 4 cores, 16GB RAM. Control-plane box.
- 3 x Raspberry Pi 5, 8GB each. Workers.
- Mac Mini, 32GB. Model host, outside the cluster.
- Synology 5-disk NAS. Storage and backups.
- All on 10GbE wired.

### Step 1 — kubectl on giga (native package management)

Installed the kubectl client on giga via the apt / pkgs.k8s.io repository (v1.37
path), following
https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/#install-using-native-package-management

```
sudo apt-get update
sudo apt-get install -y apt-transport-https ca-certificates curl gnupg
sudo mkdir -p -m 755 /etc/apt/keyrings
curl -fsSL https://pkgs.k8s.io/core:/stable:/v1.37/deb/Release.key | sudo gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
sudo chmod 644 /etc/apt/keyrings/kubernetes-apt-keyring.gpg
echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.37/deb/ /" | sudo tee /etc/apt/sources.list.d/kubernetes.list
sudo chmod 644 /etc/apt/sources.list.d/kubernetes.list
sudo apt-get update
sudo apt-get install -y kubectl
```

Verified:

```
kubectl version --client
Client Version: v1.37.4
Kustomize Version: v5.8.1
```

Enabled zsh shell completion on giga by adding this line to ~/.zshrc:

```
source <(kubectl completion zsh)
```

Open a new shell (or `source ~/.zshrc`) for tab-completion of kubectl to take effect.

### Step 2 — cluster reachable from giga

```
kubectl cluster-info
Kubernetes control plane is running at https://127.0.0.1:6443
CoreDNS is running at https://127.0.0.1:6443/api/v1/namespaces/kube-system/services/kube-dns:dns/proxy
Metrics-server is running at https://127.0.0.1:6443/api/v1/namespaces/kube-system/services/https:metrics-server:https/proxy
```

Notes:
- The control-plane API is on giga at 127.0.0.1:6443. That is the server node talking
  to itself; worker nodes join over giga's LAN address on the same port.
- CoreDNS and metrics-server are running out of the box. That bundling is a k3s
  signature (vanilla kubeadm does not install metrics-server by default), so this
  looks like k3s. Confirm the distribution and version.
- metrics-server being present means `kubectl top nodes` and `kubectl top pods` work.

### Step 3 — join piusb (Pi 5) as a k3s agent

Distribution confirmed: k3s, installed via the get.k3s.io script. The server runs on
giga at 192.168.12.202:6443.

On piusb, joined the cluster as an agent (worker):

```
curl -sfL https://get.k3s.io | K3S_URL=https://192.168.12.202:6443 K3S_TOKEN="<node-token-redacted>" sh -
```

Notes:
- Setting K3S_URL and K3S_TOKEN makes this an agent node; without K3S_URL the script
  installs a server instead.
- The real K3S_TOKEN is a cluster join credential and is deliberately NOT written
  here, because this folder is headed for Git. Keep it out of version control. Read
  it on the server when needed:

```
sudo cat /var/lib/rancher/k3s/server/node-token
```

- k3s default CNI is Flannel (confirm if changed).
- Both Pi workers (piusb and pirate) needed cgroup memory enabled before the agent
  would run (see Problems and solutions).

### Step 4 — node list

```
kubectl get nodes -o wide
NAME    STATUS   ROLES           AGE   VERSION        INTERNAL-IP      EXTERNAL-IP   OS-IMAGE                       KERNEL-VERSION                 CONTAINER-RUNTIME
giga    Ready    control-plane   44h   v1.37.3+k3s1   192.168.12.202   <none>        Ubuntu 26.10                   7.3.0-15-generic (amd64)       containerd://2.3.7-k3s1
piusb   Ready    worker          43h   v1.37.3+k3s1   192.168.12.116   <none>        Debian GNU/Linux 13 (trixie)   6.18.65+rpt-rpi-2712 (arm64)   containerd://2.3.7-k3s1
```

Notes:
- k3s version v1.37.3+k3s1 on both nodes; runtime containerd 2.3.7-k3s1. The kubectl
  client is v1.37.4, within one minor of the server.
- Both nodes Ready. giga is the control plane (amd64, Ubuntu 26.10); piusb is a
  worker (arm64, Raspberry Pi OS / Debian 13 trixie).
- Mixed-architecture cluster (amd64 + arm64). Container images must be multi-arch, or
  a pod scheduled onto a Pi will fail with an exec-format error. Build and pull
  multi-arch images, and use nodeSelector or affinity when a workload is
  arch-specific. This also shapes the private registry step.

### Pi node prep (both Pis)

Applied to each Pi worker (piusb, pirate), in addition to the cgroup memory fix below.

Wired-only networking: turn the WiFi radio off so the node uses the 10GbE wired link
only, with no second path or interface flapping.

```
sudo nmcli radio wifi off
nmcli radio wifi
ip -br addr
```

The second command confirms WiFi is off; the third shows the brief interface list so
you can confirm the wired address is up.

Persistent logs: journald on Pi OS defaults to volatile, so logs are lost on reboot.
Make the journal persistent.

```
sudo mkdir -p /etc/systemd/journald.conf.d /var/log/journal
printf "[Journal]\nStorage=persistent\n" | sudo tee /etc/systemd/journald.conf.d/99-persistent.conf
sudo systemctl restart systemd-journald
sudo journalctl --flush
```

### Step 5 — pirate (Pi 3) joined

Joined pirate as a third node with the same get.k3s.io agent command, after the Pi
node prep above. 64-bit confirmed (aarch64). Cluster is now three nodes:

```
kubectl get nodes -o wide
NAME     STATUS   ROLES           AGE   VERSION        INTERNAL-IP      EXTERNAL-IP   OS-IMAGE                       KERNEL-VERSION                 CONTAINER-RUNTIME
giga     Ready    control-plane   44h   v1.37.3+k3s1   192.168.12.202   <none>        Ubuntu 26.10                   7.3.0-15-generic (amd64)       containerd://2.3.7-k3s1
pirate   Ready    <none>          7s    v1.37.3+k3s1   192.168.12.229   <none>        Debian GNU/Linux 13 (trixie)   6.18.50+rpt-rpi-v8 (arm64)     containerd://2.3.7-k3s1
piusb    Ready    worker          44h   v1.37.3+k3s1   192.168.12.116   <none>        Debian GNU/Linux 13 (trixie)   6.18.65+rpt-rpi-2712 (arm64)   containerd://2.3.7-k3s1
```

Notes:
- pirate shows ROLES <none> while piusb shows worker. k3s does not add the worker
  role label automatically; piusb was labeled earlier. Match it:

```
kubectl label node pirate node-role.kubernetes.io/worker=worker
```

- pirate is a Pi 3 with 1GB RAM. Keep heavy workloads off it: label it for light work
  and/or add a taint, and use nodeSelector or affinity on heavier pods.
- pirate still runs off SD; it moves to iSCSI in a later phase.

### Still to document

- pirate (Pi 3) joined 2026-12-16. Current cluster: giga (control plane) plus piusb
  and pirate (workers). Confirm whether a third Pi remains to join.
- Label pirate as a worker, and label or taint it for light workloads (1GB RAM).
- Problems hit and how they were solved.
- Anything already deployed on it.

### Problems and solutions

- Symptom: on both Raspberry Pis, the k3s agent would not run until cgroup memory
  was enabled.
  Cause: Raspberry Pi OS does not enable the memory cgroup in the kernel by default.
  Fix: append `cgroup_memory=1 cgroup_enable=memory` to the end of the single line in
  /boot/firmware/cmdline.txt, then reboot. Applies to both piusb and pirate.
