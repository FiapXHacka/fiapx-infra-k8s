locals {
  # Shared with the local environment (observability/local).
  source_dir = "${path.module}/../../observability"
}

# The name is part of the OTLP endpoint configured in the services.
resource "kubernetes_namespace" "observability" {
  metadata {
    name = "observability"
  }
}

resource "helm_release" "kube_prometheus_stack" {
  name       = "kube-prometheus-stack"
  repository = "https://prometheus-community.github.io/helm-charts"
  chart      = "kube-prometheus-stack"
  version    = "96.11.0"
  namespace  = kubernetes_namespace.observability.metadata[0].name
  timeout    = 600

  values = [
    file("${path.module}/values/kube-prometheus-stack.yaml"),
    yamlencode({
      additionalPrometheusRulesMap = {
        fiapx = yamldecode(file("${local.source_dir}/rules/fiapx.rules.yaml"))
      }
      prometheus = {
        prometheusSpec = {
          # per-object keeps the queue label used by the dashboard and the alerts.
          additionalScrapeConfigs = [{
            job_name        = "rabbitmq"
            scrape_interval = "15s"
            metrics_path    = "/metrics/per-object"
            static_configs  = [{ targets = [var.rabbitmq_metrics_target] }]
          }]
        }
      }
    })
  ]
}

resource "helm_release" "loki" {
  name       = "loki"
  repository = "https://grafana-community.github.io/helm-charts"
  chart      = "loki"
  version    = "22.8.0"
  namespace  = kubernetes_namespace.observability.metadata[0].name

  values = [file("${path.module}/values/loki.yaml")]
}

resource "helm_release" "tempo" {
  name       = "tempo"
  repository = "https://grafana-community.github.io/helm-charts"
  chart      = "tempo"
  version    = "3.2.2"
  namespace  = kubernetes_namespace.observability.metadata[0].name

  values = [file("${path.module}/values/tempo.yaml")]
}

resource "helm_release" "otel_collector" {
  name       = "otel-collector"
  repository = "https://open-telemetry.github.io/opentelemetry-helm-charts"
  chart      = "opentelemetry-collector"
  version    = "0.185.0"
  namespace  = kubernetes_namespace.observability.metadata[0].name

  values = [file("${path.module}/values/otel-collector.yaml")]
}

# The Grafana sidecar loads every ConfigMap with this label.
resource "kubernetes_config_map" "dashboards" {
  metadata {
    name      = "fiapx-dashboards"
    namespace = kubernetes_namespace.observability.metadata[0].name
    labels = {
      grafana_dashboard = "1"
    }
  }

  data = {
    for name in fileset("${local.source_dir}/dashboards", "*.json") :
    name => file("${local.source_dir}/dashboards/${name}")
  }
}
