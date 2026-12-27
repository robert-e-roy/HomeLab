# HomeLab Roadmap

Two goals in one build. Grow the home lab into a secure, self-hosted AI platform, and
use that build as the proof-of-capability for AI-platform contracting. The lab is both
the training ground and the portfolio.

## End view (the why)

- Career north star: secure self-hosted AI platform engineering on Kubernetes. The
  lane where decades of DevOps, release engineering and DR depth meet AI, sharpened by
  security and data privacy, which is the main reason companies self-host AI at all.
- The home lab is a scale model of exactly what a 6-month platform contract delivers,
  and the artifact that proves the capability in an interview.
- Target engagement shape: an IaC-defined, GitOps-deployed, observable, hardened,
  self-hosted AI platform running real agents.

## Where it stands (2026-12-22)

- k3s cluster: server giga (.10), agents piusb (.11), pirate (.12), pinode (.14); Mac
  free (.13) as inference host and ops workstation. All static-IP, below the DHCP pool.
- IaC: cluster and workloads codified in OpenTofu (tofu/), repo under git and on GitHub.
  Ansible owns node and OS config; tofu owns cluster resources (clean split).
- Storage: two NAS-backed tiers, both dynamically provisioned — NFS (nfs-client, the
  default) for shared files, and iSCSI block (synology-iscsi) via the native Synology
  CSI driver for the single-writer block devices databases need; local-path kept as
  fast node-local scratch (see 09).
- Observability: kube-prometheus-stack (Prometheus, Grafana, Alertmanager), all on
  NAS-backed PVCs so metrics, dashboards and the Grafana password survive a rebuild.
- Load balancing: MetalLB in L2 mode, pool .90-.99; traefik on .90, apache on .91.
  k3s ServiceLB disabled (see 10).
- Workload: apache, a Deployment plus LoadBalancer Service, multi-arch httpd spread
  across amd64 (giga) and arm64 (Pis), content on a shared ReadWriteMany NAS volume
  seeded from a ConfigMap. Pod and node failover both demonstrated.
- Ollama inference on the Mac, models on an external volume, exposed in-cluster as
  ollama.ai (see 08, 09).
- Node-down alerting via node-watch on the Mac.
- Documented: 01 install log, 02 runbook, 03 architecture, 04 troubleshooting,
  05 kubectl cheat sheet, 06 enterprise workloads, 07 pi netboot, 08 ops workstation,
  09 storage, 10 networking.

## Build roadmap (the right tools, in order)

Each tool is both a skill rep and a portfolio line. Security is woven through the whole
list, not bolted on at the end.

1. IaC (OpenTofu) — DONE (2026-12-20). Cluster and the hand-applied manifests codified
   in tofu/, repo under version control. Answered the parked IaC-vs-K8s question:
   codify what is already built, then grow it under version control.
2. Registry — DONE (2026-12-27). Self-hosted registry:2 in-cluster on the MetalLB VIP
   192.168.12.92:5000 as registry.homelab.local, TLS (self-signed CA) + htpasswd auth,
   blobs on an nfs-client PVC. Nodes trust it via /etc/rancher/k3s/registries.yaml
   written by ansible/playbooks/registry.yml. Proven end to end: pushed from the Mac
   over TLS + auth and pulled on an arm64 node. Secrets (TLS cert, htpasswd) created out
   of band, never in git. Config: manifests/registry/registry.yaml. Next: buildx multi-
   arch images and rebake the agents off ConfigMaps once GitOps lands.
3. GitOps (Argo CD or Flux) — deploy from the HomeLab Git repo. The single clearest
   signal that a cluster is run as a real platform.
4. Storage (Synology NFS and iSCSI) — DONE. NFS dynamic provisioning (2026-12-20):
   nfs-subdir provisioner, nfs-client default class, PVCs backing monitoring and apache.
   iSCSI block (2026-12-22): native synology-csi v1.3.1 driver, synology-iscsi class, a
   LUN provisioned, formatted ext4 and mounted into a pod end to end — the block tier
   for the database brick (see 09).
5. Observability (Prometheus and Grafana) — DONE (2026-12-20). Full kube-prometheus
   stack, persisted on NAS storage. Still open: wire
   Alertmanager to the NetSolver push relay.
6. Secrets — encryption at rest, external-secrets wired to the lab vault, nothing
   secret committed to Git.
7. Security pillar — woven through the steps above, plus a dedicated workstream. See
   the next section.
8. AI layer — in-cluster model serving or a gateway in front of the Mac Ollama, then
   deploy a Python agent (the dispatcher or the swarm controller) as a Deployment that
   calls it. The capstone that makes this an AI platform, not just a cluster.

Networking (MetalLB) — DONE (2026-12-20). Not a numbered brick originally, but the
foundation for the rest: L2 load balancing, pool .90-.99, real VIPs for apache and
traefik, pod and node failover proven (see 10). Traefik ingress now routes apache and grafana by hostname on the single .90 VIP
(see 10), so apps share one IP instead of spending one each.

## Security pillar (the differentiator)

Secure by construction, not bolted on. Some of it bakes into earlier steps (non-root
images when containerizing, secrets when adding them); the dedicated workstream is:

- RBAC — least privilege for users and service accounts.
- NetworkPolicies — default-deny, segment namespaces so a pod cannot reach everything.
- Secrets — encryption at rest, external-secrets, no secrets in Git (the reason the
  k3s join token was redacted from the install log).
- Supply chain — image scanning (Trivy), signed images (cosign and sigstore), and an
  admission controller (Kyverno or OPA Gatekeeper) that refuses unsigned or unscanned
  images.
- Pod hardening — non-root, read-only root filesystem, dropped capabilities,
  restricted Pod Security Standards.
- AI-specific — authentication on the inference endpoint (do not leave Ollama open on
  the LAN), prompt-injection guardrails at the app layer, and data-privacy handling
  for RAG (the local-anonymize then cloud idea).

This is where decades of patching, backup and DR, and the recent supply-chain
threat-modeling actually bank into a sellable skill.

## Home-lab infrastructure improvements (outside the platform stack)

- Get the Pis off SD-card wear by moving their root filesystem to the Synology.
  - Pi 3s (pirate .12, pinode .14): both done 2026-12-19 via hybrid NFS-root, SD boots
    the kernel, root mounts over NFS, containerd overlay carved onto the SD ext4
    because overlayfs cannot run on NFS, static IP set in the kernel cmdline (not nmcli
    alone, which fights the NFS mount). Pure ROM netboot was tried and abandoned, the
    3B boot ROM is too buggy. pinode joined fresh as a 3rd worker. Full procedure and
    the hard-won gotchas in 07-pi-netboot.md.
  - Pi 5 (piusb): different, better path when wanted, the Pi 5 has a real EEPROM
    bootloader and can netboot or boot from USB/NVMe reliably, unlike the 3B.
  - Synergy: the NFS-root sits on the same Synology that serves the storage pillar
    (step 4 above).

## Queued bricks (added 2026-12-20)

- iSCSI block storage — DONE (2026-12-22). The block tier under the database brick: a
  pod gets a raw block device (shows as /dev/sdX, ext4, one writer at a time) instead of
  shared NFS, which databases need. Came in as a second StorageClass (synology-iscsi)
  alongside nfs-client, same dynamic provisioning. Landed on the native synology-csi
  v1.3.1 driver after the community democratic-csi driver proved unable to create iSCSI
  targets on DSM 7.4; full driver choice, install and gotchas in 09. Unblocks
  CloudNativePG.
- Replicated database (CloudNativePG) - DONE (2026-12-27). Postgres primary + one
  streaming replica via the CloudNativePG operator (chart 0.30.0, appVersion 1.31.0).
  CloudNativePG manages the instance pods and PVCs directly - it does NOT use
  StatefulSets. Shape: 2 instances spread across giga (amd64, 16G) and piusb (Pi 5,
  arm64, 8G) by required pod anti-affinity so the replica cannot stack on the primary;
  the 1G Pi 3Bs are excluded (too small), and CloudNativePG operand images are multi-
  arch so the arm64 Pi 5 runs it fine. PVCs on synology-iscsi; piusb reused its open-
  iscsi from the Galera brick. Validated: deleting the primary (pg-1 on giga) made the
  operator promote the replica (pg-2 on piusb) to primary within seconds, then rebuild
  pg-1 as the new replica and return to 2/2 healthy. Completes the read-replica rung of
  the ecommerce reference architecture (06-enterprise-workloads.md). First brick shipped
  through the PR + CI gate. Config: tofu/cloudnativepg.tf (operator) + manifests/pg-
  cluster.yaml (Cluster CR); psql client in manifests/pg-client.yaml.
- Redis (config ready, not deployed): manifests/redis/redis.yaml — a DaemonSet
  running one independent redis per node, validated multi-arch on giga (amd64) and all
  three Pis (arm64), then torn down. Kept as a reusable base. For real shared use, swap
  the DaemonSet for a single instance (Deployment, replicas 1) behind a MetalLB
  LoadBalancer VIP, with requirepass from a Secret — an unauthenticated Redis on a
  routable LAN IP is a soft target. MongoDB was ruled out for the Pis: 5.0+ needs
  ARMv8.2-A, so it runs only on the Pi 5 (Cortex-A76), never the ARMv8.0-A Pi 3Bs.
- MariaDB Galera — DONE (2026-12-23). 3-node synchronous multi-primary via the
  mariadb-operator (26.10.2) — same operator pattern as CloudNativePG but a different
  engine and a different replication model: synchronous multi-primary, every node
  writable, vs the Postgres async replica. Nodes giga (16G) + piusb (8G) + pinode (1G
  Pi 3B) for odd quorum; data on synology-iscsi PVCs; memory tuned to fit the 1G Pi
  (shared pod spec, so the big boxes just idle under the cap). Validated: a write on
  one node was instantly readable on the arm64 Pi member, and a chaos test (delete the
  pinode pod) held quorum at 2/3 with writes continuing, then the member auto-rejoined
  via IST (PVC persists, so incremental not full SST). Config: tofu/mariadb-operator.tf
  + manifests/mariadb/mariadb-galera.yaml. Why 3 not 4: even-node Galera buys no extra
  fault tolerance and raises split-brain risk. Pi-node prereq: open-iscsi via
  ansible/playbooks/iscsi.yml so its block PVC can mount.
  - Integration example — WordPress (manifests/wordpress/wordpress.yaml) runs the
    whole stack end to end: pod on giga, database on mariadb-galera via the primary
    service (single writer, to avoid multi-primary write conflicts), files on
    nfs-client, reached through Traefik ingress at wordpress.homelab.local on the .90
    VIP. The database, user and grant are created declaratively with the operator
    Database/User/Grant CRs. The wordpress-db Secret is made out-of-band (kubectl
    create secret, kept out of git), so a rebuild runs that step first — recipe in
    the manifest header. Proves the storage, database and networking bricks compose
    into a working app.
- GPU inference platform: replace Ollama with vLLM (or TGI) on a GPU node for real
  continuous batching; add a LiteLLM gateway presenting one OpenAI-compatible API over
  local and cloud models; autoscale replicas on GPU and queue-depth metrics; surface
  TTFT and tokens/sec in Grafana. Refines the step-8 AI layer into a real inference
  platform.

- AI governance layer (the private-AI safety controls — the fastest-growing slice of
  AI budgets, climbing toward 8-12 percent in 2026). The platform underneath is already
  built (self-hosted, secrets gate, private in-cluster inference path), so these are the
  controls that bolt on top of it:
  - Auth on the inference endpoint: require a credential to call Ollama/vLLM; today
    anything on the LAN can hit it unauthenticated.
  - Audit trail: log each prompt and response (who or what asked, what was asked, what
    came back) for review and governance.
  - Guardrail gateway: a layer in front of the model defending against prompt injection
    and data leakage.

- Patching and updates, with a validation gate (never patch unvalidated) — split the
  same way as everything else:
  - OS (Ansible): unattended nightly security updates; a rolling playbook that drains
    a node, patches, reboots, waits for healthy, then moves to the next (Kured can
    drive the reboots). Snapshot the Pi NFS-root on the NAS before patching for a
    known-good rollback.
  - k3s: the system-upgrade-controller for cluster version upgrades (also clears the
    pinode version skew).
  - Apps (after GitOps): Renovate opens a PR on each new chart or image version;
    merging rolls it out.
  - Validation (required): canary first — patch pinode alone, then a smoke test (pods
    return, Apache answers, the cluster still reaches Ollama, no new Prometheus
    alerts); only on pass does the rollout continue, otherwise it stops and alerts.
    Apps land in a staging namespace and must pass health checks before promotion;
    GitOps revert is the rollback.
- Progressive delivery (canary) — the validation mechanism the patching gate relies
  on, and buildable today. Traefik can weight-split traffic between two services, so a
  patched WordPress goes in behind the old one at 90/10, then widens 10 -> 25 -> 100
  while error rate and latency are watched, with an instant swing back if anything
  degrades. The automated form uses Argo Rollouts or Flagger, which read the Prometheus
  metrics and roll back on their own. Traffic mirroring is the cousin: copy live
  requests to the new version and discard its responses, testing it on real load with
  no user impact. Why it matters: a security patch is still a change, and changes cause
  outages (the CrowdStrike lesson) — this is how you ship the fix without taking the
  site down. Pairs directly with the patching brick above.
- Identity brick (single sign-on with passkeys) — the identity-as-perimeter layer,
  and the ground the governance bricks stand on. Stand up an OIDC provider (Keycloak
  or similar) on the cluster with WebAuthn/passkeys enabled, then put single sign-on
  in front of the apps already running (Grafana, WordPress, the Traefik dashboard) so
  one passkey logs into all of them. Why it matters: most of the year's breaches trace
  to stolen or reused passwords, and passkeys remove the shared secret entirely —
  public-key auth, phishing-resistant, nothing worth stealing server-side. This is the
  "who is allowed to call what" half of the governance layer (auth on the inference
  endpoint, audit trail, guardrails), made real. Converge on the standard (FIDO2/
  WebAuthn, OAuth/OIDC); keep the implementation yours.
- AI agents on local inference — DONE (2026-12-24), first agents. Two workloads run
  in-cluster against the free.local Ollama via the ollama.ai service (namespace ai):
  ask-agent (a stdlib HTTP agent behind Traefik at ask.homelab.local) and
  alert-summarizer (a CronJob that digests Prometheus firing alerts through the model).
  Both ride the stock python image with code in a ConfigMap, so no registry yet —
  rebake as signed images once the registry and GitOps bricks land. This opens step 8,
  the AI layer. Next: the endpoint is unauthenticated, so the identity brick and the
  governance layer (auth, audit, guardrails) go in front of it. Config in
  manifests/agents/.
- Secured private RAG over CorpusKit corpora — the capstone; design doc written. An
  identity-gated Q&A service: passkey login (Keycloak), per-corpus access by group, a
  RAG agent retrieving from pgvector on CloudNativePG and answering via the free.local
  Ollama, with the CorpusKit invisibility boundary enforced on what is displayed.
  Corpora load pre-embedded (all-MiniLM-L6-v2, 384-dim); queries embed via Ollama
  all-minilm to match. Build and demo on the 25 public-domain corpora at
  robroy.online/corpuskitreader/catalog; the real payoff is the sensitive corpora that
  are not public. Fuses the identity, governance, and AI-agent bricks into one system.
  Full design doc: https://claude.ai/artifact/QYvM8czfV8qHWrcmP2UHDn
- PR workflow + CI validation gate (added 2026-12-24) - the delivery discipline,
  buildable today and good practice to adopt before GitOps. Every change goes on a
  branch and into main through a pull request that closes its issue (Closes #N moves
  the board card); main is branch-protected so a PR plus green checks are required to
  merge, with self-merge fine for a solo repo. CI in .github/workflows/validate.yml
  runs tofu fmt and validate, yamllint and kubeconform over manifests/, and shellcheck
  over the scripts - turning never apply unvalidated into an enforced gate that catches
  CRD field-name and yaml errors on the branch before they reach the cluster. Underpins
  GitOps (step 3) and the patching/canary gate: once Argo or Flux deploys from main, the
  PR plus CI is what stops a bad commit from auto-deploying. Portfolio value: a clean
  branch-PR-checks-merge history is the visible proof of platform discipline.

## Next session

GitOps (step 3): Argo CD or Flux deploying from the repo - the clearest platform signal,
and what lets the AI agents move from ConfigMap-mounted code to signed images built in CI
and pulled from the new registry. After that the identity brick (Keycloak OIDC + passkeys)
unblocks the governance layer and the secured-RAG capstone. Minor tidy still open: fold
the imperative apache-content ConfigMap into tofu so the page content is version-controlled
too, and delete the bare synology-iscsi-storage class the driver script created (the real
one is tofu-managed, see 09).
