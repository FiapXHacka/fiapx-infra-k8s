variable "cluster_name" {
  description = "EKS cluster name used to name API Gateway resources"
  type        = string
}

variable "application_namespace" {
  description = "Kubernetes namespace containing application workloads"
  type        = string
}

variable "vpc_id" {
  description = "ID of the VPC hosting EKS"
  type        = string
}

variable "vpc_cidr_block" {
  description = "IPv4 CIDR block of the EKS VPC"
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for the NLB and API Gateway VPC Link"
  type        = list(string)
}

variable "node_security_group_id" {
  description = "Security group attached to EKS worker nodes"
  type        = string
}

variable "general_node_group_asg_name" {
  description = "Auto Scaling group name for the general EKS node group"
  type        = string
}

variable "jwt_audience" {
  description = "Expected audience claim for access tokens accepted by the HTTP API"
  type        = string
}

variable "jwt_issuer_url" {
  description = "Public JWT issuer URL; defaults to this API's execute-api URL"
  type        = string
}

variable "enable_jwt_authorizer" {
  description = "Enable protected API routes after the identity discovery endpoint is available"
  type        = bool
  default     = true
}

variable "identity_service_pod_selector" {
  description = "Pod labels selected by the identity NodePort Service"
  type        = map(string)
}

variable "video_api_pod_selector" {
  description = "Pod labels selected by the video-api NodePort Service"
  type        = map(string)
}

variable "notification_service_pod_selector" {
  description = "Pod labels selected by the notification-service NodePort Service"
  type        = map(string)
}
