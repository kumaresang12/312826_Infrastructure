variable "environment_name" {
  description = "Environment name (e.g., devops03, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, development, staging, production)"
  type        = string
}

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace where build jobs run (scopes the IRSA trust policy)"
  type        = string
  default     = "construct-asl"
}

variable "service_account_name" {
  description = "Kubernetes ServiceAccount name for build job pods (scopes the IRSA trust policy)"
  type        = string
  default     = "construct-asl-builder"
}

variable "ecr_repo_name" {
  description = "ECR repository name that build jobs push agent images to"
  type        = string
}

variable "s3_bucket_name" {
  description = "S3 bucket containing build context tarballs"
  type        = string
  default     = ""
}

variable "agents_namespace" {
  description = "Kubernetes namespace where agent pods run on Fargate (scopes the Fargate profile selector)"
  type        = string
  default     = "construct-asl-agents"
}

variable "deploy_service_account_name" {
  description = "Kubernetes ServiceAccount name for the deploy-service pod (scopes the IRSA trust policy)"
  type        = string
  default     = "construct-asl-deploy-service"
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}
