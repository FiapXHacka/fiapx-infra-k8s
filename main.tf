data "aws_eks_cluster" "workloads" {
  name = var.cluster_name
}

data "aws_vpc" "workloads" {
  tags = {
    Name = var.cluster_name
  }
}

data "aws_subnets" "workloads_private" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.workloads.id]
  }

  tags = {
    "kubernetes.io/role/internal-elb" = "1"
  }
}

data "aws_security_groups" "workload_nodes" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.workloads.id]
  }

  filter {
    name   = "tag:Name"
    values = ["${var.cluster_name}-node"]
  }
}

data "aws_autoscaling_groups" "cluster" {
  filter {
    name   = "tag:eks:cluster-name"
    values = [var.cluster_name]
  }
}

module "kubernetes" {
  source = "./modules/kubernetes"

  cluster_name                         = var.cluster_name
  kubernetes_version                   = var.kubernetes_version
  cluster_endpoint_public_access_cidrs = var.cluster_endpoint_public_access_cidrs
}

module "api_gateway" {
  source = "./modules/api-gateway"

  cluster_name           = var.cluster_name
  application_namespace  = var.application_namespace
  vpc_id                 = data.aws_vpc.workloads.id
  vpc_cidr_block         = data.aws_vpc.workloads.cidr_block
  private_subnet_ids     = data.aws_subnets.workloads_private.ids
  node_security_group_id = one(data.aws_security_groups.workload_nodes.ids)
  general_node_group_asg_name = one([
    for name in data.aws_autoscaling_groups.cluster.names : name
    if startswith(name, "eks-general-")
  ])
  jwt_audience                  = var.jwt_audience
  jwt_issuer_url                = var.jwt_issuer_url
  enable_jwt_authorizer         = var.enable_jwt_authorizer
  identity_service_pod_selector = var.identity_service_pod_selector
  video_api_pod_selector        = var.video_api_pod_selector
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
