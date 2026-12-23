variable "aws_region" {
  description = "AWS region containing the EKS cluster and workload resources"
  type        = string
}

variable "cluster_name" {
  description = "EKS cluster name used to name IAM roles"
  type        = string
}

variable "project_name" {
  description = "Project prefix used for AWS resource names"
  type        = string
}

variable "application_namespace" {
  description = "Namespace scoped for application service accounts and deploy roles"
  type        = string
}

variable "eks_oidc_provider" {
  description = "EKS OIDC issuer URL"
  type        = string
}

variable "eks_oidc_provider_arn" {
  description = "ARN of the EKS OIDC provider"
  type        = string
}

variable "video_bucket_name" {
  description = "S3 bucket used for video uploads and processing results"
  type        = string
}

variable "notification_ses_identity_arn" {
  description = "Verified SES identity ARN allowed to send notification email; null disables SES sending permission"
  type        = string
  default     = null
}
