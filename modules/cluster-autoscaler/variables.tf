variable "cluster_name" {
  description = "EKS cluster name"
  type        = string
}

variable "aws_region" {
  description = "AWS region containing the EKS cluster"
  type        = string
}

variable "kubernetes_version" {
  description = "Kubernetes version used by EKS and Cluster Autoscaler"
  type        = string
}

variable "oidc_provider" {
  description = "EKS OIDC provider host path without the https scheme"
  type        = string
}

variable "oidc_provider_arn" {
  description = "EKS OIDC provider ARN"
  type        = string
}

variable "node_group_autoscaling_group_names" {
  description = "Auto Scaling Group names keyed by managed node group"
  type        = map(string)
}
