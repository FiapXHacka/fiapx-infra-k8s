data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  eks_oidc_provider = trimprefix(var.eks_oidc_provider, "https://")
  common_tags = {
    Project   = var.project_name
    ManagedBy = "Terraform"
  }

  github_owner    = "FiapXHacka"
  github_owner_id = "360362410"
  github_repositories = {
    "identity-service" = {
      repository_name = "fiapx-identity-service"
      repository_id   = "1469126687"
      ecr_repository  = "fiapx/identity-service"
    }
    "video-api" = {
      repository_name = "fiapx-video-api"
      repository_id   = "1469126769"
      ecr_repository  = "fiapx/video-api"
    }
    "video-processor" = {
      repository_name = "fiapx-video-processor"
      repository_id   = "1469126851"
      ecr_repository  = "fiapx/video-processor"
    }
    "notification-service" = {
      repository_name = "fiapx-notification-service"
      repository_id   = "1469126935"
      ecr_repository  = "fiapx/notification-service"
    }
  }
}

resource "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"

  client_id_list = ["sts.amazonaws.com"]
  thumbprint_list = [
    "cabd2a79a1076a31f21d253635cb039d4329a5e8"
  ]

  tags = merge(local.common_tags, {
    Name = "${var.project_name}-github-actions"
  })
}

resource "aws_iam_role" "github_actions" {
  for_each = local.github_repositories

  name = "${var.cluster_name}-github-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Federated = aws_iam_openid_connect_provider.github.arn
      }
      Action = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = "repo:${local.github_owner}@${local.github_owner_id}/${each.value.repository_name}@${each.value.repository_id}:ref:refs/heads/main"
        }
      }
    }]
  })

  tags = merge(local.common_tags, {
    Repository = each.key
  })
}

resource "aws_iam_role_policy" "github_actions" {
  for_each = local.github_repositories

  name = "${var.cluster_name}-github-${each.key}"
  role = aws_iam_role.github_actions[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "GetEcrAuthorizationToken"
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Sid    = "PushOwnEcrRepository"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:CompleteLayerUpload",
          "ecr:InitiateLayerUpload",
          "ecr:PutImage",
          "ecr:UploadLayerPart",
        ]
        Resource = "arn:${data.aws_partition.current.partition}:ecr:${var.aws_region}:${data.aws_caller_identity.current.account_id}:repository/${each.value.ecr_repository}"
      },
      {
        Sid      = "DescribeClusterForDeployment"
        Effect   = "Allow"
        Action   = ["eks:DescribeCluster"]
        Resource = "arn:${data.aws_partition.current.partition}:eks:${var.aws_region}:${data.aws_caller_identity.current.account_id}:cluster/${var.cluster_name}"
      },
    ]
  })
}

resource "aws_eks_access_entry" "github_actions" {
  for_each = aws_iam_role.github_actions

  cluster_name  = var.cluster_name
  principal_arn = each.value.arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "github_actions" {
  for_each = aws_iam_role.github_actions

  cluster_name  = var.cluster_name
  principal_arn = each.value.arn
  policy_arn    = "arn:${data.aws_partition.current.partition}:eks::aws:cluster-access-policy/AmazonEKSEditPolicy"

  access_scope {
    type       = "namespace"
    namespaces = [var.application_namespace]
  }

  depends_on = [aws_eks_access_entry.github_actions]
}

resource "aws_secretsmanager_secret" "identity_signing_key" {
  name        = "${var.project_name}/identity-service/jwt-signing-key"
  description = "RSA signing key for identity-service JWTs"

  tags = local.common_tags
}

resource "aws_iam_role" "workload" {
  for_each = toset([
    "identity-service",
    "video-api",
    "video-processor",
    "notification-service",
  ])

  name = "${var.cluster_name}-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Federated = var.eks_oidc_provider_arn
      }
      Action = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "${local.eks_oidc_provider}:aud" = "sts.amazonaws.com"
          "${local.eks_oidc_provider}:sub" = "system:serviceaccount:${var.application_namespace}:${each.key}"
        }
      }
    }]
  })

  tags = merge(local.common_tags, {
    Service = each.key
  })
}

resource "aws_iam_role_policy" "identity_service" {
  name = "${var.cluster_name}-identity-service-secrets"
  role = aws_iam_role.workload["identity-service"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = ["secretsmanager:GetSecretValue"]
      Resource = [
        "arn:${data.aws_partition.current.partition}:secretsmanager:${var.aws_region}:${data.aws_caller_identity.current.account_id}:secret:${var.project_name}/identity-service/database-*",
        aws_secretsmanager_secret.identity_signing_key.arn,
      ]
    }]
  })
}

resource "aws_iam_role_policy" "video_api" {
  name = "${var.cluster_name}-video-api-storage"
  role = aws_iam_role.workload["video-api"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListBucketForHeadObject"
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = "arn:${data.aws_partition.current.partition}:s3:::${var.video_bucket_name}"
      },
      {
        Sid      = "UploadAndConfirmVideo"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = "arn:${data.aws_partition.current.partition}:s3:::${var.video_bucket_name}/uploads/*"
      },
      {
        Sid      = "DownloadResults"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "arn:${data.aws_partition.current.partition}:s3:::${var.video_bucket_name}/results/*"
      },
      {
        Sid      = "ReadDatabaseCredentials"
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = "arn:${data.aws_partition.current.partition}:secretsmanager:${var.aws_region}:${data.aws_caller_identity.current.account_id}:secret:${var.project_name}/video-api/database-*"
      },
    ]
  })
}

resource "aws_iam_role_policy" "video_processor" {
  name = "${var.cluster_name}-video-processor-storage"
  role = aws_iam_role.workload["video-processor"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListBucketForHeadObject"
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = "arn:${data.aws_partition.current.partition}:s3:::${var.video_bucket_name}"
      },
      {
        Sid    = "ReadUploadsAndExistingResults"
        Effect = "Allow"
        Action = ["s3:GetObject"]
        Resource = [
          "arn:${data.aws_partition.current.partition}:s3:::${var.video_bucket_name}/uploads/*",
          "arn:${data.aws_partition.current.partition}:s3:::${var.video_bucket_name}/results/*",
        ]
      },
      {
        Sid    = "WriteResults"
        Effect = "Allow"
        Action = [
          "s3:AbortMultipartUpload",
          "s3:ListMultipartUploadParts",
          "s3:PutObject",
        ]
        Resource = "arn:${data.aws_partition.current.partition}:s3:::${var.video_bucket_name}/results/*"
      },
    ]
  })
}

resource "aws_iam_role_policy" "notification_service_database" {
  name = "${var.cluster_name}-notification-service-database"
  role = aws_iam_role.workload["notification-service"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue"]
      Resource = "arn:${data.aws_partition.current.partition}:secretsmanager:${var.aws_region}:${data.aws_caller_identity.current.account_id}:secret:${var.project_name}/notification-service/database-*"
    }]
  })
}

resource "aws_iam_role_policy" "notification_service_ses" {
  name = "${var.cluster_name}-notification-service-ses"
  role = aws_iam_role.workload["notification-service"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["ses:SendEmail"]
      Resource = var.notification_ses_identity_arn
    }]
  })
}
