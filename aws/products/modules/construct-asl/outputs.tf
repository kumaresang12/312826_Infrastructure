output "build_irsa_role_arn" {
  description = "IAM role ARN for construct-asl build job pods — also at SSM /{env}/riai/construct-asl/build/irsa_role_arn"
  value       = aws_iam_role.build.arn
}
