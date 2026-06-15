# =============================================================================
# Dynatrace S3 Log Forwarder
# =============================================================================
# Forwards ALB access logs from S3 to Dynatrace for analysis.
# Requires: ALB access logs enabled in foundation + forwarder image in ECR.
# =============================================================================

module "s3_log_forwarder" {
  count  = var.enable_s3_log_forwarder ? 1 : 0
  source = "./modules/s3-log-forwarder"

  environment_name           = var.environment_name
  client_id                  = var.client_id
  alb_logs_bucket_name       = data.aws_ssm_parameter.alb_logs_bucket_name[0].value
  alb_logs_bucket_arn        = data.aws_ssm_parameter.alb_logs_bucket_arn[0].value
  dynatrace_api_url          = var.dynatrace_api_url
  dynatrace_log_ingest_token = var.dynatrace_data_ingest_token
  forwarder_image_tag        = var.s3_forwarder_image_tag
  memory_size                = var.s3_forwarder_memory_size
  max_concurrency            = var.s3_forwarder_max_concurrency
  tags                       = local.common_tags
}
