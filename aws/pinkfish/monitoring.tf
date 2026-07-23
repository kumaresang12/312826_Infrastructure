locals {
  alarm_actions       = var.alarm_notification_topic_arn == "" ? [] : [var.alarm_notification_topic_arn]
  alarms_full_enabled = var.enable_alarms && local.is_full_mode
}

resource "aws_cloudwatch_metric_alarm" "alb_5xx" {
  for_each = local.alarms_full_enabled ? local.services : {}

  alarm_name          = "${each.value.name}-target-5xx"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "HTTPCode_Target_5XX_Count"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = var.alb_5xx_threshold
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions

  dimensions = {
    LoadBalancer = aws_lb.this[each.key].arn_suffix
    TargetGroup  = aws_lb_target_group.this[each.key].arn_suffix
  }
}

resource "aws_cloudwatch_metric_alarm" "alb_latency" {
  for_each = local.alarms_full_enabled ? local.services : {}

  alarm_name          = "${each.value.name}-latency"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "TargetResponseTime"
  extended_statistic  = "p95"
  period              = 300
  evaluation_periods  = 2
  threshold           = var.alb_latency_threshold_seconds
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions

  dimensions = {
    LoadBalancer = aws_lb.this[each.key].arn_suffix
    TargetGroup  = aws_lb_target_group.this[each.key].arn_suffix
  }
}

resource "aws_cloudwatch_metric_alarm" "unhealthy_targets" {
  for_each = local.alarms_full_enabled ? local.services : {}

  alarm_name          = "${each.value.name}-unhealthy-targets"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "UnHealthyHostCount"
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions

  dimensions = {
    LoadBalancer = aws_lb.this[each.key].arn_suffix
    TargetGroup  = aws_lb_target_group.this[each.key].arn_suffix
  }
}

resource "aws_cloudwatch_metric_alarm" "ecs_cpu" {
  for_each = local.alarms_full_enabled ? local.services : {}

  alarm_name          = "${each.value.name}-ecs-cpu"
  namespace           = "AWS/ECS"
  metric_name         = "CPUUtilization"
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 2
  threshold           = var.autoscaling_cpu_target
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions

  dimensions = {
    ClusterName = aws_ecs_cluster.this[each.key].name
    ServiceName = aws_ecs_service.this[each.key].name
  }
}

resource "aws_cloudwatch_metric_alarm" "ecs_memory" {
  for_each = local.alarms_full_enabled ? local.services : {}

  alarm_name          = "${each.value.name}-ecs-memory"
  namespace           = "AWS/ECS"
  metric_name         = "MemoryUtilization"
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 2
  threshold           = var.autoscaling_memory_target
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions

  dimensions = {
    ClusterName = aws_ecs_cluster.this[each.key].name
    ServiceName = aws_ecs_service.this[each.key].name
  }
}

resource "aws_cloudwatch_metric_alarm" "ecs_running_tasks" {
  for_each = local.alarms_full_enabled && var.container_insights ? local.services : {}

  alarm_name          = "${each.value.name}-running-task-deficit"
  namespace           = "ECS/ContainerInsights"
  metric_name         = "RunningTaskCount"
  statistic           = "Minimum"
  period              = 60
  evaluation_periods  = 2
  threshold           = each.value.min_count
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions

  dimensions = {
    ClusterName = aws_ecs_cluster.this[each.key].name
    ServiceName = aws_ecs_service.this[each.key].name
  }
}

resource "aws_cloudwatch_metric_alarm" "nat_errors" {
  for_each = var.enable_alarms ? { for index, nat in aws_nat_gateway.this : tostring(index) => nat } : {}

  alarm_name          = "${local.resource_prefix}pinkfish-nat-${tonumber(each.key) + 1}-errors"
  namespace           = "AWS/NATGateway"
  metric_name         = "ErrorPortAllocation"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions

  dimensions = { NatGatewayId = each.value.id }
}

resource "aws_cloudwatch_metric_alarm" "docdb_connections" {
  for_each = var.enable_alarms ? { for index, instance in aws_docdb_cluster_instance.this : tostring(index) => instance } : {}

  alarm_name          = "${each.value.identifier}-connections"
  namespace           = "AWS/DocDB"
  metric_name         = "DatabaseConnections"
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 2
  threshold           = var.docdb_connections_threshold
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
  dimensions          = { DBInstanceIdentifier = each.value.identifier }
}

resource "aws_cloudwatch_metric_alarm" "docdb_memory" {
  for_each = var.enable_alarms ? { for index, instance in aws_docdb_cluster_instance.this : tostring(index) => instance } : {}

  alarm_name          = "${each.value.identifier}-freeable-memory"
  namespace           = "AWS/DocDB"
  metric_name         = "FreeableMemory"
  statistic           = "Minimum"
  period              = 300
  evaluation_periods  = 2
  threshold           = var.docdb_freeable_memory_threshold_bytes
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
  dimensions          = { DBInstanceIdentifier = each.value.identifier }
}

resource "aws_cloudwatch_metric_alarm" "docdb_replica_lag" {
  count = var.enable_alarms && var.docdb_instance_count > 1 ? 1 : 0

  alarm_name          = "${var.docdb_cluster_identifier}-replica-lag"
  namespace           = "AWS/DocDB"
  metric_name         = "DBClusterReplicaLagMaximum"
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 2
  threshold           = 5000
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
  dimensions          = { DBClusterIdentifier = aws_docdb_cluster.this.id }
}

resource "aws_cloudwatch_metric_alarm" "backup_failures" {
  count = var.enable_alarms && var.enable_backup ? 1 : 0

  alarm_name          = "${local.resource_prefix}pinkfish-backup-failures"
  namespace           = "AWS/Backup"
  metric_name         = "NumberOfBackupJobsFailed"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
  dimensions          = { ResourceType = "DocumentDB" }
}

resource "aws_cloudwatch_log_group" "ecs_deployment_events" {
  count = local.alarms_full_enabled ? 1 : 0

  name              = "/aws/events/${local.resource_prefix}pinkfish-ecs-deployments"
  retention_in_days = var.log_retention_days
  kms_key_id        = local.logs_kms_key_arn
}

resource "aws_cloudwatch_event_rule" "ecs_deployment_failed" {
  count = local.alarms_full_enabled ? 1 : 0

  name = "${local.resource_prefix}pinkfish-ecs-deployment-failed"
  event_pattern = jsonencode({
    source      = ["aws.ecs"]
    detail-type = ["ECS Deployment State Change"]
    detail = {
      eventName = ["SERVICE_DEPLOYMENT_FAILED"]
      clusterArn = [
        for cluster in aws_ecs_cluster.this : cluster.arn
      ]
    }
  })
}

resource "aws_cloudwatch_event_target" "ecs_deployment_failed" {
  count = local.alarms_full_enabled ? 1 : 0

  rule = aws_cloudwatch_event_rule.ecs_deployment_failed[0].name
  arn  = aws_cloudwatch_log_group.ecs_deployment_events[0].arn

  depends_on = [aws_cloudwatch_log_resource_policy.events]
}

resource "aws_cloudwatch_log_resource_policy" "events" {
  count = local.alarms_full_enabled ? 1 : 0

  policy_name = "${local.resource_prefix}pinkfish-events-${var.environment_name}"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "events.amazonaws.com" }
      Action    = ["logs:CreateLogStream", "logs:PutLogEvents"]
      Resource  = "${aws_cloudwatch_log_group.ecs_deployment_events[0].arn}:*"
    }]
  })
}

resource "aws_cloudwatch_log_metric_filter" "ecs_deployment_failed" {
  count = local.alarms_full_enabled ? 1 : 0

  name           = "ECSDeploymentFailed"
  pattern        = "{ $.detail.eventName = \"SERVICE_DEPLOYMENT_FAILED\" }"
  log_group_name = aws_cloudwatch_log_group.ecs_deployment_events[0].name

  metric_transformation {
    name      = "ECSDeploymentFailed"
    namespace = "Pinkfish"
    value     = "1"
  }
}

resource "aws_cloudwatch_metric_alarm" "ecs_deployment_failed" {
  count = local.alarms_full_enabled ? 1 : 0

  alarm_name          = "${local.resource_prefix}pinkfish-ecs-deployment-failed"
  namespace           = "Pinkfish"
  metric_name         = "ECSDeploymentFailed"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_actions
}
