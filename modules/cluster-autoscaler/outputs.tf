output "role_arn" {
  description = "IRSA role ARN used by Cluster Autoscaler"
  value       = aws_iam_role.cluster_autoscaler.arn
}
