locals {
  rabbitmq_admin_user = "fiapx"
  # Same users as the local environment; their permissions are in files/definitions.json.
  rabbitmq_service_users = {
    "identity-service"     = "identity_svc"
    "video-api"            = "video_svc"
    "video-processor"      = "processor_svc"
    "notification-service" = "notification_svc"
  }

  # files/definitions.json is local/rabbitmq/definitions.json of the fiapx repository without the users.
  rabbitmq_definitions = jsonencode(merge(
    jsondecode(file("${path.module}/files/definitions.json")),
    {
      users = [
        for user, password in random_password.rabbitmq : {
          name     = user
          password = password.result
          tags     = user == local.rabbitmq_admin_user ? ["administrator"] : []
        }
      ]
    }
  ))

  rabbitmq_labels = {
    "app.kubernetes.io/name" = "rabbitmq"
  }
}

# Alphanumeric because the passwords are part of the AMQP URIs.
resource "random_password" "rabbitmq" {
  for_each = toset(concat([local.rabbitmq_admin_user], values(local.rabbitmq_service_users)))

  length  = 32
  special = false
}

resource "kubernetes_secret_v1" "rabbitmq" {
  metadata {
    name      = "rabbitmq-config"
    namespace = var.namespace
    labels    = local.rabbitmq_labels
  }

  data = {
    "definitions.json" = local.rabbitmq_definitions
    "20-fiapx.conf"    = file("${path.module}/files/rabbitmq.conf")
    "admin-password"   = random_password.rabbitmq[local.rabbitmq_admin_user].result
  }
}

resource "kubernetes_service_v1" "rabbitmq" {
  metadata {
    name      = "rabbitmq"
    namespace = var.namespace
    labels    = local.rabbitmq_labels
  }

  spec {
    selector = local.rabbitmq_labels

    port {
      name = "amqp"
      port = 5672
    }
    port {
      name = "management"
      port = 15672
    }
    port {
      name = "metrics"
      port = 15692
    }
  }
}

resource "kubernetes_stateful_set_v1" "rabbitmq" {
  metadata {
    name      = "rabbitmq"
    namespace = var.namespace
    labels    = local.rabbitmq_labels
  }

  spec {
    service_name = kubernetes_service_v1.rabbitmq.metadata[0].name
    replicas     = 1

    selector {
      match_labels = local.rabbitmq_labels
    }

    # The environment is destroyed after each use: do not leave a paid volume behind.
    persistent_volume_claim_retention_policy {
      when_deleted = "Delete"
      when_scaled  = "Retain"
    }

    template {
      metadata {
        labels = local.rabbitmq_labels
        annotations = {
          # Definitions are imported at boot, so a change needs a new pod.
          "checksum/config" = nonsensitive(sha256(jsonencode(kubernetes_secret_v1.rabbitmq.data)))
        }
      }

      spec {
        automount_service_account_token  = false
        termination_grace_period_seconds = 120

        security_context {
          run_as_non_root = true
          run_as_user     = 999
          run_as_group    = 999
          fs_group        = 999
          seccomp_profile {
            type = "RuntimeDefault"
          }
        }

        container {
          name  = "rabbitmq"
          image = "rabbitmq:4.2.9-management"

          port {
            name           = "amqp"
            container_port = 5672
          }
          port {
            name           = "management"
            container_port = 15672
          }
          port {
            name           = "metrics"
            container_port = 15692
          }

          resources {
            requests = {
              cpu    = "200m"
              memory = "512Mi"
            }
            limits = {
              memory = "1Gi"
            }
          }

          security_context {
            allow_privilege_escalation = false
            capabilities {
              drop = ["ALL"]
            }
          }

          startup_probe {
            tcp_socket {
              port = "amqp"
            }
            period_seconds    = 5
            failure_threshold = 60
          }
          readiness_probe {
            tcp_socket {
              port = "amqp"
            }
            period_seconds = 10
          }
          liveness_probe {
            exec {
              command = ["rabbitmq-diagnostics", "-q", "ping"]
            }
            period_seconds    = 60
            timeout_seconds   = 20
            failure_threshold = 3
          }

          # Only the database: fs_group makes the files of the volume group-readable when it is mounted again, and
          # RabbitMQ does not start if the .erlang.cookie in /var/lib/rabbitmq has that permission.
          volume_mount {
            name       = "data"
            mount_path = "/var/lib/rabbitmq/mnesia"
          }
          volume_mount {
            name       = "config"
            mount_path = "/etc/rabbitmq/definitions.json"
            sub_path   = "definitions.json"
            read_only  = true
          }
          volume_mount {
            name       = "config"
            mount_path = "/etc/rabbitmq/conf.d/20-fiapx.conf"
            sub_path   = "20-fiapx.conf"
            read_only  = true
          }
        }

        volume {
          name = "config"
          secret {
            secret_name = kubernetes_secret_v1.rabbitmq.metadata[0].name
          }
        }
      }
    }

    volume_claim_template {
      metadata {
        name = "data"
      }
      spec {
        access_modes       = ["ReadWriteOnce"]
        storage_class_name = var.storage_class_name
        resources {
          requests = {
            storage = var.rabbitmq_storage_size
          }
        }
      }
    }
  }

  depends_on = [kubernetes_storage_class_v1.gp3]
}
