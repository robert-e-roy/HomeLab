# Storage (NAS-backed dynamic volumes)

How persistent storage works in the cluster: a Synology NAS exported over NFS, with a
dynamic provisioner so any workload can request durable space just by asking for a PVC.
This replaced having no persistence at all, where pods lost state on every restart.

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

## Verify

   kubectl get storageclass
   kubectl -n storage get pods -o wide
   kubectl get pvc -A
   ssh robroy@192.168.12.155 "ls -l /volume1/k8s/"

## Related

- 03-architecture.md (nodes and the NAS role)
- 04-troubleshooting.md (Grafana password on a distroless image)
- 00-roadmap.md (storage brick)
