locals {
  cluster_tags = {
    "k8s.io/cluster-autoscaler/enabled"             = "true"
    "k8s.io/cluster-autoscaler/${var.cluster_name}" = "owned"
  }

  node_template_tags = {
    general = {}
    processing = {
      "k8s.io/cluster-autoscaler/node-template/label/workload" = "processing"
      "k8s.io/cluster-autoscaler/node-template/taint/workload" = "processing:NoSchedule"
    }
  }

  group_tags = merge([
    for group_name, template_tags in local.node_template_tags : {
      for tag_key, tag_value in merge(local.cluster_tags, template_tags) :
      "${group_name}-${tag_key}" => {
        group_name = group_name
        key        = tag_key
        value      = tag_value
      }
    }
  ]...)
}

resource "aws_autoscaling_group_tag" "cluster_autoscaler" {
  for_each = local.group_tags

  autoscaling_group_name = var.node_group_autoscaling_group_names[each.value.group_name]

  tag {
    key                 = each.value.key
    value               = each.value.value
    propagate_at_launch = true
  }
}

resource "aws_iam_role" "cluster_autoscaler" {
  name = "${var.cluster_name}-cluster-autoscaler"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Federated = var.oidc_provider_arn
      }
      Action = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "${var.oidc_provider}:aud" = "sts.amazonaws.com"
          "${var.oidc_provider}:sub" = "system:serviceaccount:kube-system:cluster-autoscaler"
        }
      }
    }]
  })

  tags = {
    Project   = "fiapx"
    ManagedBy = "Terraform"
  }
}

resource "aws_iam_policy" "cluster_autoscaler" {
  name        = "${var.cluster_name}-cluster-autoscaler"
  description = "Allow Cluster Autoscaler to discover and scale this cluster's node groups"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "autoscaling:DescribeAutoScalingGroups",
          "autoscaling:DescribeAutoScalingInstances",
          "autoscaling:DescribeLaunchConfigurations",
          "autoscaling:DescribeScalingActivities",
          "autoscaling:DescribeTags",
          "ec2:DescribeImages",
          "ec2:DescribeInstanceTypes",
          "ec2:DescribeLaunchTemplateVersions",
          "ec2:DescribeInstances",
          "ec2:DescribeAvailabilityZones",
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "autoscaling:SetDesiredCapacity",
          "autoscaling:TerminateInstanceInAutoScalingGroup",
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "autoscaling:ResourceTag/k8s.io/cluster-autoscaler/enabled"             = "true"
            "autoscaling:ResourceTag/k8s.io/cluster-autoscaler/${var.cluster_name}" = "owned"
          }
        }
      },
    ]
  })
}

resource "aws_iam_role_policy_attachment" "cluster_autoscaler" {
  role       = aws_iam_role.cluster_autoscaler.name
  policy_arn = aws_iam_policy.cluster_autoscaler.arn
}

resource "helm_release" "cluster_autoscaler" {
  name       = "cluster-autoscaler"
  repository = "https://kubernetes.github.io/autoscaler"
  chart      = "cluster-autoscaler"
  version    = "9.59.0"
  namespace  = "kube-system"

  values = [
    yamlencode({
      autoDiscovery = {
        clusterName = var.cluster_name
      }
      awsRegion     = var.aws_region
      cloudProvider = "aws"
      image = {
        tag = "v${var.kubernetes_version}.0"
      }
      rbac = {
        create = true
        serviceAccount = {
          create = true
          name   = "cluster-autoscaler"
          annotations = {
            "eks.amazonaws.com/role-arn" = aws_iam_role.cluster_autoscaler.arn
          }
        }
      }
    })
  ]

  depends_on = [
    aws_autoscaling_group_tag.cluster_autoscaler,
    aws_iam_role_policy_attachment.cluster_autoscaler,
  ]
}
