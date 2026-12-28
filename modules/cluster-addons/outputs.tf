output "rabbitmq_uris" {
  description = "AMQP URI of each service, keyed by service name"
  sensitive   = true
  value = {
    for service, user in local.rabbitmq_service_users :
    service => "amqp://${user}:${random_password.rabbitmq[user].result}@rabbitmq.${var.namespace}.svc.cluster.local:5672/"
  }
}

output "redis_connection_string" {
  description = "Redis connection string in the StackExchange.Redis format"
  sensitive   = true
  value       = "redis.${var.namespace}.svc.cluster.local:6379,password=${random_password.redis.result}"
}
