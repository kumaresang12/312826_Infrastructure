# =============================================================================
# AWS WAF for Codegen-Apps ALB — Monitoring Mode (Count Only)
# =============================================================================
# All managed rule groups use override_action { count {} } so no traffic is
# blocked. Matched requests are visible in the WAF console (sampled requests)
# and CloudWatch metrics.
# To enforce, change count {} to none {} per rule group.
# =============================================================================

resource "aws_wafv2_web_acl" "codegen_apps" {
  count = var.enable_codegen_apps && var.codegen_apps_enable_waf ? 1 : 0

  name        = "${local.codegen_apps_name_prefix}-waf"
  scope       = "REGIONAL"
  description = "WAF for ${local.codegen_apps_name_prefix} ALB - monitoring mode, count only"

  default_action {
    allow {}
  }

  rule {
    name     = "AWSManagedRulesCommonRuleSet"
    priority = 1
    override_action {
      count {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesCommonRuleSet"
        vendor_name = "AWS"
      }
    }
    visibility_config {
      sampled_requests_enabled   = true
      cloudwatch_metrics_enabled = true
      metric_name                = "CommonRuleSet"
    }
  }

  rule {
    name     = "AWSManagedRulesKnownBadInputsRuleSet"
    priority = 2
    override_action {
      count {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesKnownBadInputsRuleSet"
        vendor_name = "AWS"
      }
    }
    visibility_config {
      sampled_requests_enabled   = true
      cloudwatch_metrics_enabled = true
      metric_name                = "KnownBadInputsRuleSet"
    }
  }

  rule {
    name     = "AWSManagedRulesSQLiRuleSet"
    priority = 3
    override_action {
      count {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesSQLiRuleSet"
        vendor_name = "AWS"
      }
    }
    visibility_config {
      sampled_requests_enabled   = true
      cloudwatch_metrics_enabled = true
      metric_name                = "SQLiRuleSet"
    }
  }

  rule {
    name     = "AWSManagedRulesLinuxRuleSet"
    priority = 4
    override_action {
      count {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesLinuxRuleSet"
        vendor_name = "AWS"
      }
    }
    visibility_config {
      sampled_requests_enabled   = true
      cloudwatch_metrics_enabled = true
      metric_name                = "LinuxRuleSet"
    }
  }

  rule {
    name     = "AWSManagedRulesAmazonIpReputationList"
    priority = 5
    override_action {
      count {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesAmazonIpReputationList"
        vendor_name = "AWS"
      }
    }
    visibility_config {
      sampled_requests_enabled   = true
      cloudwatch_metrics_enabled = true
      metric_name                = "IpReputationList"
    }
  }

  visibility_config {
    sampled_requests_enabled   = true
    cloudwatch_metrics_enabled = true
    metric_name                = "WAFWebACL"
  }

  tags = local.codegen_apps_tags
}

resource "aws_wafv2_web_acl_association" "codegen_apps" {
  count = var.enable_codegen_apps && var.codegen_apps_enable_waf ? 1 : 0

  resource_arn = aws_lb.codegen_apps[0].arn
  web_acl_arn  = aws_wafv2_web_acl.codegen_apps[0].arn
}

# WAF log group name MUST start with aws-waf-logs-
resource "aws_cloudwatch_log_group" "codegen_apps_waf" {
  count = var.enable_codegen_apps && var.codegen_apps_enable_waf ? 1 : 0

  name              = "aws-waf-logs-${local.codegen_apps_name_prefix}"
  retention_in_days = var.codegen_apps_waf_log_retention_days

  tags = local.codegen_apps_tags
}

resource "aws_cloudwatch_log_resource_policy" "codegen_apps_waf" {
  count = var.enable_codegen_apps && var.codegen_apps_enable_waf ? 1 : 0

  policy_name = "waf-logs-${local.codegen_apps_name_prefix}"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "delivery.logs.amazonaws.com" }
      Action    = ["logs:CreateLogStream", "logs:PutLogEvents"]
      Resource  = "${aws_cloudwatch_log_group.codegen_apps_waf[0].arn}:*"
    }]
  })
}

resource "aws_wafv2_web_acl_logging_configuration" "codegen_apps" {
  count = var.enable_codegen_apps && var.codegen_apps_enable_waf ? 1 : 0

  log_destination_configs = [aws_cloudwatch_log_group.codegen_apps_waf[0].arn]
  resource_arn            = aws_wafv2_web_acl.codegen_apps[0].arn

  depends_on = [aws_cloudwatch_log_resource_policy.codegen_apps_waf]
}
