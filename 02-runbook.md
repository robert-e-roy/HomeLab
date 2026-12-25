# Home Lab Runbook

How to stand the lab up cleanly, the way you would do it a second time knowing what
you know now. No war stories here; the rough edges and dead ends live in
`01-install-log.md`. The design and the reasoning live in `03-architecture.md`.

Convention: `<name>` is a placeholder to fill in. Run each phase only after the
previous one verifies.

## Phase 0 — Prerequisites

- All four machines on the 10GbE wired network, with static IPs or DHCP
  reservations.
- A workstation with `kubectl`, `tofu` (OpenTofu) and `git` installed.
- The Synology reachable, with an admin account and a redundant volume configured.
- A Git repo for the lab (this folder), so every change from Phase 2 on is tracked.

## Phase 1 — Bootstrap the cluster (by hand, once)

k3s is the right fit for a Pi-and-small-box lab: one binary, light footprint.

1. On the Linux box (control plane), install the k3s server.
2. On each Pi, do the node prep before joining:
   - Enable cgroup memory: append `cgroup_memory=1 cgroup_enable=memory` to the single
     line in /boot/firmware/cmdline.txt and reboot. Raspberry Pi OS does not enable the
     memory cgroup by default, and the agent will not run without it.
   - Turn WiFi off so the node uses only the wired link: `sudo nmcli radio wifi off`,
     then verify with `nmcli radio wifi` and `ip -br addr`.
   - Make journald persistent so logs survive reboots: create /var/log/journal and set
     Storage=persistent under /etc/systemd/journald.conf.d/, then restart
     systemd-journald.

   Then install the k3s agent and join it to the server with the node token.
3. From the workstation, copy the kubeconfig and confirm every node is Ready.

Verify:

```
kubectl get nodes -o wide
```

All four (Linux control plane plus three Pis) should show Ready. The Mac is not a
node; it stays outside the cluster.

## Phase 2 — OpenTofu as the spine

Stand this up before any real workload.

1. Create a `tofu/` directory in the repo.
2. Configure remote state on the Synology (an S3-compatible endpoint such as MinIO)
   and turn on state encryption with a passphrase or KMS.
3. Add the Kubernetes and Helm providers, pinned to explicit versions.
4. Commit. From here on, nothing is hand-built in the cluster.

Verify: `tofu init` and `tofu plan` run clean against the cluster.

## Phase 3 — Storage (Synology)

1. In the Synology UI, enable iSCSI and NFS.
2. Install the Synology CSI driver into the cluster (via OpenTofu/Helm).
3. Define two storage classes: one iSCSI (block, for databases) and one NFS (file,
   for shared data).

Verify: a test PersistentVolumeClaim binds on each class.

## Phase 4 — First workload: the Gmail reader

The easiest real agent, and it teaches the secrets pattern.

1. Containerize the reader; it authenticates with an OAuth token, never a baked-in
   password.
2. Store the token in the cluster secret store; the pod pulls it at startup.
3. Declare the namespace, deployment and secret wiring in OpenTofu.
4. Schedule it as a CronJob.

Verify: the job runs, reads mail, and no credential is present in the image.

## Phase 5 — Registry and GitOps

1. Stand up a private registry on the Synology; push the Gmail-reader image there.
2. Install a GitOps controller (Argo CD or Flux) via OpenTofu.
3. Put application manifests in Git; let the controller reconcile them.

Division of labor: OpenTofu owns cluster plumbing and bootstraps the controller;
GitOps owns the apps. Never both on the same object.

## Phase 6 — Inference endpoint

1. Run the model on the Mac (Ollama or an MLX server), exposed on the network.
2. Make it survive a reboot. The models live in a disk image on an external drive, so
   the image has to mount before Ollama starts. Install the login agent that does both:

       cp scripts/com.robroy.ollamastorage.plist ~/Library/LaunchAgents/
       launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.robroy.ollamastorage.plist

3. Define a Kubernetes Service with a static endpoint pointing at the Mac.
4. Point one Python agent (the mail filter or ideascan) at that in-cluster address.

Verify: a pod reaches the model through the service name. Then reboot the Mac, log in,
and check that /tmp/ollamastorage.out ends in an ok line and that this answers:

    curl -s http://192.168.12.13:11434/api/version

## Phase 7 — Stateful: staging WordPress

1. MariaDB with its volume on the iSCSI storage class.
2. WordPress uploads on the NFS storage class; the WordPress container stays
   disposable.
3. All declared in OpenTofu or GitOps.

Verify: the pod can be deleted and rescheduled with no data loss.

## Phase 8 — Monitoring and NetSolver

1. Install Prometheus and Alertmanager.
2. Scrape node, pod and Mac inference metrics.
3. Point an Alertmanager webhook at the apns-push-relay pod, which pushes to
   NetSolver.

Verify: a test alert reaches the phone.

## Phase 9 — Security scanning

1. Add image scanning (Trivy or Grype) plus SBOM generation to the GitOps pipeline;
   fail the deploy on high-severity, fixable findings.
2. Run kube-bench against the CIS benchmark; close what it flags.
3. Add Falco for runtime monitoring.

Verify: a deliberately vulnerable image is blocked before it deploys.

## Phase 10 — Resilience

1. Snapshot the database and staging volumes on the Synology; replicate them to
   immutable cloud object storage.
2. Convert the Pis to diskless iSCSI boot.
3. Practice a full cluster upgrade and a rollback end to end.

Verify: restore a snapshot into an isolated namespace and confirm the data.

## Operational reference — democratic-csi iSCSI driver secret

The iSCSI driver (democratic-csi, see tofu/storage.tf) reads its DSM connection from a
hand-created Secret: democratic-csi-iscsi-config in the storage namespace, key
driver-config-file.yaml. The password is deliberately NOT in Git, tofu, or state. Its
source of truth is the password manager (the Synology k8s-csi user). This section
documents the structure so the Secret can be rebuilt from scratch; the password itself
is filled in from the password manager, never written here.

Template (BLUN is a DSM thin-provisioned block LUN). Always quote the password:
DSM passwords often contain special characters (: # @ ! % and so on) that unquoted
YAML misparses, which surfaces as DSM auth error 400 (no such account or incorrect
password) even when the credential is correct. Use single quotes instead if the
password itself contains a double-quote or backslash.

    driver: synology-iscsi
    httpConnection:
      protocol: http
      host: 192.168.12.155
      port: 5000
      username: k8s-csi
      password: "REDACTED"
      allowInsecure: true
      serialize: true
    synology:
      volume: /volume1
    iscsi:
      targetPortal: "192.168.12.155:3260"
      baseiqn: "iqn.2000-01.com.synology:k8s."
      lunTemplate:
        type: "BLUN"

Create or rebuild the Secret. Edit /tmp/driver-config.yaml in an editor (keeps the
password out of shell history), paste the template with the real password, then:

    kubectl -n storage create secret generic democratic-csi-iscsi-config --from-file=driver-config-file.yaml=/tmp/driver-config.yaml
    rm -f /tmp/driver-config.yaml

Rotate the password. Change it on the DSM k8s-csi user first, then re-apply the Secret in
place and restart the driver so it re-reads the file (the driver reads config only at
startup):

    kubectl -n storage create secret generic democratic-csi-iscsi-config --from-file=driver-config-file.yaml=/tmp/driver-config.yaml --dry-run=client -o yaml | kubectl apply -f -
    rm -f /tmp/driver-config.yaml
    kubectl -n storage rollout restart deploy,daemonset -l app.kubernetes.io/instance=democratic-csi-iscsi

Recover the current config from the live cluster (works only while the cluster exists, so
it is a convenience, not a DR backup):

    kubectl -n storage get secret democratic-csi-iscsi-config -o jsonpath="{.data.driver-config-file\.yaml}" | base64 -d

DR note: in a cluster rebuild the Secret dies with etcd. The recoverable pair is this
template plus the password in the password manager. The future SOPS/Vault brick makes an
encrypted secret committed to Git the source of truth and closes this gap.
