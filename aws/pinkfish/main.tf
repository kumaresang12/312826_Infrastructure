provider "aws" {
  region              = var.aws_region
  allowed_account_ids = [var.expected_aws_account_id]

  default_tags {
    tags = local.common_tags
  }
}

resource "terraform_data" "configuration_guard" {
  input = {
    account     = data.aws_caller_identity.current.account_id
    environment = var.environment_type
  }

  lifecycle {
    precondition {
      condition     = data.aws_caller_identity.current.account_id == var.expected_aws_account_id
      error_message = "The active AWS account does not match expected_aws_account_id."
    }
    precondition {
      condition     = var.nat_gateway_count <= length(var.availability_zones)
      error_message = "nat_gateway_count cannot exceed the number of availability zones."
    }
    precondition {
      condition = (
        length(distinct(concat(var.public_subnet_cidrs, var.private_subnet_cidrs))) == 4 &&
        alltrue([
          for cidr in concat(var.public_subnet_cidrs, var.private_subnet_cidrs) :
          cidrcontains(var.vpc_cidr, cidrhost(cidr, 0))
        ]) &&
        alltrue(flatten([
          for index, cidr in concat(var.public_subnet_cidrs, var.private_subnet_cidrs) : [
            for other_index, other_cidr in concat(var.public_subnet_cidrs, var.private_subnet_cidrs) :
            index == other_index || (
              !cidrcontains(cidr, cidrhost(other_cidr, 0)) &&
              !cidrcontains(other_cidr, cidrhost(cidr, 0))
            )
          ]
        ]))
      )
      error_message = "Subnet CIDRs must be distinct and contained by vpc_cidr."
    }
    precondition {
      condition     = var.deployment_mode == "bootstrap" || var.environment_type != "production" || (var.nat_gateway_count >= 2 && var.docdb_instance_count >= 2 && var.pinkconnect.desired_count >= 2 && var.mcpfarm.desired_count >= 2)
      error_message = "Production in full mode requires two NAT gateways, two DocumentDB instances, and two tasks per service."
    }
    precondition {
      condition     = !var.enable_route53 || (var.route53_zone_id != "" && var.pinkconnect_hostname != "" && var.mcpfarm_hostname != "")
      error_message = "Route53 requires a zone ID and both canonical hostnames."
    }
    precondition {
      condition     = !var.enable_cloudfront || (var.enable_route53 && var.cloudfront_certificate_arn != "" && var.pinkconnect_origin_hostname != "")
      error_message = "CloudFront requires Route53, a us-east-1 certificate ARN, and a distinct origin hostname."
    }
    precondition {
      condition     = !var.enable_cloudfront || var.aws_region == "us-east-1"
      error_message = "This root manages CloudFront WAF with the regional provider and therefore requires us-east-1 when CloudFront is enabled."
    }
    precondition {
      condition     = !var.enable_alb_access_logs || var.alb_access_logs_bucket != ""
      error_message = "alb_access_logs_bucket is required when ALB access logging is enabled."
    }
    precondition {
      condition     = !var.enable_cloudfront_access_logs || (var.enable_cloudfront && var.cloudfront_logs_bucket_domain_name != "")
      error_message = "CloudFront access logging requires CloudFront and cloudfront_logs_bucket_domain_name."
    }
    precondition {
      condition     = contains(local.fargate_sizes[var.pinkconnect.cpu], var.pinkconnect.memory) && contains(local.fargate_sizes[var.mcpfarm.cpu], var.mcpfarm.memory)
      error_message = "Each service CPU/memory combination must be valid for Fargate."
    }
  }
}
