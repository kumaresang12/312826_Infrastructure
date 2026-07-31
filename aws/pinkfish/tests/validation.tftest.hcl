mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "787673060237"
      arn        = "arn:aws:iam::787673060237:user/test"
      user_id    = "test"
    }
  }

  mock_data "aws_partition" {
    defaults = {
      partition  = "aws"
      dns_suffix = "amazonaws.com"
    }
  }

  mock_data "aws_ssm_parameter" {
    defaults = {
      value = "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    }
  }
}

run "reject_under_resilient_production" {
  command = plan

  variables {
    environment_name         = "production01"
    environment_type         = "production"
    regional_certificate_arn = "arn:aws:acm:us-east-1:787673060237:certificate/00000000-0000-0000-0000-000000000000"
    enable_route53           = false
    nat_gateway_count        = 1
    docdb_instance_count     = 1
  }

  expect_failures = [terraform_data.configuration_guard]
}

run "reject_invalid_environment_type" {
  command = plan

  variables {
    environment_name         = "invalid01"
    environment_type         = "invalid"
    regional_certificate_arn = "arn:aws:acm:us-east-1:787673060237:certificate/00000000-0000-0000-0000-000000000000"
    enable_route53           = false
  }

  expect_failures = [var.environment_type]
}
