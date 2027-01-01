variable "namespace" {
  description = "Existing namespace for RabbitMQ and Redis, shared with the application"
  type        = string
}

variable "storage_class_name" {
  description = "StorageClass of the RabbitMQ volume; the gp3 class is created by this module"
  type        = string
  default     = "gp3"
}

variable "rabbitmq_storage_size" {
  description = "Size of the RabbitMQ volume"
  type        = string
  default     = "10Gi"
}
