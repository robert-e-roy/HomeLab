# CloudNativePG operator (database brick).
# Installs the operator and its CRDs via Helm. The Postgres Cluster itself is a
# plain manifest (manifests/pg-cluster.yaml) applied with kubectl, not a tofu
# kubernetes_manifest, because that resource needs the Cluster CRD to already
# exist at plan time and the CRD ships with this release (chicken-and-egg).
# Mirrors how the synology-csi driver lives outside tofu while its StorageClass
# is tofu-managed (see 09-storage.md).

resource "helm_release" "cloudnative_pg" {
  name             = "cnpg"
  namespace        = "cnpg-system"
  create_namespace = true
  repository       = "https://cloudnative-pg.github.io/charts"
  chart            = "cloudnative-pg"
  version          = "0.30.0" # operator appVersion 1.31.0
}
