module "kubernetes" {
  source = "./modules/kubernetes"

  cluster_name                         = var.cluster_name
  kubernetes_version                   = var.kubernetes_version
  cluster_endpoint_public_access_cidrs = var.cluster_endpoint_public_access_cidrs
}

module "api_gateway" {
  source = "./modules/api-gateway"

  cluster_name                      = var.cluster_name
  application_namespace             = var.application_namespace
  vpc_id                            = module.kubernetes.vpc_id
  vpc_cidr_block                    = module.kubernetes.vpc_cidr_block
  private_subnet_ids                = module.kubernetes.private_subnet_ids
  node_security_group_id            = module.kubernetes.node_security_group_id
  general_node_group_asg_name       = module.kubernetes.node_group_autoscaling_group_names["general"]
  jwt_audience                      = var.jwt_audience
  jwt_issuer_url                    = var.jwt_issuer_url
  enable_jwt_authorizer             = var.enable_jwt_authorizer
  identity_service_pod_selector     = var.identity_service_pod_selector
  video_api_pod_selector            = var.video_api_pod_selector
  notification_service_pod_selector = var.notification_service_pod_selector
}

module "workload_iam" {
  source = "./modules/workload-iam"

  aws_region                    = var.aws_region
  cluster_name                  = var.cluster_name
  project_name                  = "fiapx"
  application_namespace         = var.application_namespace
  eks_oidc_provider             = module.kubernetes.oidc_provider
  eks_oidc_provider_arn         = module.kubernetes.oidc_provider_arn
  video_bucket_name             = var.video_bucket_name
  notification_ses_identity_arn = var.notification_ses_identity_arn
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

module "cluster_addons" {
  source = "./modules/cluster-addons"

  namespace = var.application_namespace

  # The namespace is created by the api_gateway module.
  depends_on = [module.kubernetes, module.api_gateway]
}

module "external_secrets" {
  source = "./modules/external-secrets"

  cluster_name            = module.kubernetes.cluster_name
  aws_region              = var.aws_region
  oidc_provider           = module.kubernetes.oidc_provider
  oidc_provider_arn       = module.kubernetes.oidc_provider_arn
  rabbitmq_uris           = module.cluster_addons.rabbitmq_uris
  redis_connection_string = module.cluster_addons.redis_connection_string

  depends_on = [module.kubernetes]
}

module "ecr" {
  source = "./modules/ecr"

  repository_names = var.ecr_repository_names
  tags = {
    Project   = "fiapx"
    ManagedBy = "Terraform"
  }
}
