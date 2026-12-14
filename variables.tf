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
