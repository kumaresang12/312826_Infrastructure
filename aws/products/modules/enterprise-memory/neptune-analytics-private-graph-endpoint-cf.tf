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

resource "aws_cloudformation_stack" "neptune_private_graph_endpoint" {
  name = "${var.environment_name}-riai-enterprise-memory-neptune-pge"

  template_body = jsonencode({
    AWSTemplateFormatVersion = "2010-09-09"
    Description              = "Neptune Analytics Private Graph Endpoint for Enterprise Memory"

    Resources = {
      PrivateGraphEndpoint = {
        Type = "AWS::NeptuneGraph::PrivateGraphEndpoint"
        Properties = {
          GraphIdentifier  = aws_neptunegraph_graph.enterprise_memory.id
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
