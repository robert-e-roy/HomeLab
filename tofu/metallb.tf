resource "helm_release" "metallb" {
  name             = "metallb"
  repository       = "https://metallb.github.io/metallb"
  chart            = "metallb"
  version          = "0.14.9"
  namespace        = "metallb-system"
  create_namespace = true
  timeout          = 300
}

resource "kubernetes_manifest" "metallb_pool" {
  manifest = {
    apiVersion = "metallb.io/v1beta1"
    kind       = "IPAddressPool"
    metadata = {
      name      = "lan-pool"
      namespace = "metallb-system"
    }
    spec = {
      addresses = ["192.168.12.90-192.168.12.99"]
    }
  }

  depends_on = [helm_release.metallb]
}

resource "kubernetes_manifest" "metallb_l2" {
  manifest = {
    apiVersion = "metallb.io/v1beta1"
    kind       = "L2Advertisement"
    metadata = {
      name      = "lan-l2"
      namespace = "metallb-system"
    }
    spec = {
      ipAddressPools = ["lan-pool"]
    }
  }

  depends_on = [kubernetes_manifest.metallb_pool]
}
