variable "rabbitmq_metrics_target" {
  description = "host:port of the RabbitMQ Prometheus plugin"
  type        = string
  default     = "rabbitmq.fiapx.svc.cluster.local:15692"
}
