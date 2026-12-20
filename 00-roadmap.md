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

## Where it stands (2026-12-17)

- k3s cluster: server giga (.10), agents piusb (.11) and pirate (.12); Mac free (.13)
  as inference host and monitor. All static-IP, below the DHCP pool.
- Workload running: apache, a Deployment plus NodePort Service, multi-arch httpd
  spread across amd64 (giga) and arm64 (Pi).
- Node-down alerting via node-watch on the Mac.
- Ollama inference on the Mac.
- Documented: 01 install log, 02 runbook, 03 architecture, 04 troubleshooting,
  05 kubectl cheat sheet, 06 enterprise workloads, 07 pi netboot.
- Pi 3 (pirate) now boots hybrid: SD kernel, root on the NAS over NFS (see 07).

## Build roadmap (the right tools, in order)

Each tool is both a skill rep and a portfolio line. Security is woven through the whole
list, not bolted on at the end.

1. IaC (OpenTofu) — codify the cluster and the manifests applied by hand. The
   organizing spine everything else hangs on; start here. This also answers the parked
   IaC-vs-K8s question: codify what is already built, then grow it under version
   control.
2. Registry — a private registry or Docker Hub, for a real build, push, deploy loop
   instead of importing image tarballs. Multi-arch via buildx.
3. GitOps (Argo CD or Flux) — deploy from the HomeLab Git repo. The single clearest
   signal that a cluster is run as a real platform.
4. Storage (Synology, iSCSI and NFS via a CSI driver) — PersistentVolumeClaims for
   stateful workloads and for model and RAG data. Also underpins the Pi iSCSI boot
   below, so plan them together.
5. Observability (Prometheus and Grafana) — the full metrics stack on top of the
   existing metrics-server. Home for the NetSolver monitor idea.
6. Secrets — encryption at rest, external-secrets wired to the lab vault, nothing
   secret committed to Git.
7. Security pillar — woven through the steps above, plus a dedicated workstream. See
   the next section.
8. AI layer — in-cluster model serving or a gateway in front of the Mac Ollama, then
   deploy a Python agent (the dispatcher or the swarm controller) as a Deployment that
   calls it. The capstone that makes this an AI platform, not just a cluster.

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

## Next session

Start on IaC (OpenTofu): codify the cluster and the apache manifest, and bring the
HomeLab repo under version control as the source of truth.
