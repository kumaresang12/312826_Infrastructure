# =============================================================================
# Security groups — created in both modes for import compatibility and ALB deps
# =============================================================================

resource "aws_security_group" "alb" {
  for_each = local.service_definitions

  name        = "${each.value.name}-alb-sg"
  description = "Public ingress for ${each.value.name}"
  vpc_id      = aws_vpc.this.id
}

resource "aws_vpc_security_group_ingress_rule" "alb_https" {
  for_each = {
    for pair in setproduct(keys(local.service_definitions), var.allowed_alb_ingress_cidrs) :
    "${pair[0]}-${replace(pair[1], "/", "_")}" => { service = pair[0], cidr = pair[1] }
  }

  security_group_id = aws_security_group.alb[each.value.service].id
  cidr_ipv4         = each.value.cidr
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
  description       = "Allowed HTTPS client"
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  for_each = {
    for pair in setproduct(keys(local.service_definitions), var.allowed_alb_ingress_cidrs) :
    "${pair[0]}-${replace(pair[1], "/", "_")}" => { service = pair[0], cidr = pair[1] }
  }

  security_group_id = aws_security_group.alb[each.value.service].id
  cidr_ipv4         = each.value.cidr
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
  description       = "HTTP redirect only"
}

resource "aws_security_group" "task" {
  for_each = local.service_definitions

  name        = "${each.value.name}-task-sg"
  description = "Fargate tasks for ${each.value.name}"
  vpc_id      = aws_vpc.this.id
}

resource "aws_vpc_security_group_ingress_rule" "task_from_alb" {
  for_each = local.service_definitions

  security_group_id            = aws_security_group.task[each.key].id
  referenced_security_group_id = aws_security_group.alb[each.key].id
  from_port                    = each.value.container_port
  to_port                      = each.value.container_port
  ip_protocol                  = "tcp"
  description                  = "ALB health checks and traffic"
}

resource "aws_vpc_security_group_egress_rule" "alb_to_task" {
  for_each = local.service_definitions

  security_group_id            = aws_security_group.alb[each.key].id
  referenced_security_group_id = aws_security_group.task[each.key].id
  from_port                    = each.value.container_port
  to_port                      = each.value.container_port
  ip_protocol                  = "tcp"
  description                  = "Forward traffic to ECS tasks"
}

resource "aws_vpc_security_group_egress_rule" "task_https" {
  for_each = local.service_definitions

  security_group_id = aws_security_group.task[each.key].id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
  description       = "ECR, AWS APIs, PinkConnect, and approved vendor APIs"
}

resource "aws_vpc_security_group_egress_rule" "task_dns_udp" {
  for_each = local.service_definitions

  security_group_id = aws_security_group.task[each.key].id
  cidr_ipv4         = var.vpc_cidr
  from_port         = 53
  to_port           = 53
  ip_protocol       = "udp"
  description       = "DNS resolution (UDP)"
}

resource "aws_vpc_security_group_egress_rule" "task_dns_tcp" {
  for_each = local.service_definitions

  security_group_id = aws_security_group.task[each.key].id
  cidr_ipv4         = var.vpc_cidr
  from_port         = 53
  to_port           = 53
  ip_protocol       = "tcp"
  description       = "DNS resolution (TCP)"
}

resource "aws_security_group" "documentdb" {
  name        = "${local.resource_prefix}pinkconnect-docdb-sg"
  description = "DocumentDB access from PinkConnect tasks only"
  vpc_id      = aws_vpc.this.id
}

resource "aws_vpc_security_group_ingress_rule" "documentdb_from_pinkconnect" {
  security_group_id            = aws_security_group.documentdb.id
  referenced_security_group_id = aws_security_group.task["pinkconnect"].id
  from_port                    = 27017
  to_port                      = 27017
  ip_protocol                  = "tcp"
  description                  = "PinkConnect task access to DocumentDB"
}

resource "aws_vpc_security_group_egress_rule" "pinkconnect_to_documentdb" {
  security_group_id            = aws_security_group.task["pinkconnect"].id
  referenced_security_group_id = aws_security_group.documentdb.id
  from_port                    = 27017
  to_port                      = 27017
  ip_protocol                  = "tcp"
  description                  = "PinkConnect egress to DocumentDB"
}
