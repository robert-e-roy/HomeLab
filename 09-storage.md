# Storage (NAS-backed dynamic volumes)

How persistent storage works in the cluster: a Synology NAS exported over NFS, with a
dynamic provisioner so any workload can request durable space just by asking for a PVC.
This replaced having no persistence at all, where pods lost state on every restart.

Two NAS-backed tiers now, both dynamically provisioned: NFS (nfs-client) for shared
files, and iSCSI block (synology-iscsi) for the single-writer block devices databases
need. The NFS story comes first below, the iSCSI story after it.

## Topology

- Synology NAS at 192.168.12.155, shared folder exported over NFS as /volume1/k8s,
  allowed to the node subnet 192.168.12.0/24.
- Provisioner nfs-subdir-external-provisioner running in the cluster (namespace storage,
  pinned to giga via nodeSelector amd64).
- StorageClass nfs-client, set as the cluster default.

## Synology setup (one time, console only)

1. Control Panel -> File Services -> enable NFS.
2. Create a shared folder (k8s), path /volume1/k8s.
3. Edit the folder -> NFS Permissions -> add a rule for 192.168.12.0/24, read-write,
   with squash mapped so root is allowed (the no-root-squash equivalent). The mount path
   shown at the bottom of that dialog is the path to use in PVs (/volume1/k8s).

## Provisioner (tofu/storage.tf)

helm_release nfs-subdir-external-provisioner, chart 4.0.18, namespace storage. Key
values:

- nfs.server 192.168.12.155, nfs.path /volume1/k8s
- storageClass.name nfs-client, defaultClass true
- storageClass.archiveOnDelete true (a deleted PVC subdir is renamed with an archived-
  prefix, not erased)
- nodeSelector kubernetes.io/arch amd64 (keep it off the 1 GB Pis)

### Default StorageClass

k3s ships local-path as its default. Two defaults is ambiguous, so local-path was
demoted:

   kubectl patch storageclass local-path -p "{\"metadata\":{\"annotations\":{\"storageclass.kubernetes.io/is-default-class\":\"false\"}}}"

The result is a two-tier story:

- nfs-client (default): durable, NAS-backed, ReadWriteMany capable, expandable. Any PVC
  that names no class lands here.
- local-path: fast node-local scratch, on request only (storageClassName local-path).
  Not durable, single-node.

## Using it

A PVC with no storageClassName gets nfs-client automatically, and the provisioner
creates a subdirectory on the NAS named <namespace>-<pvc>-<pv-uuid>. Name
storageClassName local-path for throwaway fast storage instead.

## What is on NAS storage now

- Monitoring (tofu/monitoring.tf): prometheus 20Gi, grafana 5Gi, alertmanager 2Gi, all
  on nfs-client. Metrics, dashboards and the Grafana admin password now survive a giga
  rebuild. See 04-troubleshooting.md for the Grafana password note.
- Apache (tofu/apache.tf): web content on a ReadWriteMany PVC, shared by both replicas,
  seeded once from the apache-content ConfigMap by an initContainer (copy-if-absent).
  Editing index.html on the NAS updates both replicas live, with no redeploy.

## Gotchas

- Run NAS-side commands on the NAS, not the Mac. /volume1 exists only on the Synology,
  so ls /volume1/k8s on free returns No such file or directory. Use
  ssh robroy@192.168.12.155 "ls -l /volume1/k8s/".
- File ownership. The provisioner creates subdirs world-writable (0777), so container
  UIDs can write (grafana writes as 472). But files the root initContainer seeds are
  root:root 0644, so editing them on the NAS as robroy needs sudo (or a one-time chown).
- archiveOnDelete. Deleting a PVC does not free NAS space; the subdir is renamed with an
  archived- prefix. Sweep those by hand when you want the space back.
- The apache-content ConfigMap is still imperative (not in tofu). It is only the seed
  source, used when the PVC is empty, so losing it does not affect an already-seeded
  volume, but folding it into git is a pending tidy.

## iSCSI block storage (Synology CSI)

Added 2026-12-22. NFS is right for shared files but wrong for databases: write locking
and fsync over NFS go flaky and Postgres can corrupt or crawl. iSCSI hands a pod a raw
block device — it shows up as /dev/sdX, formatted ext4, mounted by one pod at a time —
which is exactly what a database wants. This is the block tier under the coming
CloudNativePG brick.

### Driver choice (the hard-won part)

- democratic-csi (the common community driver) does NOT work against DSM 7.4. It
  authenticates fine over http://192.168.12.155:5000 and creates the LUN, but fails to
  create the iSCSI target (DSM API error 18990702) on every attempt, clean slate
  included. A driver/DSM-version incompatibility, not a config error, so it was
  abandoned. The DS1520+ caps near 128 targets, so the model limit was ruled out.
- Synology native synology-csi is the one that works. Pinned to v1.3.1 — that is the
  newest image actually published on Docker Hub (tagged latest, 2026-08-05). The repo
  tags a v1.4.1 but never pushed it, so the chart default ImagePullBackOffs; always
  deploy the v1.3.1 git tag.

### Install (the one piece outside tofu)

The native driver has no hosted Helm chart, so it is installed from its own repo script.
That makes it the only part of the stack living outside tofu — noted here so a rebuild
does not surprise you:

   git clone https://github.com/SynologyOpenSource/synology-csi ~/Projects/synology-csi
   cd ~/Projects/synology-csi && git checkout v1.3.1
   edit config/client-info.yml (see below), gitignored
   ./scripts/deploy.sh install --basic

It runs in namespace synology-csi: a controller StatefulSet (the provisioner) and a node
DaemonSet (the attach and mount agent) on all four nodes. The image is multi-arch, so the
node pods run on the arm64 Pis too.

### client-info.yml (the DSM credential)

One client, the k8s-csi DSM account, over plain HTTP:

   clients:
     - host: 192.168.12.155
       port: 5000
       https: false
       username: k8s-csi
       password: "CLEAN_ALPHANUMERIC"

Held only in the k8s Secret client-info-secret (and a password manager), never in git.
deploy.sh creates the Secret from this file but will NOT update an existing one, so after
any edit you must delete and recreate it, then restart the pods (see gotchas).

### StorageClass (tofu-managed)

The script also creates a bare synology-iscsi-storage class with no parameters, which
cannot provision (CreateVolume gets no dsm or location, failing "Couldn't find any host
available to create Volume"). The real class is in tofu/storage.tf as synology-iscsi with
explicit parameters: dsm 192.168.12.155, location /volume1, fsType ext4, protocol iscsi,
reclaimPolicy Delete, allowVolumeExpansion true. Use synology-iscsi; the bare
synology-iscsi-storage class can be deleted.

### Gotchas (each one cost time)

- Restart BOTH the controller and the node DaemonSet after fixing the Secret. The driver
  reads client-info at startup. Fixing the Secret and restarting only the controller got
  the LUN created but the mount failed "Volume not found", because the node pods still
  held the old config: rollout restart statefulset synology-csi-controller AND daemonset
  synology-csi-node, both in namespace synology-csi.
- The DSM host IP typo. client-info pointing at 192.168.1.155 (dropped the 2) gives an
  i/o timeout, not a refusal — a timeout means a wrong or unreachable IP; a connection
  refused would mean a wrong port. It is 192.168.12.155.
- Port 5000 is HTTP and correct here (https false). 5001 is the HTTPS port; switch only
  with https true and insecureSkipVerify true, and only if 5000 ever refuses.
- A LUN carries two identities: its name (k8s-csi-pvc-PVUUID, after the PV) and an
  internal DSM UUID (the volume handle the node mounts by). The node looking up the UUID
  to find a differently-named LUN is normal, not a mismatch.

### Verify iSCSI (what a working block volume looks like)

A PVC on synology-iscsi binds, a LUN and target appear in SAN Manager, and inside the
pod the volume is a local block device:

   kubectl exec POD -- df -h /MOUNT     shows  /dev/sdc  973M  ext4  rw  /data
   kubectl exec POD -- ls -la /MOUNT    shows  lost+found (freshly mkfs.ext4-d)
   writing a file in the pod and reading it back confirms the round-trip live

## Verify

   kubectl get storageclass
   kubectl -n storage get pods -o wide
   kubectl get pvc -A
   ssh robroy@192.168.12.155 "ls -l /volume1/k8s/"

## Related

- 03-architecture.md (nodes and the NAS role)
- 04-troubleshooting.md (Grafana password on a distroless image)
- 00-roadmap.md (storage brick)
