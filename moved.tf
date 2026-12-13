moved {
  from = module.vpc
  to   = module.kubernetes.module.vpc
}

moved {
  from = module.eks
  to   = module.kubernetes.module.eks
}

moved {
  from = aws_autoscaling_group_tag.cluster_autoscaler
  to   = module.cluster_autoscaler.aws_autoscaling_group_tag.cluster_autoscaler
}

moved {
  from = aws_iam_role.cluster_autoscaler
  to   = module.cluster_autoscaler.aws_iam_role.cluster_autoscaler
}

moved {
  from = aws_iam_policy.cluster_autoscaler
  to   = module.cluster_autoscaler.aws_iam_policy.cluster_autoscaler
}

moved {
  from = aws_iam_role_policy_attachment.cluster_autoscaler
  to   = module.cluster_autoscaler.aws_iam_role_policy_attachment.cluster_autoscaler
}

moved {
  from = helm_release.cluster_autoscaler
  to   = module.cluster_autoscaler.helm_release.cluster_autoscaler
}

moved {
  from = aws_ecr_repository.service
  to   = module.ecr.aws_ecr_repository.service
}

moved {
  from = aws_ecr_lifecycle_policy.service
  to   = module.ecr.aws_ecr_lifecycle_policy.service
}
