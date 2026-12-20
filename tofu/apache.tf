resource "kubernetes_persistent_volume_claim_v1" "apache_content" {
  metadata {
    name      = "apache-content-pvc"
    namespace = "default"
  }

  spec {
    access_modes       = ["ReadWriteMany"]
    storage_class_name = "nfs-client"

    resources {
      requests = {
        storage = "1Gi"
      }
    }
  }
}

resource "kubernetes_deployment_v1" "apache" {
  metadata {
    name      = "apache"
    namespace = "default"
    labels = {
      app = "apache"
    }
  }

  spec {
    replicas = 2

    selector {
      match_labels = {
        app = "apache"
      }
    }

    template {
      metadata {
        labels = {
          app = "apache"
        }
      }

      spec {
        init_container {
          name    = "seed-content"
          image   = "busybox:1.36"
          command = ["sh", "-c", "[ -f /htdocs/index.html ] || cp -rL /seed/. /htdocs/"]

          volume_mount {
            name       = "content"
            mount_path = "/htdocs"
          }

          volume_mount {
            name       = "content-seed"
            mount_path = "/seed"
          }
        }

        container {
          name  = "httpd"
          image = "httpd:2.4"

          port {
            container_port = 80
          }

          resources {
            requests = {
              cpu    = "10m"
              memory = "32Mi"
            }
            limits = {
              cpu    = "200m"
              memory = "128Mi"
            }
          }

          readiness_probe {
            http_get {
              path = "/"
              port = 80
            }
            initial_delay_seconds = 2
            period_seconds        = 10
          }

          liveness_probe {
            http_get {
              path = "/"
              port = 80
            }
            initial_delay_seconds = 5
            period_seconds        = 20
          }

          volume_mount {
            name       = "content"
            mount_path = "/usr/local/apache2/htdocs"
          }
        }

        volume {
          name = "content"

          persistent_volume_claim {
            claim_name = kubernetes_persistent_volume_claim_v1.apache_content.metadata[0].name
          }
        }

        volume {
          name = "content-seed"

          config_map {
            name         = "apache-content"
            default_mode = "0644"
          }
        }
      }
    }
  }
}

resource "kubernetes_service_v1" "apache" {
  metadata {
    name      = "apache"
    namespace = "default"
    labels = {
      app = "apache"
    }
  }

  spec {
    selector = {
      app = "apache"
    }

    type = "NodePort"

    port {
      name        = "http"
      port        = 80
      target_port = 80
      node_port   = 30080
    }
  }
}
