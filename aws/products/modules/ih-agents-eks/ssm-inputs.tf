locals {
  ssm_prefix = "/${var.environment_name}/riai"
}

data "aws_ssm_parameter" "vpc_id" {
  name = "${local.ssm_prefix}/network/vpc_id"
}

data "aws_ssm_parameter" "vpc_cidr" {
  name = "${local.ssm_prefix}/network/vpc_cidr"
}

data "aws_ssm_parameter" "subnet_ids" {
  name = "${local.ssm_prefix}/network/eks_subnet_ids"
}

locals {
  resolved_vpc_id     = data.aws_ssm_parameter.vpc_id.value
  resolved_vpc_cidr   = data.aws_ssm_parameter.vpc_cidr.value
  resolved_subnet_ids = split(",", data.aws_ssm_parameter.subnet_ids.value)
}
