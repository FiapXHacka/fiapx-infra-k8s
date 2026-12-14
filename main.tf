module "kubernetes" {
  source = "./modules/kubernetes"

  cluster_name                         = var.cluster_name
  kubernetes_version                   = var.kubernetes_version
  cluster_endpoint_public_access_cidrs = var.cluster_endpoint_public_access_cidrs
}

module "cluster_autoscaler" {
  source = "./modules/cluster-autoscaler"

  cluster_name                       = module.kubernetes.cluster_name
  aws_region                         = var.aws_region
  kubernetes_version                 = var.kubernetes_version
  oidc_provider                      = module.kubernetes.oidc_provider
  oidc_provider_arn                  = module.kubernetes.oidc_provider_arn
  node_group_autoscaling_group_names = module.kubernetes.node_group_autoscaling_group_names
}

module "ecr" {
  source = "./modules/ecr"

  repository_names = var.ecr_repository_names
  tags = {
    Project   = "fiapx"
    ManagedBy = "Terraform"
  }
}
