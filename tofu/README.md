# OpenTofu — HomeLab

Declarative desired state for the cluster. Node and OS config stay in ansible/.

## What this manages

- Kubernetes resources and Helm releases on the k3s cluster.
- Not the bare-metal machines, there is no cloud API for them, that stays Ansible
  plus the Pi netboot setup. When the GCP layer arrives, OpenTofu provisions the
  cloud side too.

## Providers

kubernetes and helm, pointed at ~/.kube/config (giga at 192.168.12.10).

## State

Local file for now, gitignored. Next step is a remote backend on the NAS
(MinIO or S3-compatible) so state is shared and backed up. The lock file
.terraform.lock.hcl is committed, the state and .terraform/ are not.

## Run

```
cd tofu
tofu init
tofu plan
tofu apply
```

## Split with Ansible

- ansible/ : OS, packages, k3s install, wifi off, netboot and initramfs fix,
  patching. The machines.
- tofu/ : namespaces, workloads, Helm releases, config inside the cluster.
