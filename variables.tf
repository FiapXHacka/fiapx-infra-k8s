variable "aws_region" {
  description = "AWS region for the cluster and supporting resources"
  type        = string
  default     = "us-east-1"
}

variable "cluster_name" {
  description = "EKS cluster name"
  type        = string
  default     = "fiapx"
}

variable "application_namespace" {
  description = "Kubernetes namespace used by application service accounts and deploy roles"
  type        = string
  default     = "fiapx"
}

variable "jwt_audience" {
  description = "Expected audience claim for access tokens accepted by the HTTP API"
  type        = string
  default     = "fiapx-api"
}

variable "jwt_issuer_url" {
  description = "Public JWT issuer URL; defaults to this API's execute-api URL"
  type        = string
  default     = ""
}

variable "enable_jwt_authorizer" {
  description = "Enable protected API routes after identity discovery is available"
  type        = bool
  default     = true
}

variable "identity_service_pod_selector" {
  description = "Pod labels selected by the identity NodePort Service"
  type        = map(string)
  default = {
    "app.kubernetes.io/name" = "identity-service"
  }
}

variable "video_api_pod_selector" {
  description = "Pod labels selected by the video-api NodePort Service"
  type        = map(string)
  default = {
    "app.kubernetes.io/name" = "video-api"
  }
}

variable "notification_service_pod_selector" {
  description = "Pod labels selected by the notification-service NodePort Service"
  type        = map(string)
  default = {
    "app.kubernetes.io/name" = "notification-service"
  }
}

variable "video_bucket_name" {
  description = "Video storage bucket provisioned by fiapx-infra-db"
  type        = string
  default     = "fiapx-videos-dev"
}

variable "notification_ses_identity_arn" {
  description = "Verified SES identity ARN allowed to send notification email"
  type        = string

  validation {
    condition = can(regex(
      "^arn:[^:]+:ses:[^:]+:[0-9]{12}:identity/.+$",
      var.notification_ses_identity_arn
    ))
    error_message = "notification_ses_identity_arn must be an SES identity ARN."
  }
}

variable "kubernetes_version" {
  description = "Kubernetes version used by EKS and Cluster Autoscaler"
  type        = string
  default     = "1.35"
}

variable "cluster_endpoint_public_access_cidrs" {
  description = "CIDR ranges allowed to reach the public EKS API endpoint; restrict to administrator IPs"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "ecr_repository_names" {
  description = "One ECR repository for each application service"
  type        = set(string)
  default = [
    "fiapx/identity-service",
    "fiapx/video-api",
    "fiapx/video-processor",
    "fiapx/notification-service",
  ]
}

variable "rabbitmq_metrics_target" {
  description = "host:port of the RabbitMQ Prometheus plugin scraped by Prometheus"
  type        = string
  default     = "rabbitmq.fiapx.svc.cluster.local:15692"
}
