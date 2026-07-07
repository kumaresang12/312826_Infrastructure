# =============================================================================
# Neptune Analytics Graph for Enterprise Memory
# =============================================================================
# Creates a Neptune Analytics Graph database for Enterprise Memory with:
# - Empty graph with zero replicas and 32 m-NCU capacity
# - Private endpoint (no public connectivity)
# - Deletion protection enabled
# - Security group allowing access from EKS cluster
# =============================================================================

# -----------------------------------------------------------------------------
# Security Group for Neptune Analytics
# -----------------------------------------------------------------------------

resource "aws_security_group" "neptune_analytics" {
  count = var.enable_neptune_analytics ? 1 : 0

  name        = "${var.environment_name}-riai-enterprise-memory-neptune-sg"
  description = "Security group for Neptune Analytics Graph (Enterprise Memory)"
  vpc_id      = var.vpc_id

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-enterprise-memory-neptune-sg"
  })
}

# Inbound rule: Allow HTTPS (443) from EKS cluster security group
resource "aws_vpc_security_group_ingress_rule" "neptune_analytics_https_from_eks" {
  count = var.enable_neptune_analytics ? 1 : 0

  security_group_id            = aws_security_group.neptune_analytics[0].id
  description                  = "Allow HTTPS from EKS cluster"
  from_port                    = 443
  to_port                      = 443
  ip_protocol                  = "tcp"
  referenced_security_group_id = var.eks_cluster_security_group_id

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-enterprise-memory-neptune-from-eks"
  })
}

# Outbound rule: Allow HTTPS (443) to internet
resource "aws_vpc_security_group_egress_rule" "neptune_analytics_https_outbound" {
  count = var.enable_neptune_analytics ? 1 : 0

  security_group_id = aws_security_group.neptune_analytics[0].id
  description       = "Allow HTTPS to internet"
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
  cidr_ipv4         = "0.0.0.0/0"

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-enterprise-memory-neptune-https-out"
  })
}

# Outbound rule: Allow HTTP (80) to internet
resource "aws_vpc_security_group_egress_rule" "neptune_analytics_http_outbound" {
  count = var.enable_neptune_analytics ? 1 : 0

  security_group_id = aws_security_group.neptune_analytics[0].id
  description       = "Allow HTTP to internet"
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
  cidr_ipv4         = "0.0.0.0/0"

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-enterprise-memory-neptune-http-out"
  })
}

# -----------------------------------------------------------------------------
# Neptune Analytics Graph (via CloudFormation)
# -----------------------------------------------------------------------------
# Note: Using CloudFormation because OpenTofu AWS provider doesn't support
# aws_neptuneanalytics_graph resource type yet (as of provider version 5.x)

resource "aws_cloudformation_stack" "neptune_analytics_graph" {
  count = var.enable_neptune_analytics ? 1 : 0

  name = "${var.environment_name}-riai-enterprise-memory-neptune-stack"

  template_body = jsonencode({
    AWSTemplateFormatVersion = "2010-09-09"
    Description = "Neptune Analytics Graph for Enterprise Memory"
    
    Resources = {
      NeptuneAnalyticsGraph = {
        Type = "AWS::NeptuneGraph::Graph"
        Properties = {
          GraphName = "${var.environment_name}-riai-enterprise-memory-graph"
          ProvisionedMemory = 32
          ReplicaCount = 0
          DeletionProtection = true
          PublicConnectivity = false
          VectorSearchConfiguration = {
            VectorSearchDimension = 0
          }
          Tags = [
            for key, value in merge(local.module_tags, {
              Name = "${var.environment_name}-riai-enterprise-memory-graph"
            }) : {
              Key   = key
              Value = value
            }
          ]
        }
      }
      
      NeptunePrivateGraphEndpoint = {
        Type = "AWS::NeptuneGraph::PrivateGraphEndpoint"
        Properties = {
          GraphIdentifier = { Ref = "NeptuneAnalyticsGraph" }
          VpcId = var.vpc_id
          SubnetIds = slice(var.private_subnet_ids, 0, min(2, length(var.private_subnet_ids)))
          SecurityGroupIds = [aws_security_group.neptune_analytics[0].id]
        }
      }
    }
    
    Outputs = {
      GraphId = {
        Description = "Neptune Analytics Graph ID"
        Value = { Ref = "NeptuneAnalyticsGraph" }
      }
      GraphArn = {
        Description = "Neptune Analytics Graph ARN"
        Value = { "Fn::GetAtt" = ["NeptuneAnalyticsGraph", "GraphArn"] }
      }
      GraphEndpoint = {
        Description = "Neptune Analytics Graph Endpoint"
        Value = { "Fn::GetAtt" = ["NeptuneAnalyticsGraph", "Endpoint"] }
      }
      PrivateEndpointId = {
        Description = "Private Graph Endpoint ID"
        Value = { Ref = "NeptunePrivateGraphEndpoint" }
      }
    }
  })

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-enterprise-memory-neptune-stack"
  })
}

# -----------------------------------------------------------------------------
# Outputs
# -----------------------------------------------------------------------------

output "neptune_analytics_graph_id" {
  description = "Neptune Analytics Graph ID"
  value       = var.enable_neptune_analytics ? aws_cloudformation_stack.neptune_analytics_graph[0].outputs["GraphId"] : null
}

output "neptune_analytics_graph_arn" {
  description = "Neptune Analytics Graph ARN"
  value       = var.enable_neptune_analytics ? aws_cloudformation_stack.neptune_analytics_graph[0].outputs["GraphArn"] : null
}

output "neptune_analytics_graph_endpoint" {
  description = "Neptune Analytics Graph endpoint"
  value       = var.enable_neptune_analytics ? aws_cloudformation_stack.neptune_analytics_graph[0].outputs["GraphEndpoint"] : null
}

output "neptune_analytics_security_group_id" {
  description = "Security group ID for Neptune Analytics Graph"
  value       = var.enable_neptune_analytics ? aws_security_group.neptune_analytics[0].id : null
}
