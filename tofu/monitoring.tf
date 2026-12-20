resource "helm_release" "kube_prometheus_stack" {
  name             = "kube-prometheus-stack"
  repository       = "https://prometheus-community.github.io/helm-charts"
  chart            = "kube-prometheus-stack"
  version          = "96.9.1"
  namespace        = "monitoring"
  create_namespace = true
  timeout          = 600

  values = [yamlencode({
    prometheus = {
      prometheusSpec = {
        retention = "7d"
        nodeSelector = {
          "kubernetes.io/arch" = "amd64"
        }
      }
    }
    grafana = {
      nodeSelector = {
        "kubernetes.io/arch" = "amd64"
      }
    }
    alertmanager = {
      alertmanagerSpec = {
        nodeSelector = {
          "kubernetes.io/arch" = "amd64"
        }
      }
    }
    prometheusOperator = {
      nodeSelector = {
        "kubernetes.io/arch" = "amd64"
      }
    }
  })]
}
