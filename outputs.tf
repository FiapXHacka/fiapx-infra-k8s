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

output "api_gateway_url" {
  description = "Public URL of the HTTP API"
  value       = module.api_gateway.api_endpoint
}

output "jwt_issuer_url" {
  description = "Issuer URL that the identity service must set on access tokens"
  value       = module.api_gateway.jwt_issuer_url
}

output "grafana_port_forward_command" {
  description = "Command to open Grafana at http://localhost:3001"
  value       = "kubectl -n ${module.observability.namespace} port-forward svc/kube-prometheus-stack-grafana 3001:80"
}

output "grafana_password_command" {
  description = "Command to read the password of the Grafana admin user"
  value       = "kubectl -n ${module.observability.namespace} get secret kube-prometheus-stack-grafana -o jsonpath='{.data.admin-password}' | base64 -d"
}

output "application_irsa_role_arns" {
  description = "IRSA role ARNs keyed by Kubernetes service account"
  value       = module.workload_iam.role_arns
}

output "application_service_accounts_manifest" {
  description = "Kubernetes ServiceAccounts annotated with their IRSA roles"
  value = yamlencode({
    apiVersion = "v1"
    kind       = "List"
    items = [
      for service, role_arn in module.workload_iam.role_arns : {
        apiVersion = "v1"
        kind       = "ServiceAccount"
        metadata = {
          name      = service
          namespace = var.application_namespace
          annotations = {
            "eks.amazonaws.com/role-arn" = role_arn
          }
        }
      }
    ]
  })
}

output "video_api_irsa_role_arn" {
  description = "IRSA role ARN used by video-api and fiapx-infra-db"
  value       = module.workload_iam.role_arns["video-api"]
}

output "video_processor_irsa_role_arn" {
  description = "IRSA role ARN used by video-processor and fiapx-infra-db"
  value       = module.workload_iam.role_arns["video-processor"]
}

output "identity_signing_key_secret_arn" {
  description = "Secrets Manager ARN for the identity-service RSA signing key"
  value       = module.workload_iam.identity_signing_key_secret_arn
}

output "github_actions_deploy_role_arns" {
  description = "GitHub Actions role ARNs keyed by application repository"
  value       = module.workload_iam.github_role_arns
}
