output "cluster_name" {
  description = "EKS cluster name"
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "EKS Kubernetes API endpoint"
  value       = module.eks.cluster_endpoint
}

output "cluster_certificate_authority_data" {
  description = "Base64-encoded EKS cluster CA data"
  value       = module.eks.cluster_certificate_authority_data
}

output "oidc_provider" {
  description = "EKS OIDC provider host path"
  value       = module.eks.oidc_provider
}

output "oidc_provider_arn" {
  description = "EKS OIDC provider ARN"
  value       = module.eks.oidc_provider_arn
}

output "node_group_names" {
  description = "Managed node group names"
  value       = keys(module.eks.eks_managed_node_groups)
}

output "node_group_autoscaling_group_names" {
  description = "Auto Scaling Group names keyed by managed node group"
  value = {
    for name, group in module.eks.eks_managed_node_groups :
    name => one(group.node_group_autoscaling_group_names)
  }
}
