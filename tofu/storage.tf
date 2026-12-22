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

resource "helm_release" "democratic_csi_iscsi" {
  name             = "democratic-csi-iscsi"
  repository       = "https://democratic-csi.github.io/charts/"
  chart            = "democratic-csi"
  version          = "0.15.1"
  namespace        = "storage"
  create_namespace = true
  timeout          = 600

  values = [yamlencode({
    csiDriver = {
      name = "org.democratic-csi.synology-iscsi"
    }
    storageClasses = [{
      name                 = "synology-iscsi"
      defaultClass         = false
      reclaimPolicy        = "Delete"
      volumeBindingMode    = "Immediate"
      allowVolumeExpansion = true
      parameters = {
        fsType = "ext4"
      }
    }]
    driver = {
      existingConfigSecret = "democratic-csi-iscsi-config"
      config = {
        driver = "synology-iscsi"
      }
    }
    controller = {
      nodeSelector = {
        "kubernetes.io/arch" = "amd64"
      }
    }
  })]

  depends_on = [helm_release.nfs_subdir_provisioner]
}
