resource "helm_release" "nfs_subdir_provisioner" {
  name             = "nfs-subdir-external-provisioner"
  repository       = "https://kubernetes-sigs.github.io/nfs-subdir-external-provisioner/"
  chart            = "nfs-subdir-external-provisioner"
  version          = "4.0.18"
  namespace        = "storage"
  create_namespace = true
  timeout          = 300

  values = [yamlencode({
    nfs = {
      server = "192.168.12.155"
      path   = "/volume1/k8s"
    }
    storageClass = {
      name            = "nfs-client"
      defaultClass    = true
      archiveOnDelete = true
    }
    nodeSelector = {
      "kubernetes.io/arch" = "amd64"
    }
  })]
}
