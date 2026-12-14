variable "repository_names" {
  description = "ECR repository names, one for each application service"
  type        = set(string)
}

variable "tags" {
  description = "Tags applied to ECR repositories"
  type        = map(string)
}
