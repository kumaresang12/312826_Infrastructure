# =============================================================================
# Dynatrace RUM Agent - ALB Listener Rules
# =============================================================================
# Routes Dynatrace RUM JS agent requests (/ruxitagentjs_*, /rb_*) to the
# correct application path based on the Referer header.
# =============================================================================

resource "aws_lb_listener_rule" "dynatrace_rum_marketplace" {
  count        = var.enable_rum_listener_rules ? 1 : 0
  listener_arn = data.aws_ssm_parameter.alb_https_listener_arn[0].value
  priority     = 210

  action {
    type = "redirect"
    redirect {
      path        = "/riai/marketplace-ui/#{path}"
      status_code = "HTTP_302"
    }
  }

  condition {
    path_pattern {
      values = ["/ruxitagentjs_*", "/rb_*"]
    }
  }

  condition {
    http_header {
      http_header_name = "Referer"
      values           = ["*marketplace-ui*"]
    }
  }

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-dt-rum-marketplace"
  })
}

resource "aws_lb_listener_rule" "dynatrace_rum_canvas" {
  count        = var.enable_rum_listener_rules ? 1 : 0
  listener_arn = data.aws_ssm_parameter.alb_https_listener_arn[0].value
  priority     = 211

  action {
    type = "redirect"
    redirect {
      path        = "/riai/canvas-web/#{path}"
      status_code = "HTTP_302"
    }
  }

  condition {
    path_pattern {
      values = ["/ruxitagentjs_*", "/rb_*"]
    }
  }

  condition {
    http_header {
      http_header_name = "Referer"
      values           = ["*canvas-web*"]
    }
  }

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-dt-rum-canvas"
  })
}
