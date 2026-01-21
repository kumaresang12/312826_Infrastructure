# EFS File System Outputs
output "efs_id" {
  description = "The ID that identifies the file system"
  value       = aws_efs_file_system.efs.id
}

output "efs_arn" {
  description = "Amazon Resource Name of the file system"
  value       = aws_efs_file_system.efs.arn
}

output "efs_dns_name" {
  description = "The DNS name for the filesystem"
  value       = aws_efs_file_system.efs.dns_name
}

output "efs_creation_token" {
  description = "The creation token used to create the file system"
  value       = aws_efs_file_system.efs.creation_token
}

output "efs_performance_mode" {
  description = "The file system performance mode"
  value       = aws_efs_file_system.efs.performance_mode
}

output "efs_throughput_mode" {
  description = "The file system throughput mode"
  value       = aws_efs_file_system.efs.throughput_mode
}

output "efs_encrypted" {
  description = "Whether the file system is encrypted"
  value       = aws_efs_file_system.efs.encrypted
}

output "efs_kms_key_id" {
  description = "The ARN for the KMS encryption key used to encrypt the file system"
  value       = aws_efs_file_system.efs.kms_key_id
}

# Mount Target Outputs
output "mount_target_ids" {
  description = "The IDs of the EFS mount targets"
  value       = aws_efs_mount_target.efs[*].id
}

output "mount_target_dns_names" {
  description = "The DNS names of the EFS mount targets"
  value       = aws_efs_mount_target.efs[*].dns_name
}

output "mount_target_network_interface_ids" {
  description = "The IDs of the network interfaces that Amazon EFS created when it created the mount targets"
  value       = aws_efs_mount_target.efs[*].network_interface_id
}

# Security Group Outputs
output "security_group_id" {
  description = "The ID of the security group created for EFS (if created)"
  value       = var.create_security_group ? aws_security_group.efs[0].id : null
}

output "security_group_arn" {
  description = "The ARN of the security group created for EFS (if created)"
  value       = var.create_security_group ? aws_security_group.efs[0].arn : null
}

# Backup Policy Output
output "backup_policy_status" {
  description = "The backup policy status"
  value       = var.enable_backup_policy ? aws_efs_backup_policy.policy[0].backup_policy[0].status : null
}