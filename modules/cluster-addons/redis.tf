# Disposable cache and rate-limit counters (ADR-0010): no volume, and old keys are evicted when memory is full.
locals {
  redis_labels = {
    "app.kubernetes.io/name" = "redis"
  }
}

resource "random_password" "redis" {
  length  = 32
  special = false
}

resource "kubernetes_secret_v1" "redis" {
  metadata {
    name      = "redis-auth"
    namespace = var.namespace
    labels    = local.redis_labels
  }

  data = {
    password = random_password.redis.result
  }
}

resource "kubernetes_service_v1" "redis" {
  metadata {
    name      = "redis"
    namespace = var.namespace
    labels    = local.redis_labels
  }

  spec {
    selector = local.redis_labels

    port {
      name = "redis"
      port = 6379
    }
  }
}

resource "kubernetes_deployment_v1" "redis" {
  metadata {
    name      = "redis"
    namespace = var.namespace
    labels    = local.redis_labels
  }

  spec {
    replicas = 1

    selector {
      match_labels = local.redis_labels
    }

    template {
      metadata {
        labels = local.redis_labels
        annotations = {
          "checksum/config" = nonsensitive(sha256(random_password.redis.result))
        }
      }

      spec {
        automount_service_account_token = false
        # Kubernetes would inject REDIS_PORT=tcp://... for the Service of the same name.
        enable_service_links = false

        security_context {
          run_as_non_root = true
          run_as_user     = 999
          run_as_group    = 1000
          seccomp_profile {
            type = "RuntimeDefault"
          }
        }

        container {
          name  = "redis"
          image = "redis:7.4.12-alpine"
          args = [
            "--save", "",
            "--appendonly", "no",
            "--maxmemory", "128mb",
            "--maxmemory-policy", "allkeys-lru",
            "--requirepass", "$(REDIS_PASSWORD)",
          ]

          env {
            name = "REDIS_PASSWORD"
            value_from {
              secret_key_ref {
                name = kubernetes_secret_v1.redis.metadata[0].name
                key  = "password"
              }
            }
          }

          port {
            name           = "redis"
            container_port = 6379
          }

          resources {
            requests = {
              cpu    = "50m"
              memory = "64Mi"
            }
            limits = {
              memory = "192Mi"
            }
          }

          security_context {
            allow_privilege_escalation = false
            read_only_root_filesystem  = true
            capabilities {
              drop = ["ALL"]
            }
          }

          readiness_probe {
            tcp_socket {
              port = "redis"
            }
            period_seconds = 5
          }
          liveness_probe {
            tcp_socket {
              port = "redis"
            }
            period_seconds = 20
          }
        }
      }
    }
  }
}
