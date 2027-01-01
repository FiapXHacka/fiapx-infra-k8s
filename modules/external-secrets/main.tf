locals {
  namespace       = "external-secrets"
  service_account = "external-secrets"

  tags = {
    Project   = "fiapx"
    ManagedBy = "Terraform"
  }
}

data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

# recovery_window_in_days = 0 lets the environment be destroyed and created again with the same names.
resource "aws_secretsmanager_secret" "rabbitmq" {
  for_each = toset(nonsensitive(keys(var.rabbitmq_uris)))

  name                    = "fiapx/${each.key}/rabbitmq"
  description             = "RabbitMQ connection of ${each.key}"
  recovery_window_in_days = 0
  tags                    = local.tags
}

resource "aws_secretsmanager_secret_version" "rabbitmq" {
  for_each = aws_secretsmanager_secret.rabbitmq

  secret_id     = each.value.id
  secret_string = jsonencode({ uri = var.rabbitmq_uris[each.key] })
}

resource "aws_secretsmanager_secret" "redis" {
  name                    = "fiapx/redis"
  description             = "Redis connection shared by the APIs"
  recovery_window_in_days = 0
  tags                    = local.tags
}

resource "aws_secretsmanager_secret_version" "redis" {
  secret_id     = aws_secretsmanager_secret.redis.id
  secret_string = jsonencode({ connection_string = var.redis_connection_string })
}

resource "aws_iam_role" "external_secrets" {
  name = "${var.cluster_name}-external-secrets"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = var.oidc_provider_arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "${var.oidc_provider}:aud" = "sts.amazonaws.com"
          "${var.oidc_provider}:sub" = "system:serviceaccount:${local.namespace}:${local.service_account}"
        }
      }
    }]
  })

  tags = local.tags
}

resource "aws_iam_role_policy" "external_secrets" {
  name = "read-fiapx-secrets"
  role = aws_iam_role.external_secrets.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
      Resource = "arn:${data.aws_partition.current.partition}:secretsmanager:${var.aws_region}:${data.aws_caller_identity.current.account_id}:secret:fiapx/*"
    }]
  })
}

resource "helm_release" "external_secrets" {
  name             = "external-secrets"
  repository       = "https://charts.external-secrets.io"
  chart            = "external-secrets"
  version          = "2.15.0"
  namespace        = local.namespace
  create_namespace = true

  values = [
    yamlencode({
      serviceAccount = {
        name = local.service_account
        annotations = {
          "eks.amazonaws.com/role-arn" = aws_iam_role.external_secrets.arn
        }
      }
    })
  ]

  depends_on = [aws_iam_role_policy.external_secrets]
}

# A local chart because kubernetes_manifest needs the CRD to exist when the plan runs.
resource "helm_release" "secret_store" {
  name      = "secret-store"
  chart     = "${path.module}/charts/secret-store"
  namespace = local.namespace

  values = [yamlencode({ region = var.aws_region })]

  depends_on = [helm_release.external_secrets]
}
