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
        storageSpec = {
          volumeClaimTemplate = {
            spec = {
              storageClassName = "nfs-client"
              accessModes      = ["ReadWriteOnce"]
              resources = {
                requests = {
                  storage = "20Gi"
                }
              }
            }
          }
        }
      }
    }
    grafana = {
      nodeSelector = {
        "kubernetes.io/arch" = "amd64"
      }
      persistence = {
        enabled          = true
        type             = "pvc"
        storageClassName = "nfs-client"
        accessModes      = ["ReadWriteOnce"]
        size             = "5Gi"
      }
      deploymentStrategy = {
        type = "Recreate"
      }
    }
    alertmanager = {
      alertmanagerSpec = {
        nodeSelector = {
          "kubernetes.io/arch" = "amd64"
        }
        storage = {
          volumeClaimTemplate = {
            spec = {
              storageClassName = "nfs-client"
              accessModes      = ["ReadWriteOnce"]
              resources = {
                requests = {
                  storage = "2Gi"
                }
              }
            }
          }
        }
      }
    }
    prometheusOperator = {
      nodeSelector = {
        "kubernetes.io/arch" = "amd64"
      }
    }
    # k3s embeds scheduler, controller-manager, proxy and etcd in the server
    # process, so these have no separate scrape targets - disable to stop phantom
    # KubeSchedulerDown / KubeControllerManagerDown / KubeProxyDown alerts.
    kubeScheduler = {
      enabled = false
    }
    kubeControllerManager = {
      enabled = false
    }
    kubeProxy = {
      enabled = false
    }
    kubeEtcd = {
      enabled = false
    }
  })]
}
