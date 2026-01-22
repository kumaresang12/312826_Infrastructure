# Data source to get available AWS services for VPC endpoints
data "aws_region" "current" {}

# Security group for VPC endpoints
resource "aws_security_group" "vpc_endpoints" {
  name        = "vpc-endpoints-sg"
  description = "Security group for VPC endpoints"
  vpc_id      = var.vpc_id

  ingress {
    description = "HTTPS from VPC CIDR"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, {
    Name = "vpc-endpoints-security-group"
  })
}

# EKS VPC Endpoint
resource "aws_vpc_endpoint" "eks" {
  count = var.enable_eks_endpoint ? 1 : 0

  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${data.aws_region.current.name}.eks"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = var.subnet_ids
  security_group_ids  = concat([aws_security_group.vpc_endpoints.id], var.security_group_ids)
  private_dns_enabled = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = "*"
        Action = [
          "eks:*"
        ]
        Resource = "*"
      }
    ]
  })

  tags = merge(var.tags, {
    Name = "eks-vpc-endpoint"
  })

  lifecycle {
    ignore_changes = [
      dns_options,
      subnet_configuration
    ]
  }
}

# EC2 VPC Endpoint
resource "aws_vpc_endpoint" "ec2" {
  count = var.enable_ec2_endpoint ? 1 : 0

  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${data.aws_region.current.name}.ec2"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = var.subnet_ids
  security_group_ids  = concat([aws_security_group.vpc_endpoints.id], var.security_group_ids)
  private_dns_enabled = true

  tags = merge(var.tags, {
    Name = "ec2-vpc-endpoint"
  })

  lifecycle {
    ignore_changes = [
      dns_options,
      subnet_configuration
    ]
  }
}

# ECR DKR VPC Endpoint
resource "aws_vpc_endpoint" "ecr_dkr" {
  count = var.enable_ecr_dkr_endpoint ? 1 : 0

  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${data.aws_region.current.name}.ecr.dkr"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = var.subnet_ids
  security_group_ids  = concat([aws_security_group.vpc_endpoints.id], var.security_group_ids)
  private_dns_enabled = true

  tags = merge(var.tags, {
    Name = "ecr-dkr-vpc-endpoint"
  })

  lifecycle {
    ignore_changes = [
      dns_options,
      subnet_configuration
    ]
  }
}

# ECR API VPC Endpoint
resource "aws_vpc_endpoint" "ecr_api" {
  count = var.enable_ecr_api_endpoint ? 1 : 0

  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${data.aws_region.current.name}.ecr.api"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = var.subnet_ids
  security_group_ids  = concat([aws_security_group.vpc_endpoints.id], var.security_group_ids)
  private_dns_enabled = true

  tags = merge(var.tags, {
    Name = "ecr-api-vpc-endpoint"
  })

  lifecycle {
    ignore_changes = [
      dns_options,
      subnet_configuration
    ]
  }
}

# S3 VPC Endpoint (Gateway type)
resource "aws_vpc_endpoint" "s3" {
  count = var.enable_s3_endpoint ? 1 : 0

  vpc_id            = var.vpc_id
  service_name      = "com.amazonaws.${data.aws_region.current.name}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = var.route_table_ids

  tags = merge(var.tags, {
    Name = "s3-vpc-endpoint"
  })

  lifecycle {
    ignore_changes = [
      dns_options,
      subnet_configuration
    ]
  }
}

# CloudWatch Logs VPC Endpoint
resource "aws_vpc_endpoint" "logs" {
  count = var.enable_logs_endpoint ? 1 : 0

  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${data.aws_region.current.name}.logs"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = var.subnet_ids
  security_group_ids  = concat([aws_security_group.vpc_endpoints.id], var.security_group_ids)
  private_dns_enabled = true

  tags = merge(var.tags, {
    Name = "logs-vpc-endpoint"
  })

  lifecycle {
    ignore_changes = [
      dns_options,
      subnet_configuration
    ]
  }
}

# STS VPC Endpoint
resource "aws_vpc_endpoint" "sts" {
  count = var.enable_sts_endpoint ? 1 : 0

  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${data.aws_region.current.name}.sts"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = var.subnet_ids
  security_group_ids  = concat([aws_security_group.vpc_endpoints.id], var.security_group_ids)
  private_dns_enabled = true

  tags = merge(var.tags, {
    Name = "sts-vpc-endpoint"
  })

  lifecycle {
    ignore_changes = [
      dns_options,
      subnet_configuration
    ]
  }
}