# =============================================================================
# ECS clusters, task definitions, services, and autoscaling
# Gated: ECS services, task definitions, and autoscaling require full mode.
# Clusters and log groups are created in both modes for ALB target group deps.
# =============================================================================

resource "aws_ecs_cluster" "this" {
  for_each = local.is_full_mode ? local.services : {}

  name = each.value.name

  setting {
    name  = "containerInsights"
    value = var.container_insights ? "enabled" : "disabled"
  }
}

resource "aws_ecs_cluster_capacity_providers" "this" {
  for_each = local.is_full_mode ? local.services : {}

  cluster_name       = aws_ecs_cluster.this[each.key].name
  capacity_providers = var.enable_fargate_spot ? ["FARGATE", "FARGATE_SPOT"] : ["FARGATE"]

  default_capacity_provider_strategy {
    capacity_provider = "FARGATE"
    base              = 1
    weight            = 1
  }
}

resource "aws_cloudwatch_log_group" "service" {
  for_each = local.is_full_mode ? local.services : {}

  name              = "/aws/ecs/${each.value.name}"
  retention_in_days = var.log_retention_days
  kms_key_id        = local.logs_kms_key_arn
}

resource "aws_iam_role" "execution" {
  for_each = local.is_full_mode ? local.services : {}

  name = "${each.value.name}-execution"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "execution" {
  for_each = local.is_full_mode ? local.services : {}

  role       = aws_iam_role.execution[each.key].name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role_policy" "runtime_parameters" {
  for_each = local.is_full_mode ? local.services : {}

  name = "runtime-parameters"
  role = aws_iam_role.execution[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [{
        Sid      = "ReadRuntimeParameters"
        Effect   = "Allow"
        Action   = ["ssm:GetParameter", "ssm:GetParameters"]
        Resource = values(local.runtime_parameter_arns)
      }],
      length(setunion(var.runtime_ssm_kms_key_arns, var.enable_kms ? toset([aws_kms_key.infrastructure[0].arn]) : toset([]))) > 0 ? [{
        Sid      = "DecryptRuntimeParameters"
        Effect   = "Allow"
        Action   = ["kms:Decrypt"]
        Resource = setunion(var.runtime_ssm_kms_key_arns, var.enable_kms ? toset([aws_kms_key.infrastructure[0].arn]) : toset([]))
        Condition = {
          StringEquals = {
            "kms:ViaService" = "ssm.${var.aws_region}.amazonaws.com"
          }
        }
      }] : []
    )
  })
}

resource "aws_iam_role" "task" {
  for_each = local.is_full_mode ? local.services : {}

  name = "${each.value.name}-task"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "pinkconnect_secrets" {
  count = local.is_full_mode ? 1 : 0

  name = "connection-secret-store"
  role = aws_iam_role.task["pinkconnect"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ManageConnectionSecrets"
        Effect = "Allow"
        Action = [
          "secretsmanager:CreateSecret",
          "secretsmanager:DeleteSecret",
          "secretsmanager:DescribeSecret",
          "secretsmanager:GetSecretValue",
          "secretsmanager:PutSecretValue",
          "secretsmanager:RestoreSecret",
          "secretsmanager:TagResource",
          "secretsmanager:UntagResource",
          "secretsmanager:UpdateSecret"
        ]
        Resource = "arn:${data.aws_partition.current.partition}:secretsmanager:${var.aws_region}:${data.aws_caller_identity.current.account_id}:secret:${var.pinkconnect_secret_store_prefix}/*"
      },
      {
        Sid      = "ListSecrets"
        Effect   = "Allow"
        Action   = ["secretsmanager:ListSecrets"]
        Resource = "*"
      }
    ]
  })
}

locals {
  pinkconnect_environment = [
    { name = "PORT", value = tostring(var.pinkconnect.container_port) },
    { name = "MONGODB_DATABASE", value = var.docdb_database_name },
    { name = "CALLBACK_URL", value = "${local.pinkconnect_url}${var.pinkconnect_callback_path}" },
    { name = "SECRET_STORE_PROVIDER", value = "aws" },
    { name = "SECRET_STORE_PREFIX", value = var.pinkconnect_secret_store_prefix },
    { name = "AUTH_MODE", value = var.pinkconnect_auth_mode },
    { name = "JWKS_URL", value = var.pinkconnect_jwks_url },
    { name = "JWT_ISSUER", value = var.pinkconnect_jwt_issuer },
    { name = "JWT_AUDIENCE", value = var.pinkconnect_jwt_audience },
    { name = "USAGE_TRACKING_ENABLED", value = tostring(var.pinkconnect_usage_tracking_enabled) }
  ]

  pinkconnect_secrets = [
    { name = "MONGODB_URI", valueFrom = local.runtime_parameter_arns.mongodb_uri },
    { name = "ADMIN_TOKEN", valueFrom = local.runtime_parameter_arns.admin_token },
    { name = "OAUTH_ENCRYPTION_KEY", valueFrom = local.runtime_parameter_arns.oauth_encryption_key },
    { name = "TOKEN_ENCRYPTION_KEY", valueFrom = local.runtime_parameter_arns.token_encryption_key },
    { name = "JWT_PUBLIC_KEY", valueFrom = local.runtime_parameter_arns.jwt_public_key }
  ]

  mcpfarm_environment = [
    { name = "PORT", value = tostring(var.mcpfarm.container_port) },
    { name = "CONNECT_URL", value = local.pinkconnect_url },
    { name = "RATE_LIMITER_BACKEND", value = var.mcpfarm_rate_limiter_backend }
  ]

  mcpfarm_secrets = concat(
    [{ name = "JWT_PUBLIC_KEY", valueFrom = local.runtime_parameter_arns.jwt_public_key }],
    var.mcpfarm_rate_limiter_backend == "upstash" ? [
      { name = "UPSTASH_RATELIMIT_REDIS_URL", valueFrom = local.runtime_parameter_arns.upstash_ratelimit_redis_url },
      { name = "UPSTASH_RATELIMIT_REDIS_TOKEN", valueFrom = local.runtime_parameter_arns.upstash_ratelimit_redis_token }
    ] : []
  )

  container_environment = {
    pinkconnect = local.pinkconnect_environment
    mcpfarm     = local.mcpfarm_environment
  }

  container_secrets = {
    pinkconnect = local.pinkconnect_secrets
    mcpfarm     = local.mcpfarm_secrets
  }
}

resource "aws_ecs_task_definition" "this" {
  for_each = local.is_full_mode ? local.services : {}

  family                   = each.value.name
  cpu                      = tostring(each.value.cpu)
  memory                   = tostring(each.value.memory)
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  execution_role_arn       = aws_iam_role.execution[each.key].arn
  task_role_arn            = aws_iam_role.task[each.key].arn

  runtime_platform {
    cpu_architecture        = "ARM64"
    operating_system_family = "LINUX"
  }

  container_definitions = jsonencode([{
    name      = each.value.name
    image     = each.value.image
    essential = true
    portMappings = [{
      name          = "http"
      containerPort = each.value.container_port
      hostPort      = each.value.container_port
      protocol      = "tcp"
      appProtocol   = "http"
    }]
    environment = local.container_environment[each.key]
    secrets     = local.container_secrets[each.key]
    linuxParameters = {
      initProcessEnabled = true
    }
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.service[each.key].name
        awslogs-region        = var.aws_region
        awslogs-stream-prefix = "ecs"
      }
    }
  }])

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_ecs_service" "this" {
  for_each = local.is_full_mode ? local.services : {}

  name                               = each.value.name
  cluster                            = aws_ecs_cluster.this[each.key].id
  task_definition                    = aws_ecs_task_definition.this[each.key].arn
  desired_count                      = each.value.desired_count
  platform_version                   = "LATEST"
  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200
  health_check_grace_period_seconds  = 60
  enable_ecs_managed_tags            = true
  propagate_tags                     = "SERVICE"

  capacity_provider_strategy {
    capacity_provider = "FARGATE"
    base              = 1
    weight            = 1
  }

  dynamic "capacity_provider_strategy" {
    for_each = var.enable_fargate_spot ? [1] : []
    content {
      capacity_provider = "FARGATE_SPOT"
      base              = 0
      weight            = 1
    }
  }

  network_configuration {
    assign_public_ip = false
    subnets          = aws_subnet.private[*].id
    security_groups  = [aws_security_group.task[each.key].id]
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.this[each.key].arn
    container_name   = each.value.name
    container_port   = each.value.container_port
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  lifecycle {
    ignore_changes = [desired_count]
  }

  depends_on = [
    aws_lb_listener.https,
    aws_ecs_cluster_capacity_providers.this,
    aws_iam_role_policy_attachment.execution,
    aws_iam_role_policy.runtime_parameters
  ]
}

resource "aws_appautoscaling_target" "this" {
  for_each = local.is_full_mode ? local.services : {}

  max_capacity       = each.value.max_count
  min_capacity       = each.value.min_count
  resource_id        = "service/${aws_ecs_cluster.this[each.key].name}/${aws_ecs_service.this[each.key].name}"
  scalable_dimension = "ecs:service:DesiredCount"
  service_namespace  = "ecs"
}

resource "aws_appautoscaling_policy" "cpu" {
  for_each = local.is_full_mode ? local.services : {}

  name               = "${each.value.name}-cpu"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.this[each.key].resource_id
  scalable_dimension = aws_appautoscaling_target.this[each.key].scalable_dimension
  service_namespace  = aws_appautoscaling_target.this[each.key].service_namespace

  target_tracking_scaling_policy_configuration {
    target_value       = var.autoscaling_cpu_target
    scale_in_cooldown  = var.autoscaling_scale_in_cooldown
    scale_out_cooldown = var.autoscaling_scale_out_cooldown
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }
  }
}

resource "aws_appautoscaling_policy" "memory" {
  for_each = local.is_full_mode ? local.services : {}

  name               = "${each.value.name}-memory"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.this[each.key].resource_id
  scalable_dimension = aws_appautoscaling_target.this[each.key].scalable_dimension
  service_namespace  = aws_appautoscaling_target.this[each.key].service_namespace

  target_tracking_scaling_policy_configuration {
    target_value       = var.autoscaling_memory_target
    scale_in_cooldown  = var.autoscaling_scale_in_cooldown
    scale_out_cooldown = var.autoscaling_scale_out_cooldown
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageMemoryUtilization"
    }
  }
}
