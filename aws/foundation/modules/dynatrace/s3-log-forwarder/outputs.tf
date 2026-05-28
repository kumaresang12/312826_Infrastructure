# =============================================================================
# Dynatrace S3 Log Forwarder - Outputs
# =============================================================================

output "lambda_function_arn" {
  description = "ARN of the log forwarder Lambda function"
  value       = aws_lambda_function.forwarder.arn
}

output "lambda_role_name" {
  description = "IAM role name of the Lambda function (for granting additional S3 bucket access)"
  value       = aws_iam_role.lambda.name
}

output "sqs_queue_arn" {
  description = "ARN of the SQS notifications queue"
  value       = aws_sqs_queue.notifications.arn
}

output "dlq_arn" {
  description = "ARN of the dead-letter queue"
  value       = aws_sqs_queue.dlq.arn
}
