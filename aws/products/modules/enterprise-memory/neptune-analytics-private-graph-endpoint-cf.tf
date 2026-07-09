# =============================================================================
# Neptune Analytics Private Graph Endpoint (CloudFormation)
# =============================================================================
# Creates a graph-specific private endpoint using CloudFormation.
# This is required because the AWS Terraform Provider (as of 6.26.0) does not
# yet support aws_neptunegraph_private_graph_endpoint resource.
#
# This endpoint will appear in the AWS Console under:
# Neptune Analytics > Graphs > [Graph Name] > Connectivity & security > Graph private endpoints
# =============================================================================

# Data source to get current AWS region
data "aws_region" "current" {}

# Security group for Neptune Analytics Private Graph Endpoint
resource "aws_security_group" "neptune_vpc_endpoint" {
  name        = "${var.environment_name}-riai-neptune-vpce-sg"
  description = "Security group for Neptune Analytics Private Graph Endpoint"
  vpc_id      = var.vpc_id

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-vpce-sg"
  })
}

# Inbound rule: Allow HTTPS (443) from EKS cluster security group
resource "aws_vpc_security_group_ingress_rule" "neptune_vpce_https_from_eks" {
  security_group_id            = aws_security_group.neptune_vpc_endpoint.id
  description                  = "Allow HTTPS from EKS cluster to Neptune VPC Endpoint"
  from_port                    = 443
  to_port                      = 443
  ip_protocol                  = "tcp"
  referenced_security_group_id = var.eks_cluster_security_group_id

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-vpce-from-eks"
  })
}

# Inbound rule: Allow Neptune Analytics port (8182) from EKS cluster
resource "aws_vpc_security_group_ingress_rule" "neptune_vpce_graph_from_eks" {
  security_group_id            = aws_security_group.neptune_vpc_endpoint.id
  description                  = "Allow Neptune Analytics Graph access from EKS cluster"
  from_port                    = 8182
  to_port                      = 8182
  ip_protocol                  = "tcp"
  referenced_security_group_id = var.eks_cluster_security_group_id

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-graph-from-eks"
  })
}

# Wait for Neptune Graph to be fully available using null_resource
resource "null_resource" "wait_for_neptune_graph" {
  # Trigger on graph creation/changes
  triggers = {
    graph_id = aws_neptunegraph_graph.enterprise_memory.id
  }

  provisioner "local-exec" {
    command = <<-EOT
      echo "Waiting for Neptune Graph ${aws_neptunegraph_graph.enterprise_memory.id} to be available..."
      for i in {1..30}; do
        STATUS=$(aws neptune-graph get-graph --graph-identifier ${aws_neptunegraph_graph.enterprise_memory.id} --region ${var.aws_region} --query 'status' --output text 2>/dev/null || echo "NOT_FOUND")
        echo "Attempt $i: Graph status is $STATUS"
        if [ "$STATUS" = "AVAILABLE" ]; then
          echo "Graph is now AVAILABLE"
          exit 0
        fi
        if [ "$STATUS" = "NOT_FOUND" ] || [ "$STATUS" = "FAILED" ] || [ "$STATUS" = "DELETING" ]; then
          echo "Graph is in invalid state: $STATUS"
          exit 1
        fi
        echo "Waiting 20 seconds before next check..."
        sleep 20
      done
      echo "Timeout waiting for graph to become available"
      exit 1
    EOT
    
    interpreter = ["bash", "-c"]
  }

  depends_on = [aws_neptunegraph_graph.enterprise_memory]
}

resource "aws_cloudformation_stack" "neptune_private_graph_endpoint" {
  name = "${var.environment_name}-riai-enterprise-memory-neptune-pge"

  # Wait for Neptune Graph to be fully available before creating Private Graph Endpoint
  depends_on = [
    aws_neptunegraph_graph.enterprise_memory,
    null_resource.wait_for_neptune_graph
  ]

  template_body = jsonencode({
    AWSTemplateFormatVersion = "2010-09-09"
    Description              = "Neptune Analytics Private Graph Endpoint for Enterprise Memory"

    Resources = {
      PrivateGraphEndpoint = {
        Type = "AWS::NeptuneGraph::PrivateGraphEndpoint"
        Properties = {
          # Use ARN instead of ID - CloudFormation may require the full ARN
          GraphIdentifier  = aws_neptunegraph_graph.enterprise_memory.arn
          VpcId            = var.vpc_id
          SubnetIds        = slice(var.private_subnet_ids, 0, min(2, length(var.private_subnet_ids)))
          SecurityGroupIds = [aws_security_group.neptune_vpc_endpoint.id]
        }
      }
    }

    Outputs = {
      PrivateGraphEndpointId = {
        Description = "Private Graph Endpoint ID"
        Value       = { Ref = "PrivateGraphEndpoint" }
      }
      VpcEndpointId = {
        Description = "VPC Endpoint ID"
        Value       = { "Fn::GetAtt" = ["PrivateGraphEndpoint", "VpcEndpointId"] }
      }
    }
  })

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-enterprise-memory-neptune-pge"
  })
}

# -----------------------------------------------------------------------------
# Outputs
# -----------------------------------------------------------------------------

output "neptune_private_graph_endpoint_id" {
  description = "Private Graph Endpoint ID"
  value       = aws_cloudformation_stack.neptune_private_graph_endpoint.outputs["PrivateGraphEndpointId"]
}

output "neptune_private_graph_vpc_endpoint_id" {
  description = "VPC Endpoint ID created by Private Graph Endpoint"
  value       = aws_cloudformation_stack.neptune_private_graph_endpoint.outputs["VpcEndpointId"]
}
