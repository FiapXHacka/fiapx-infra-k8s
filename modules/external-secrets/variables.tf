variable "cluster_name" {
  description = "EKS cluster name, used to name the IAM role"
  type        = string
}

variable "aws_region" {
  description = "Region of the Secrets Manager secrets"
  type        = string
}

variable "oidc_provider" {
  description = "EKS OIDC provider host path"
  type        = string
}

variable "oidc_provider_arn" {
  description = "EKS OIDC provider ARN"
  type        = string
}

variable "rabbitmq_uris" {
  description = "AMQP URI of each service, keyed by service name"
  type        = map(string)
  sensitive   = true
}

variable "redis_connection_string" {
  description = "Redis connection string"
  type        = string
  sensitive   = true
}
