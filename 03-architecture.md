# Home Lab Architecture (AD)

The architecture document: the design and the decisions. Pairs with `02-runbook.md`
(how to stand it up cleanly) and `01-install-log.md` (what was actually done, with
the rough edges).

## Overview

A real private-AI stack built from four kinds of machine, all on 10GbE wired. The
Mac Mini serves an open model and is also the ops workstation the stack is run from; a small Linux box is the
control plane and gateway; a mix of Raspberry Pis (one Pi 5, two Pi 3s) runs light, always-on work; and
a Synology NAS holds all state and backups. Kubernetes orchestrates everything
except the model, which lives on the Mac and is called over the network as if it
were a GPU node. It is the same architecture you would sell a client, in miniature,
and every piece earns its keep by running something you actually use.

See `stack-diagram.png` for the current topology at a glance.

## Organizing principle: infrastructure as code

OpenTofu is the spine, not a gap to patch later. The cluster add-ons, the Synology
volumes, the cloud relay and the secrets are all declared in version-controlled
files that OpenTofu makes real. That is what ties every other piece together: the
lab is rebuildable from code (the write-ring applied to infrastructure), every
change is a reviewable pull request, and "here is my environment, as code" is the
artifact you show a client. OpenTofu is favored over Terraform for its open-source
MPL 2.0 license and community governance.

Bootstrap order: install the cluster itself by hand once (k3s), then stand up
OpenTofu immediately as the second step, with remote state on the NAS and state
encryption on. From the first workload onward, everything is an OpenTofu change.

## Nodes and roles

| Machine | Role | In Kubernetes? |
| --- | --- | --- |
| free (Mac Mini, .13) | Ops workstation and inference host: runs kubectl, OpenTofu, Ansible and node-watch, and serves one open model (Ollama or MLX) | No, outside the cluster |
| giga (Linux, .10) | Control-plane and API gateway; amd64; Python pipelines as jobs; vector store | Control-plane node |
| piusb (Pi 5, .11) | General arm64 worker; SD boot | Worker node |
| pirate (Pi 3, .12) | Light, always-on arm64 worker; NFS-root (hybrid netboot) | Worker node |
| pinode (Pi 3, .14) | Light, always-on arm64 worker; NFS-root (hybrid netboot) | Worker node |
| Synology NAS (.155) | Storage backend: NFS roots for the Pi 3s, block and file volumes, private registry, snapshots | No, storage backend |

free stays outside the cluster, wearing two hats: the ops workstation the stack is
run from (kubectl, OpenTofu, Ansible, node-watch) and the inference host the cluster
calls over the network. Do not call it a control node, that is giga's role.
Everything in the cluster is a pod the scheduler can restart and move; with 10GbE
wired, the Mac being separate is invisible in practice.

## Scheduling and node roles

- giga (control plane) is schedulable. k3s leaves the server node untainted, so it
  runs workloads by default, unlike kubeadm which taints the control plane. giga is
  the strongest node and the only amd64 one, so it is the home for heavier and
  amd64-only workloads.
- Two architecture classes: giga is amd64; piusb, pirate and pinode are arm64. Prefer
  multi-arch images so a pod can run anywhere. Pin by architecture only when an image
  is single-arch:

```
nodeSelector:
  kubernetes.io/arch: amd64
```

- piusb (Pi 5, 8GB) takes general arm64 work. pirate (Pi 3, 1GB) is for light,
  always-on work only; label or taint it so heavy pods avoid it.
- Protect the control plane: set resource requests and limits on workloads scheduled
  on giga, and optionally reserve headroom with the k3s kube-reserved and
  system-reserved flags, so a runaway pod cannot starve the API server and datastore.

## Image registries

- Default registry is Docker Hub. An unqualified name like traefik/whoami expands to
  docker.io/traefik/whoami. Qualify the name to use another: ghcr.io for GitHub, or
  the Synology private registry once it is up.
- Each node pulls independently through its own containerd and caches locally.
  Docker Hub serves the matching architecture from the multi-arch manifest (amd64 to
  giga, arm64 to the Pis). This is the mechanism behind the mixed-arch behavior.
- Per-node registry config lives at /etc/rancher/k3s/registries.yaml. That is where
  the private Synology registry and a Docker Hub pull-through mirror are configured.
- Docker Hub rate-limits anonymous pulls, and a multi-node cluster pulling
  independently reaches the limit faster than a single host would. A concrete reason
  the private registry pillar matters: local pulls, no outside dependency, no limit.

## Storage

- iSCSI (block) for databases: a raw volume, one node at a time, so MariaDB gets a
  real block device.
- NFS (file) for shared files: WordPress uploads, staging source, anything many
  pods read at once.
- Synology CSI driver so the cluster provisions volumes on demand.
- Redundant array across the five disks: this box holds the databases and the only
  copy of staging state.

## Workloads

Agents are the point of the cluster; it is their home. See `workload-inventory`
below for the containerizing list.

Two staging sites teach the core patterns:
- Staging preview (stateless): a plain PHP server previewing HTML/PHP before pushing
  to robroy.online. Source on NFS, container holds no state.
- Staging WordPress (stateful): MariaDB on iSCSI, uploads on NFS, container
  disposable. First stateful workload.

Push-to-production flow: edit, sync to NAS, cluster serves the preview, check,
promote to the live site.

### Workload inventory

| Agent | Trigger | Storage | Calls the Mac model? | Notes |
| --- | --- | --- | --- | --- |
| Gmail reader | Scheduled | Mailbox; local state on NFS | For classification | First agent to containerize. OAuth token from the secrets manager, not baked in. Ingestion front end for the mail filter. |
| Mail agent | Scheduled | IMAP mailbox; local state on NFS | Yes | On the Mac now. Confirm whether same as the email pipeline. |
| Email pipeline (organize.py) | Scheduled | IMAP mailbox; local files | To confirm | Self-sufficient Python/IMAP organizer. |
| Document analysis (sum_doc.py / ollama.py) | On-demand or batch | Document files on NFS | Yes, via Ollama | Already calls a local model. |
| workflow-agent | On-demand | Local files and mail | Yes | Compiles a described workflow into vetted steps. |
| ideascan | On-demand | Rubric sheet; results; web | Yes | App-idea scorer CLI; a service you trigger. |
| JobVetter | On-demand or event | Resumes; listings | Yes | Checks whether a listing is real and matches resumes. |
| Job-board collector | Scheduled, every few hours | Listings on the NAS | No | Feeds JobVetter; kept separate so a board-layout change breaks only the collector. |

## Platform services

- GitOps (Argo or Flux): Git holds the desired state; the controller makes the
  cluster match; a rebuilt node heals to Git. OpenTofu provisions the plumbing and
  bootstraps the GitOps controller; GitOps then manages the apps. Do not have both
  manage the same objects.
- Private registry on the Synology: build an image, push it to the NAS, the cluster
  pulls locally, no outside dependency.
- Mac inference endpoint: represent the Mac inside the cluster as a service with a
  normal in-cluster address, so pods do not care the model runs off-cluster.
  Repoint it the day a real GPU node arrives.

## Monitoring: NetSolver

The monitor is part of the system it watches. Prometheus scrapes the nodes, pods
and the Mac inference load; Alertmanager fires a webhook at the netsolver push
server (apns-push-relay) running as a pod; that relays an APNs push to the NetSolver
iOS app. Shows node health, pod status, Mac model load, staging deploy status, and
whether the nightly Synology snapshot completed.

AI and ML features, easiest first:
- Anomaly detection: learns the lab normal rhythm instead of fixed thresholds.
- Forecasting: warns before a wall (NAS filling, node memory creeping).
- Correlation: ties a spike to a deploy or job elsewhere.
- Natural-language query: ask "why did staging get slow last night" and it reasons
  over the metrics using the Mac model.

## Cloud layer (hybrid)

Private data and inference stay home; the cloud handles reach, overflow and offsite
copies. Start on the GCP free trial.
- Reachability: an always-on public address. The push relay on Cloud Run takes
  webhooks and delivers alerts even when home internet drops. First cloud build.
- Burst capacity: rent a big GPU by the hour for a fine-tune or a bigger model, then
  shut it off.
- Offsite backup: replicate Synology snapshots to cloud object storage with an
  immutable lock.

## Resilience and backups

- Write-ring backups: Synology snapshots replicated to immutable storage.
- Diskless Pis: boot from iSCSI off the Synology; a dead Pi is a swap-in.
- Worker redundancy and optional HA control plane across the three Pis.
- GitOps as the config write-ring: the running state cannot drift from Git silently.

## Upgrade and version management

A first-class skill, spanning the whole ladder: OS patching, OS upgrades, toolchain
upgrades, and up through the cluster, the CSI driver, the database, the OpenTofu
providers and the Python dependencies, each on its own release clock. Kubernetes is
unforgiving: control plane one minor version at a time, nodes must not lead it,
deprecated APIs vanish between versions. Infrastructure as code makes upgrades a
reviewed, testable, roll-back-able change.

Practice exercise: a full cluster upgrade and rollback end to end, with a
deprecated-API check first.

## Security pillar

The lab watches itself for the things studied this season, and it is the demo of the
whole security pitch: build integrity, scanning, and audit, running at home.
- Scan images before deploy: Trivy or Grype plus SBOMs, so a vulnerable container
  never lands in the cluster.
- Check cluster config: kube-bench against the CIS benchmark, plus policy scanning
  for the RBAC and network-policy gaps.
- Watch the running cluster: Falco for odd behavior.
- Ride the GitOps pipeline: a scan runs on every change and blocks the bad ones.

## Build order

1. Bootstrap the cluster by hand once (k3s). Substrate, done once.
2. Stand up OpenTofu, remote state on the NAS, state encryption on. The spine.
3. First OpenTofu-managed workload: the Gmail reader, its namespace, its secret
   wiring.
4. Private registry on the Synology; push images there.
5. Add the GitOps controller (Argo or Flux); put deploys under Git.
6. Represent the Mac as an in-cluster inference endpoint; point one Python tool at it.
7. Staging WordPress: MariaDB on iSCSI, uploads on NFS. First stateful workload.
8. Diskless-boot the Pi pool; grow to a worker pool, optional HA control plane.
9. Prometheus and Alertmanager; wire alerts through apns-push-relay to NetSolver.
10. Security scanning on the GitOps pipeline; then the NetSolver AI features.

## Gaps to close deliberately (learning roadmap)

- Stateful database with failover (replication and automatic failover).
- Ingress and TLS certificates.
- In-cluster security and policy (network policies, RBAC, pod security).
- Autoscaling and resource limits.
