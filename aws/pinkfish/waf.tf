locals {
  regional_waf_rules = {
    common = {
      priority = 10
      name     = "AWSManagedRulesCommonRuleSet"
      metric   = "CommonRuleSet"
    }
    known_bad = {
      priority = 20
      name     = "AWSManagedRulesKnownBadInputsRuleSet"
      metric   = "KnownBadInputs"
    }
    reputation = {
      priority = 30
      name     = "AWSManagedRulesAmazonIpReputationList"
      metric   = "IpReputation"
    }
  }
}

resource "aws_wafv2_web_acl" "regional" {
  for_each = var.enable_waf ? local.service_definitions : {}

  name        = "${each.value.name}-waf"
  description = "Regional protections for ${each.value.name}"
  scope       = "REGIONAL"

  default_action {
    allow {}
  }

  dynamic "rule" {
    for_each = local.regional_waf_rules
    content {
      name     = rule.value.name
      priority = rule.value.priority
      override_action {
        none {}
      }
      statement {
        managed_rule_group_statement {
          name        = rule.value.name
          vendor_name = "AWS"
        }
      }
      visibility_config {
        cloudwatch_metrics_enabled = true
        sampled_requests_enabled   = true
        metric_name                = "${each.key}-${rule.value.metric}"
      }
    }
  }

  rule {
    name     = "RateLimit"
    priority = 100
    action {
      block {}
    }
    statement {
      rate_based_statement {
        aggregate_key_type = "IP"
        limit              = var.waf_rate_limit
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      sampled_requests_enabled   = true
      metric_name                = "${each.key}-RateLimit"
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    sampled_requests_enabled   = true
    metric_name                = "${each.key}-WAF"
  }
}

resource "aws_wafv2_web_acl_association" "regional" {
  for_each = var.enable_waf ? local.service_definitions : {}

  resource_arn = aws_lb.this[each.key].arn
  web_acl_arn  = aws_wafv2_web_acl.regional[each.key].arn
}

resource "aws_wafv2_web_acl" "cloudfront" {
  count = var.enable_cloudfront && var.enable_cloudfront_waf ? 1 : 0

  name  = "${local.resource_prefix}pinkconnect-edge-waf"
  scope = "CLOUDFRONT"

  default_action {
    allow {}
  }

  dynamic "rule" {
    for_each = local.regional_waf_rules
    content {
      name     = rule.value.name
      priority = rule.value.priority
      override_action {
        none {}
      }
      statement {
        managed_rule_group_statement {
          name        = rule.value.name
          vendor_name = "AWS"
        }
      }
      visibility_config {
        cloudwatch_metrics_enabled = true
        sampled_requests_enabled   = true
        metric_name                = "edge-${rule.value.metric}"
      }
    }
  }

  rule {
    name     = "RateLimit"
    priority = 100
    action {
      block {}
    }
    statement {
      rate_based_statement {
        aggregate_key_type = "IP"
        limit              = var.waf_rate_limit
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      sampled_requests_enabled   = true
      metric_name                = "edge-RateLimit"
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    sampled_requests_enabled   = true
    metric_name                = "pinkconnect-Edge-WAF"
  }
}

resource "aws_cloudwatch_log_group" "waf_regional" {
  for_each = var.enable_waf ? local.service_definitions : {}

  name              = "aws-waf-logs-${each.value.name}"
  retention_in_days = var.waf_log_retention_days
  kms_key_id        = local.logs_kms_key_arn
}

resource "aws_cloudwatch_log_group" "waf_cloudfront" {
  count = var.enable_cloudfront && var.enable_cloudfront_waf ? 1 : 0

  name              = "aws-waf-logs-${local.resource_prefix}pinkconnect-edge"
  retention_in_days = var.waf_log_retention_days
  kms_key_id        = local.logs_kms_key_arn
}

resource "aws_cloudwatch_log_resource_policy" "waf" {
  count = var.enable_waf || (var.enable_cloudfront && var.enable_cloudfront_waf) ? 1 : 0

  policy_name = "waf-logs-${local.resource_prefix}pinkfish-${var.environment_name}"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "delivery.logs.amazonaws.com" }
      Action    = ["logs:CreateLogStream", "logs:PutLogEvents"]
      Resource = concat(
        [for group in aws_cloudwatch_log_group.waf_regional : "${group.arn}:*"],
        [for group in aws_cloudwatch_log_group.waf_cloudfront : "${group.arn}:*"]
      )
    }]
  })
}

resource "aws_wafv2_web_acl_logging_configuration" "regional" {
  for_each = var.enable_waf ? local.service_definitions : {}

  resource_arn            = aws_wafv2_web_acl.regional[each.key].arn
  log_destination_configs = [aws_cloudwatch_log_group.waf_regional[each.key].arn]

  depends_on = [aws_cloudwatch_log_resource_policy.waf]
}

resource "aws_wafv2_web_acl_logging_configuration" "cloudfront" {
  count = var.enable_cloudfront && var.enable_cloudfront_waf ? 1 : 0

  resource_arn            = aws_wafv2_web_acl.cloudfront[0].arn
  log_destination_configs = [aws_cloudwatch_log_group.waf_cloudfront[0].arn]

  depends_on = [aws_cloudwatch_log_resource_policy.waf]
}
