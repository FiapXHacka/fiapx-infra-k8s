terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
    kubernetes = {
      source = "hashicorp/kubernetes"
    }
  }
}

locals {
  backends = {
    identity = {
      listener_port = 80
      node_port     = 30080
      target_port   = 8080
      pod_selector  = var.identity_service_pod_selector
    }
    video-api = {
      listener_port = 81
      node_port     = 30081
      target_port   = 8080
      pod_selector  = var.video_api_pod_selector
    }
    "notification-service" = {
      listener_port = 82
      node_port     = 30082
      target_port   = 8080
      pod_selector  = var.notification_service_pod_selector
    }
  }

  all_routes = {
    auth_proxy = {
      route_key = "ANY /auth/{proxy+}"
      backend   = "identity"
      protected = false
      burst     = 40
      rate      = 20
    }
    discovery_proxy = {
      route_key = "ANY /.well-known/{proxy+}"
      backend   = "identity"
      protected = false
      burst     = 100
      rate      = 50
    }
    health = {
      route_key = "GET /health"
      backend   = "health"
      protected = false
      burst     = 40
      rate      = 20
    }
    health_proxy = {
      route_key = "GET /health/{proxy+}"
      backend   = "video-api"
      protected = false
      burst     = 40
      rate      = 20
    }
    videos_root = {
      route_key = "ANY /videos"
      backend   = "video-api"
      protected = true
      burst     = 100
      rate      = 50
    }
    videos_proxy = {
      route_key = "ANY /videos/{proxy+}"
      backend   = "video-api"
      protected = true
      burst     = 100
      rate      = 50
    }
    me = {
      route_key = "ANY /me"
      backend   = "video-api"
      protected = true
      burst     = 100
      rate      = 50
    }
    notifications = {
      route_key = "GET /notifications"
      backend   = "notification-service"
      protected = true
      burst     = 100
      rate      = 50
    }
  }

  routes = {
    for name, route in local.all_routes : name => route
    if var.enable_jwt_authorizer || !route.protected
  }

  jwt_issuer_url  = var.jwt_issuer_url == "" ? aws_apigatewayv2_api.http.api_endpoint : trimsuffix(var.jwt_issuer_url, "/")
  jwt_issuer_host = split("/", trimprefix(local.jwt_issuer_url, "https://"))[0]
}

resource "kubernetes_namespace_v1" "application" {
  metadata {
    name = var.application_namespace

    labels = {
      "app.kubernetes.io/part-of" = "fiapx"
    }
  }
}

resource "kubernetes_service_v1" "backend" {
  for_each = local.backends

  metadata {
    name      = "${each.key}-gateway"
    namespace = kubernetes_namespace_v1.application.metadata[0].name
  }

  spec {
    type     = "NodePort"
    selector = each.value.pod_selector

    port {
      name        = "http"
      port        = 80
      protocol    = "TCP"
      target_port = each.value.target_port
      node_port   = each.value.node_port
    }
  }
}

resource "aws_security_group" "vpc_link" {
  name        = "${var.cluster_name}-api-vpc-link"
  description = "Egress from the API Gateway VPC Link to the private NLB"
  vpc_id      = var.vpc_id

  egress {
    from_port   = 80
    to_port     = 82
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr_block]
  }

  tags = {
    Name      = "${var.cluster_name}-api-vpc-link"
    Project   = "fiapx"
    ManagedBy = "Terraform"
  }
}

resource "aws_security_group" "nlb" {
  name        = "${var.cluster_name}-api-nlb"
  description = "Private NLB access for the API Gateway VPC Link"
  vpc_id      = var.vpc_id

  ingress {
    from_port       = 80
    to_port         = 82
    protocol        = "tcp"
    security_groups = [aws_security_group.vpc_link.id]
  }

  egress {
    from_port   = 30080
    to_port     = 30082
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr_block]
  }

  tags = {
    Name      = "${var.cluster_name}-api-nlb"
    Project   = "fiapx"
    ManagedBy = "Terraform"
  }
}

resource "aws_security_group_rule" "node_ports_from_nlb" {
  type                     = "ingress"
  description              = "API Gateway NLB NodePort traffic"
  security_group_id        = var.node_security_group_id
  source_security_group_id = aws_security_group.nlb.id
  from_port                = 30080
  to_port                  = 30082
  protocol                 = "tcp"
}

resource "aws_lb" "api_gateway" {
  name                             = "${var.cluster_name}-api"
  internal                         = true
  load_balancer_type               = "network"
  subnets                          = var.private_subnet_ids
  security_groups                  = [aws_security_group.nlb.id]
  enable_cross_zone_load_balancing = true

  tags = {
    Project   = "fiapx"
    ManagedBy = "Terraform"
  }
}

resource "aws_lb_target_group" "backend" {
  for_each = local.backends

  name                 = "${var.cluster_name}-${each.key}-api"
  port                 = each.value.node_port
  protocol             = "TCP"
  target_type          = "instance"
  vpc_id               = var.vpc_id
  preserve_client_ip   = false
  deregistration_delay = 30

  health_check {
    protocol = "TCP"
    port     = "traffic-port"
  }

  tags = {
    Project   = "fiapx"
    ManagedBy = "Terraform"
  }
}

resource "aws_autoscaling_attachment" "backend" {
  for_each = local.backends

  autoscaling_group_name = var.general_node_group_asg_name
  lb_target_group_arn    = aws_lb_target_group.backend[each.key].arn
}

resource "aws_lb_listener" "backend" {
  for_each = local.backends

  load_balancer_arn = aws_lb.api_gateway.arn
  port              = each.value.listener_port
  protocol          = "TCP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.backend[each.key].arn
  }
}

resource "aws_apigatewayv2_vpc_link" "api_gateway" {
  name               = "${var.cluster_name}-api"
  subnet_ids         = var.private_subnet_ids
  security_group_ids = [aws_security_group.vpc_link.id]

  tags = {
    Project   = "fiapx"
    ManagedBy = "Terraform"
  }
}

resource "aws_apigatewayv2_api" "http" {
  name          = "${var.cluster_name}-http-api"
  protocol_type = "HTTP"
}

resource "aws_apigatewayv2_authorizer" "jwt" {
  count = var.enable_jwt_authorizer ? 1 : 0

  api_id           = aws_apigatewayv2_api.http.id
  name             = "${var.cluster_name}-jwt"
  authorizer_type  = "JWT"
  identity_sources = ["$request.header.Authorization"]

  jwt_configuration {
    audience = [var.jwt_audience]
    issuer   = local.jwt_issuer_url
  }
}

resource "aws_apigatewayv2_integration" "backend" {
  for_each = local.backends

  api_id                 = aws_apigatewayv2_api.http.id
  integration_type       = "HTTP_PROXY"
  integration_method     = "ANY"
  integration_uri        = aws_lb_listener.backend[each.key].arn
  connection_type        = "VPC_LINK"
  connection_id          = aws_apigatewayv2_vpc_link.api_gateway.id
  payload_format_version = "1.0"
  timeout_milliseconds   = 30000
  request_parameters = each.key == "identity" ? {
    "overwrite:header.host" = local.jwt_issuer_host
  } : null
}

resource "aws_apigatewayv2_integration" "health" {
  api_id                 = aws_apigatewayv2_api.http.id
  integration_type       = "HTTP_PROXY"
  integration_method     = "GET"
  integration_uri        = aws_lb_listener.backend["video-api"].arn
  connection_type        = "VPC_LINK"
  connection_id          = aws_apigatewayv2_vpc_link.api_gateway.id
  payload_format_version = "1.0"
  request_parameters = {
    "overwrite:path" = "/health/ready"
  }
}

resource "aws_apigatewayv2_route" "api_gateway" {
  for_each = local.routes

  api_id    = aws_apigatewayv2_api.http.id
  route_key = each.value.route_key
  target = each.value.backend == "health" ? (
    "integrations/${aws_apigatewayv2_integration.health.id}"
    ) : (
    "integrations/${aws_apigatewayv2_integration.backend[each.value.backend].id}"
  )
  authorization_type = each.value.protected ? "JWT" : "NONE"
  authorizer_id      = each.value.protected ? aws_apigatewayv2_authorizer.jwt[0].id : null
}

resource "aws_cloudwatch_log_group" "api_gateway" {
  name              = "/aws/apigateway/${var.cluster_name}-http-api"
  retention_in_days = 30

  tags = {
    Project   = "fiapx"
    ManagedBy = "Terraform"
  }
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.http.id
  name        = "$default"
  auto_deploy = true

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api_gateway.arn
    format = jsonencode({
      requestId               = "$context.requestId"
      requestTime             = "$context.requestTime"
      routeKey                = "$context.routeKey"
      sourceIp                = "$context.identity.sourceIp"
      status                  = "$context.status"
      responseLength          = "$context.responseLength"
      integrationErrorMessage = "$context.integrationErrorMessage"
      integrationLatency      = "$context.integrationLatency"
    })
  }

  dynamic "route_settings" {
    for_each = local.routes

    content {
      route_key              = route_settings.value.route_key
      throttling_burst_limit = route_settings.value.burst
      throttling_rate_limit  = route_settings.value.rate
    }
  }

  depends_on = [aws_apigatewayv2_route.api_gateway]
}
