output "namespace" {
  description = "Namespace of the observability stack"
  value       = kubernetes_namespace.observability.metadata[0].name
}
