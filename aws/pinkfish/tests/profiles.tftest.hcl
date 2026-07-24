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

run "sandbox_profile" {
  command = plan

  variables {
    environment_name         = "sandbox01"
    environment_type         = "sandbox"
    regional_certificate_arn = "arn:aws:acm:us-east-1:787673060237:certificate/00000000-0000-0000-0000-000000000000"
    enable_route53           = false
    enable_kms               = false
    nat_gateway_count        = 1
  }

  assert {
    condition     = length(aws_nat_gateway.this) == 1
    error_message = "The sandbox profile must use one NAT gateway."
  }

  assert {
    condition     = aws_lb_listener.https["pinkconnect"].ssl_policy == "ELBSecurityPolicy-TLS13-1-2-2021-06"
    error_message = "PinkConnect must retain the approved TLS policy."
  }

  assert {
    condition     = strcontains(aws_ecs_task_definition.this["pinkconnect"].container_definitions, "@sha256:")
    error_message = "Task definitions must use digest-pinned images."
  }
}

run "production_profile" {
  command = plan

  variables {
    environment_name         = "production01"
    environment_type         = "production"
    regional_certificate_arn = "arn:aws:acm:us-east-1:787673060237:certificate/00000000-0000-0000-0000-000000000000"
    enable_route53           = false
    enable_kms               = false
    nat_gateway_count        = 2
    docdb_instance_count     = 2
    pinkconnect = {
      cpu            = 1024
      memory         = 2048
      container_port = 8090
      desired_count  = 2
      min_count      = 2
      max_count      = 10
      health_path    = "/health/ready"
      health_matcher = "200"
    }
    mcpfarm = {
      cpu            = 1024
      memory         = 2048
      container_port = 3020
      desired_count  = 2
      min_count      = 2
      max_count      = 10
      health_path    = "/"
      health_matcher = "200-499"
    }
  }

  assert {
    condition     = length(aws_nat_gateway.this) == 2 && length(aws_docdb_cluster_instance.this) == 2
    error_message = "The production profile must provide multi-AZ egress and DocumentDB capacity."
  }
}
