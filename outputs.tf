output "cluster_name" {
  description = "EKS cluster name"
  value       = module.kubernetes.cluster_name
}

output "cluster_endpoint" {
  description = "EKS Kubernetes API endpoint"
  value       = module.kubernetes.cluster_endpoint
}

output "kubeconfig_command" {
  description = "Command to configure kubectl for this cluster"
  value       = "aws eks update-kubeconfig --name ${module.kubernetes.cluster_name} --region ${var.aws_region}"
}

output "node_group_names" {
  description = "Managed node groups created for general workloads and video processing"
  value       = module.kubernetes.node_group_names
}

output "ecr_repository_urls" {
  description = "ECR URLs keyed by service repository name"
  value       = module.ecr.repository_urls
}

output "cluster_autoscaler_role_arn" {
  description = "IRSA role used by Cluster Autoscaler"
  value       = module.cluster_autoscaler.role_arn
}
