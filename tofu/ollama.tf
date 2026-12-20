resource "kubernetes_namespace_v1" "ai" {
  metadata {
    name = "ai"
  }
}

resource "kubernetes_service_v1" "ollama" {
  metadata {
    name      = "ollama"
    namespace = kubernetes_namespace_v1.ai.metadata[0].name
  }

  spec {
    type = "ClusterIP"

    port {
      name        = "http"
      port        = 11434
      target_port = 11434
    }
  }
}

resource "kubernetes_endpoints_v1" "ollama" {
  metadata {
    name      = "ollama"
    namespace = kubernetes_namespace_v1.ai.metadata[0].name
  }

  subset {
    address {
      ip = "192.168.12.13"
    }

    port {
      name = "http"
      port = 11434
    }
  }
}
