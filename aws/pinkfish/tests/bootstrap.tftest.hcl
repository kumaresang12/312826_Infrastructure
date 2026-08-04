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

run "bootstrap_creates_ecr_but_no_ecs" {
  command = plan

  variables {
    environment_name         = "sandbox01"
    environment_type         = "sandbox"
    deployment_mode          = "bootstrap"
    regional_certificate_arn = "arn:aws:acm:us-east-1:787673060237:certificate/00000000-0000-0000-0000-000000000000"
    enable_route53           = false
    enable_kms               = false
  }

  assert {
    condition     = length(aws_ecr_repository.this) == 2
    error_message = "Bootstrap mode must create both ECR repositories."
  }

  assert {
    condition     = length(aws_ecs_service.this) == 0
    error_message = "Bootstrap mode must not create ECS services."
  }

  assert {
    condition     = length(aws_ecs_cluster.this) == 0
    error_message = "Bootstrap mode must not create ECS clusters."
  }

  assert {
    condition     = length(aws_ecs_task_definition.this) == 0
    error_message = "Bootstrap mode must not create task definitions."
  }
}

run "bootstrap_creates_network_and_documentdb" {
  command = plan

  variables {
    environment_name         = "sandbox01"
    environment_type         = "sandbox"
    deployment_mode          = "bootstrap"
    regional_certificate_arn = "arn:aws:acm:us-east-1:787673060237:certificate/00000000-0000-0000-0000-000000000000"
    enable_route53           = false
    enable_kms               = false
  }

  assert {
    condition     = aws_vpc.this.cidr_block == "10.40.0.0/16"
    error_message = "Bootstrap mode must create the VPC."
  }

  assert {
    condition     = length(aws_docdb_cluster_instance.this) == 1
    error_message = "Bootstrap mode must create DocumentDB."
  }
}

run "bootstrap_deployment_mode_output" {
  command = plan

  variables {
    environment_name         = "sandbox01"
    environment_type         = "sandbox"
    deployment_mode          = "bootstrap"
    regional_certificate_arn = "arn:aws:acm:us-east-1:787673060237:certificate/00000000-0000-0000-0000-000000000000"
    enable_route53           = false
    enable_kms               = false
  }

  assert {
    condition     = output.deployment_mode == "bootstrap"
    error_message = "deployment_mode output must reflect the configured mode."
  }
}
