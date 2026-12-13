output "repository_urls" {
  description = "ECR URLs keyed by service repository name"
  value = {
    for name, repository in aws_ecr_repository.service :
    name => repository.repository_url
  }
}
