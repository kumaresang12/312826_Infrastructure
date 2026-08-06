# =============================================================================
# AWS WAF
# =============================================================================
# The hostname check rule (priority 0) uses action { block {} } and actively
# rejects requests with an unexpected Host header.
#
# All managed rule groups use override_action { count {} } (monitoring mode):
# matched requests are visible in the WAF console and CloudWatch metrics but
# no traffic is blocked. To enforce a rule group, change count {} to none {}.
# =============================================================================

resource "aws_wafv2_web_acl" "this" {
  count = var.enable_waf ? 1 : 0

  name        = "${var.name}-waf"
  scope       = "REGIONAL"
  description = "WAF for ${var.name} - monitoring mode, count only"

  default_action {
    allow {}
  }

  # Priority 0: Block requests whose Host header does not match one of the
  # allowed hostnames. Evaluated before all managed rule groups. Only created
  # when waf_allowed_hostnames is non-empty.
  # The hostnames are joined into a regex alternation, e.g.:
  #   ^(devops03\.riai\.accenture\.com|devops03-minio\.riai\.accenture\.com)$
  dynamic "rule" {
    for_each = length(var.waf_allowed_hostnames) > 0 ? [var.waf_allowed_hostnames] : []
    content {
      name     = "BlockWrongHostname"
      priority = 0

      action {
        block {}
      }

      statement {
        not_statement {
          statement {
            regex_match_statement {
              regex_string = "^(${join("|", [for h in rule.value : replace(lower(h), ".", "\\.")])})$"
              field_to_match {
                single_header {
                  name = "host"
                }
              }
              text_transformation {
                priority = 0
                type     = "LOWERCASE"
              }
            }
          }
        }
      }

      visibility_config {
        sampled_requests_enabled   = true
        cloudwatch_metrics_enabled = true
        metric_name                = "BlockWrongHostname"
      }
    }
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

  tags = merge(var.tags, {
    Name = "${var.name}-waf"
  })
}

resource "aws_wafv2_web_acl_association" "this" {
  count = var.enable_waf ? 1 : 0

  resource_arn = aws_lb.this.arn
  web_acl_arn  = aws_wafv2_web_acl.this[0].arn
}

# WAF log group name MUST start with aws-waf-logs-
resource "aws_cloudwatch_log_group" "waf" {
  count = var.enable_waf ? 1 : 0

  name              = "aws-waf-logs-${var.name}"
  retention_in_days = var.waf_log_retention_days

  tags = var.tags
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# Fixed name + wildcard ARN => every stack writes an identical document, so
# PutResourcePolicy is idempotent and all WAF stacks share ONE of the 10
# CloudWatch Logs resource-policy slots per account/region.
resource "aws_cloudwatch_log_resource_policy" "waf" {
  count = var.enable_waf ? 1 : 0

  policy_name = "riai-waf-logs"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "delivery.logs.amazonaws.com" }
      Action    = ["logs:CreateLogStream", "logs:PutLogEvents"]
      Resource  = "arn:aws:logs:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:log-group:aws-waf-logs-*:*"
      Condition = {
        StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.current.account_id }
        ArnLike      = { "aws:SourceArn" = "arn:aws:logs:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:*" }
      }
    }]
  })

  # This policy is shared by every WAF stack (fixed name, idempotent document).
  # Block accidental deletion so destroying one environment cannot remove the
  # policy that all other environments still depend on.
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_wafv2_web_acl_logging_configuration" "this" {
  count = var.enable_waf ? 1 : 0

  log_destination_configs = [aws_cloudwatch_log_group.waf[0].arn]
  resource_arn            = aws_wafv2_web_acl.this[0].arn

  depends_on = [aws_cloudwatch_log_resource_policy.waf]
}
