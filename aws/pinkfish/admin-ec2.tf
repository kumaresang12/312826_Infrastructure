# =============================================================================
# Pinkfish Admin App — EC2 instance with user_data bootstrap
# Replicates the manual rai-demo-tools EC2 setup in a reproducible way.
# Gated by local.is_full_mode AND var.enable_admin_app.
# =============================================================================

# ---------------------------------------------------------------------------
# AMI — latest Amazon Linux 2023 x86_64
# ---------------------------------------------------------------------------

data "aws_ami" "al2023" {
  count = local.admin_app_enabled ? 1 : 0

  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-kernel-*-x86_64"]
  }

  filter {
    name   = "state"
    values = ["available"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
}

# ---------------------------------------------------------------------------
# Security Group — SSH + port 3000 from VPN only
# ---------------------------------------------------------------------------

resource "aws_security_group" "admin_app" {
  count = local.admin_app_enabled ? 1 : 0

  name        = "${local.resource_prefix}pinkfish-admin-sg"
  description = "Pinkfish admin app - VPN access only"
  vpc_id      = aws_vpc.this.id

  tags = merge(local.common_tags, {
    Name = "${local.resource_prefix}pinkfish-admin-sg"
  })
}

resource "aws_vpc_security_group_ingress_rule" "admin_ssh" {
  count = local.admin_app_enabled ? 1 : 0

  security_group_id = aws_security_group.admin_app[0].id
  cidr_ipv4         = var.vpn_cidr
  from_port         = 22
  to_port           = 22
  ip_protocol       = "tcp"
  description       = "SSH from VPN"
}

resource "aws_vpc_security_group_ingress_rule" "admin_app_ui" {
  count = local.admin_app_enabled ? 1 : 0

  security_group_id = aws_security_group.admin_app[0].id
  cidr_ipv4         = var.vpn_cidr
  from_port         = 3000
  to_port           = 3000
  ip_protocol       = "tcp"
  description       = "Admin app UI from VPN"
}

resource "aws_vpc_security_group_egress_rule" "admin_https" {
  count = local.admin_app_enabled ? 1 : 0

  security_group_id = aws_security_group.admin_app[0].id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
  description       = "HTTPS to S3 (VPC endpoint), SSM, pinkconnect ALB"
}

resource "aws_vpc_security_group_egress_rule" "admin_dns_udp" {
  count = local.admin_app_enabled ? 1 : 0

  security_group_id = aws_security_group.admin_app[0].id
  cidr_ipv4         = var.vpc_cidr
  from_port         = 53
  to_port           = 53
  ip_protocol       = "udp"
  description       = "DNS resolution"
}

resource "aws_vpc_security_group_egress_rule" "admin_dns_tcp" {
  count = local.admin_app_enabled ? 1 : 0

  security_group_id = aws_security_group.admin_app[0].id
  cidr_ipv4         = var.vpc_cidr
  from_port         = 53
  to_port           = 53
  ip_protocol       = "tcp"
  description       = "DNS resolution (TCP)"
}

# ---------------------------------------------------------------------------
# IAM Role — SSM read for private key, SSM Session Manager
# ---------------------------------------------------------------------------

resource "aws_iam_role" "admin_app" {
  count = local.admin_app_enabled ? 1 : 0

  name = "${local.resource_prefix}pinkfish-admin-ec2"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy" "admin_app" {
  count = local.admin_app_enabled ? 1 : 0

  name = "pinkfish-admin-access"
  role = aws_iam_role.admin_app[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadRuntimeSecrets"
        Effect = "Allow"
        Action = [
          "ssm:GetParameter",
          "ssm:GetParameters"
        ]
        Resource = "arn:${data.aws_partition.current.partition}:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter${local.ssm_prefix}/runtime/*"
      },
      {
        Sid    = "SSMSessionManager"
        Effect = "Allow"
        Action = [
          "ssmmessages:CreateControlChannel",
          "ssmmessages:CreateDataChannel",
          "ssmmessages:OpenControlChannel",
          "ssmmessages:OpenDataChannel",
          "ssm:UpdateInstanceInformation"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_iam_instance_profile" "admin_app" {
  count = local.admin_app_enabled ? 1 : 0

  name = "${local.resource_prefix}pinkfish-admin-ec2"
  role = aws_iam_role.admin_app[0].name
}

# ---------------------------------------------------------------------------
# EC2 Instance — private subnet, user_data bootstraps the admin app
# ---------------------------------------------------------------------------

resource "aws_instance" "admin_app" {
  count = local.admin_app_enabled ? 1 : 0

  ami                    = data.aws_ami.al2023[0].id
  instance_type          = var.admin_app_instance_type
  subnet_id              = aws_subnet.private[0].id
  vpc_security_group_ids = [aws_security_group.admin_app[0].id]
  iam_instance_profile   = aws_iam_instance_profile.admin_app[0].name
  key_name               = var.admin_app_key_name != "" ? var.admin_app_key_name : null

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
    http_endpoint               = "enabled"
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 20
    encrypted             = true
    delete_on_termination = true
  }

  user_data_base64 = base64encode(templatefile("${path.module}/templates/admin-app-userdata.sh", {
    aws_region      = var.aws_region
    ssm_prefix      = local.ssm_prefix
    pinkconnect_url = local.pinkconnect_url
  }))

  tags = merge(local.common_tags, {
    Name = "${local.resource_prefix}pinkfish-admin"
  })

  lifecycle {
    ignore_changes = [ami]
  }
}
