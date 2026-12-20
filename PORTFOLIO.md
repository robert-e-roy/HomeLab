# HomeLab — Portfolio Blurb and Resume Entry

## Blurb

Designed and built a self-hosted AI platform on a bare-metal Kubernetes cluster — fully
defined in infrastructure-as-code, observable, load-balanced, and secured — serving as
both a distributed-systems proof of capability and a reference architecture for
private-AI client engagements.

## Master resume addition

Self-Hosted AI Platform — Home Lab (Kubernetes · IaC · Private AI) — Personal project, 2026

Stack: k3s, OpenTofu, Ansible, Helm, MetalLB, Traefik, Prometheus/Grafana, NFS/Synology,
Ollama, Git/GitHub

- Built a four-node bare-metal k3s cluster across mixed architectures (x86-64 and ARM64),
  running multi-arch workloads with demonstrated pod- and node-level failover.
- Codified the entire platform as infrastructure-as-code in OpenTofu — Helm releases,
  CRDs, and brownfield import — with a clean Ansible/OpenTofu split for OS-level versus
  cluster-level configuration.
- Implemented bare-metal load balancing and layer-7 ingress with MetalLB and Traefik,
  consolidating services behind host-based routing on a single virtual IP.
- Delivered dynamic, NAS-backed persistent storage (NFS dynamic provisioner,
  ReadWriteMany shared volumes) and persistent Prometheus/Grafana/Alertmanager
  observability that survives node rebuilds.
- Stood up a self-hosted LLM inference tier (Ollama) exposed cluster-wide, letting
  in-cluster workloads run tool-capable models — the foundation for a private-AI agent
  platform.
- Enforced secrets hygiene (gitleaks pre-commit gate, no secrets in Git) and maintained
  the build as docs-as-code (install log, runbook, architecture, troubleshooting,
  storage, networking).

## Notes on use

- Tightest high-impact four bullets for a space-constrained resume: cluster, IaC,
  networking, AI tier (1, 2, 3, 5). Storage/observability and security are first to
  merge or cut.
- Framed as a personal project, but every bullet is contract-transferable — the
  six-month platform engagement delivered in miniature.
