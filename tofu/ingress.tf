resource "kubernetes_ingress_v1" "apache" {
  metadata {
    name      = "apache"
    namespace = "default"
  }

  spec {
    ingress_class_name = "traefik"

    rule {
      host = "apache.homelab.local"

      http {
        path {
          path      = "/"
          path_type = "Prefix"

          backend {
            service {
              name = "apache"
              port {
                number = 80
              }
            }
          }
        }
      }
    }
  }
}
