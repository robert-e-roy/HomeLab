# MariaDB operator (Galera multi-primary brick).
# Parallels cloudnativepg.tf: operator via Helm, the cluster itself as a manifest
# (manifests/mariadb/mariadb-galera.yaml) applied with kubectl - same CRD-at-plan
# reason as CNPG. The operator ships its own cert-controller, so no cert-manager
# is needed. CRDs chart first, then the operator (depends_on).
resource "helm_release" "mariadb_operator_crds" {
  name             = "mariadb-operator-crds"
  namespace        = "mariadb-operator"
  create_namespace = true
  repository       = "https://mariadb-operator.github.io/mariadb-operator"
  chart            = "mariadb-operator-crds"
  version          = "26.10.2"
}

resource "helm_release" "mariadb_operator" {
  name       = "mariadb-operator"
  namespace  = "mariadb-operator"
  repository = "https://mariadb-operator.github.io/mariadb-operator"
  chart      = "mariadb-operator"
  version    = "26.10.2"
  depends_on = [helm_release.mariadb_operator_crds]
}
