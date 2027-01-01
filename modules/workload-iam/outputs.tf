output "role_arns" {
  description = "IRSA role ARNs keyed by Kubernetes service account"
  value = {
    for service, role in aws_iam_role.workload :
    service => role.arn
  }
}

output "github_role_arns" {
  description = "GitHub Actions role ARNs keyed by application repository"
  value = {
    for repository, role in aws_iam_role.github_actions :
    repository => role.arn
  }
}

output "identity_signing_key_secret_arn" {
  description = "Secrets Manager ARN for the identity-service RSA signing key"
  value       = aws_secretsmanager_secret.identity_signing_key.arn
}
