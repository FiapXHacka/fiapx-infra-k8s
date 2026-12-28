output "api_endpoint" {
  description = "Public URL of the HTTP API"
  value       = aws_apigatewayv2_api.http.api_endpoint
}

output "jwt_issuer_url" {
  description = "Issuer URL used by the JWT authorizer"
  value       = local.jwt_issuer_url
}
