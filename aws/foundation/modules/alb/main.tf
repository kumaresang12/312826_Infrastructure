# Security Group for ALB
resource "aws_security_group" "alb" {
  count = var.create_security_group ? 1 : 0

  name        = var.security_group_name != null ? var.security_group_name : "${var.name}-alb-sg"
  description = var.security_group_description
  vpc_id      = var.vpc_id

  tags = merge(var.tags, {
    Name = var.security_group_name != null ? var.security_group_name : "${var.name}-alb-sg"
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# Ingress rule for HTTP
resource "aws_security_group_rule" "alb_ingress_http" {
  count = var.create_security_group ? 1 : 0

  type              = "ingress"
  from_port         = 80
  to_port           = 80
  protocol          = "tcp"
  cidr_blocks       = var.ingress_cidr_blocks
  description       = "HTTP ingress"
  security_group_id = aws_security_group.alb[0].id
}

# Ingress rule for HTTPS
resource "aws_security_group_rule" "alb_ingress_https" {
  count = var.create_security_group ? 1 : 0

  type              = "ingress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = var.ingress_cidr_blocks
  description       = "HTTPS ingress"
  security_group_id = aws_security_group.alb[0].id
}

# Egress rule - HTTP outbound
resource "aws_security_group_rule" "alb_egress_http" {
  count = var.create_security_group ? 1 : 0

  type              = "egress"
  from_port         = 80
  to_port           = 80
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "HTTP outbound"
  security_group_id = aws_security_group.alb[0].id
}

# Egress rule - HTTPS outbound
resource "aws_security_group_rule" "alb_egress_https" {
  count = var.create_security_group ? 1 : 0

  type              = "egress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "HTTPS outbound"
  security_group_id = aws_security_group.alb[0].id
}

# Egress rule - All traffic within VPC
resource "aws_security_group_rule" "alb_egress_vpc" {
  count = var.create_security_group ? 1 : 0

  type              = "egress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  cidr_blocks       = [var.vpc_cidr_block]
  description       = "All traffic within VPC"
  security_group_id = aws_security_group.alb[0].id
}

# Application Load Balancer
resource "aws_lb" "this" {
  name               = var.name
  internal           = var.internal
  load_balancer_type = "application"
  security_groups    = var.create_security_group ? concat([aws_security_group.alb[0].id], var.security_group_ids) : var.security_group_ids
  subnets            = var.subnet_ids

  idle_timeout               = var.idle_timeout
  enable_deletion_protection = var.enable_deletion_protection
  enable_http2               = var.enable_http2
  drop_invalid_header_fields = var.drop_invalid_header_fields

  dynamic "access_logs" {
    for_each = var.enable_access_logs ? [1] : []
    content {
      bucket  = var.access_logs_bucket
      prefix  = var.access_logs_prefix
      enabled = true
    }
  }

  tags = merge(var.tags, {
    Name  = var.name
    airid = var.airid
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# HTTP Listener (port 80) - Redirect to HTTPS
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  # Security Headers (applied to all responses including redirects)
  routing_http_response_strict_transport_security_header_value = var.strict_transport_security_header
  routing_http_response_x_content_type_options_header_value    = var.x_content_type_options_header
  routing_http_response_x_frame_options_header_value           = var.x_frame_options_header
  routing_http_response_server_enabled                         = var.server_header_enabled

  # CSP - only set if a value is provided (empty string = skip)
  routing_http_response_content_security_policy_header_value = var.content_security_policy_header != "" ? var.content_security_policy_header : null

  default_action {
    type = "redirect"

    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }

  tags = merge(var.tags, {
    Name = "${var.name}-http-listener"
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# HTTPS Listener (port 443) - Fixed response 404
resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.this.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = var.ssl_policy
  certificate_arn   = var.certificate_arn

  # Security Headers (applied to all responses including 4XX/5XX)
  routing_http_response_strict_transport_security_header_value = var.strict_transport_security_header
  routing_http_response_x_content_type_options_header_value    = var.x_content_type_options_header
  routing_http_response_x_frame_options_header_value           = var.x_frame_options_header
  routing_http_response_server_enabled                         = var.server_header_enabled

  # CSP - only set if a value is provided (empty string = skip)
  routing_http_response_content_security_policy_header_value = var.content_security_policy_header != "" ? var.content_security_policy_header : null

  default_action {
    type = "fixed-response"

    fixed_response {
      content_type = "text/plain"
      message_body = "Not Found"
      status_code  = "404"
    }
  }

  tags = merge(var.tags, {
    Name = "${var.name}-https-listener"
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}
