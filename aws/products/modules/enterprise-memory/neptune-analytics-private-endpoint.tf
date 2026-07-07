# =============================================================================
# Neptune Analytics Private Graph Endpoint (CloudFormation)
# =============================================================================
# Creates a private VPC endpoint for Neptune Analytics Graph.
# NOTE: Terraform AWS Provider does not support Private Graph Endpoints yet,
# so we use CloudFormation via aws_cloudformation_stack resource.
#
# Requirements:
# - Neptune Graph must already exist (dependency on aws_neptunegraph_graph)
# - Requires 2 private subnets in the VPC
# - Security group controls access from EKS cluster
# =============================================================================

resource "aws_cloudformation_stack" "neptune_private_endpoint" {
  name = "${var.environment_name}-riai-neptune-private-endpoint"

  # Use lifecycle to ensure graph is fully available before creating endpoint
  lifecycle {
    create_before_destroy = false
  }

  template_body = jsonencode({
    AWSTemplateFormatVersion = "2010-09-09"
    Description = "Neptune Analytics Private Graph Endpoint for ${var.environment_name}"

    Resources = {
      NeptunePrivateGraphEndpoint = {
        Type = "AWS::NeptuneGraph::PrivateGraphEndpoint"
        Properties = {
          GraphIdentifier = aws_neptunegraph_graph.enterprise_memory.arn
          VpcId = var.vpc_id
          SubnetIds = slice(var.private_subnet_ids, 0, min(2, length(var.private_subnet_ids)))
          SecurityGroupIds = [aws_security_group.neptune_analytics.id]
        }
      }
    }

    Outputs = {
      PrivateEndpointId = {
        Description = "Neptune Analytics Private Endpoint ID"
        Value = { Ref = "NeptunePrivateGraphEndpoint" }
      }
      VpcId = {
        Description = "VPC ID where the private endpoint is deployed"
        Value = { "Fn::GetAtt" = ["NeptunePrivateGraphEndpoint", "VpcId"] }
      }
      VpcEndpointId = {
        Description = "VPC Endpoint ID"
        Value = { "Fn::GetAtt" = ["NeptunePrivateGraphEndpoint", "VpcEndpointId"] }
      }
    }
  })

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-private-endpoint-stack"
  })

  # Ensure graph exists before creating private endpoint
  depends_on = [aws_neptunegraph_graph.enterprise_memory]
}

# -----------------------------------------------------------------------------
# Outputs
# -----------------------------------------------------------------------------

output "neptune_analytics_private_endpoint_id" {
  description = "Neptune Analytics Private Endpoint ID"
  value       = aws_cloudformation_stack.neptune_private_endpoint.outputs["PrivateEndpointId"]
}

output "neptune_analytics_vpc_endpoint_id" {
  description = "VPC Endpoint ID for Neptune Analytics"
  value       = aws_cloudformation_stack.neptune_private_endpoint.outputs["VpcEndpointId"]
}
