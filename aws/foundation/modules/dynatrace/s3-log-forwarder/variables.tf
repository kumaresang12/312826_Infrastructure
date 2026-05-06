# =============================================================================
# Dynatrace S3 Log Forwarder - Variables
# =============================================================================

variable "environment_name" {
  description = "Environment name (e.g., devops03, prod01)"
  type        = string
}

variable "client_id" {
  description = "Client identifier (e.g., riai)"
  type        = string
}

variable "alb_logs_bucket_name" {
  description = "Name of the S3 bucket containing ALB access logs"
  type        = string
}

variable "alb_logs_bucket_arn" {
  description = "ARN of the S3 bucket containing ALB access logs"
  type        = string
}

variable "alb_logs_prefix" {
  description = "S3 key prefix for ALB access logs"
  type        = string
  default     = ""
}

variable "dynatrace_api_url" {
  description = "Dynatrace tenant API URL (e.g., https://<env-id>.live.dynatrace.com)"
  type        = string
}

variable "dynatrace_log_ingest_token" {
  description = "Dynatrace API token with logs.ingest scope"
  type        = string
  sensitive   = true
}

variable "forwarder_image_tag" {
  description = "Image tag for the dynatrace-aws-s3-log-forwarder container in ECR"
  type        = string
  default     = "v0.6.7-x86_64"
}

variable "memory_size" {
  description = "Lambda function memory size in MB"
  type        = number
  default     = 256
}

variable "max_concurrency" {
  description = "Maximum Lambda concurrent executions"
  type        = number
  default     = 10
}

variable "log_retention_days" {
  description = "CloudWatch log retention in days"
  type        = number
  default     = 30
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}
