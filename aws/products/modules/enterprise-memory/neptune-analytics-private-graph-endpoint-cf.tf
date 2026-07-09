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

resource "null_resource" "neptune_private_graph_endpoint" {
  depends_on = [aws_neptunegraph_graph.enterprise_memory]

  triggers = {
    graph_id         = aws_neptunegraph_graph.enterprise_memory.id
    vpc_id           = var.vpc_id
    security_group   = aws_security_group.neptune_vpc_endpoint.id
    subnet_ids       = join(",", slice(var.private_subnet_ids, 0, min(2, length(var.private_subnet_ids))))
    aws_region       = var.aws_region
  }

  provisioner "local-exec" {
    command = <<-EOF
      set -e
      GRAPH_ID="${self.triggers.graph_id}"
      VPC_ID="${self.triggers.vpc_id}"
      SG_ID="${self.triggers.security_group}"
      REGION="${self.triggers.aws_region}"

      echo "=== Neptune Private Graph Endpoint ==="
      echo "Graph ID:  $GRAPH_ID"
      echo "VPC ID:    $VPC_ID"
      echo "Region:    $REGION"

      # Check if endpoint already exists
      EXISTING=$(aws neptune-graph get-private-graph-endpoint \
        --graph-identifier "$GRAPH_ID" \
        --vpc-id "$VPC_ID" \
        --region "$REGION" \
        --query 'status' \
        --output text 2>&1 || echo "NOT_FOUND")

      echo "Current endpoint status: $EXISTING"

      if [[ "$EXISTING" == "AVAILABLE" ]]; then
        echo "Endpoint already AVAILABLE - nothing to do."
        exit 0
      fi

      # Create the endpoint
      echo "Creating private graph endpoint..."
      # Convert comma-separated subnet IDs to space-separated for AWS CLI
      SUBNET_IDS_SPACED=$(echo "${self.triggers.subnet_ids}" | tr ',' ' ')
      echo "Subnet IDs: $SUBNET_IDS_SPACED"
      aws neptune-graph create-private-graph-endpoint \
        --graph-identifier "$GRAPH_ID" \
        --vpc-id "$VPC_ID" \
        --subnet-ids $SUBNET_IDS_SPACED \
        --vpc-security-group-ids "$SG_ID" \
        --region "$REGION"

      # Poll until AVAILABLE or FAILED
      echo "Waiting for endpoint to become AVAILABLE..."
      for i in $(seq 1 30); do
        sleep 30
        STATUS=$(aws neptune-graph get-private-graph-endpoint \
          --graph-identifier "$GRAPH_ID" \
          --vpc-id "$VPC_ID" \
          --region "$REGION" \
          --query 'status' \
          --output text 2>&1 || echo "NOT_FOUND")
        echo "  [$i/30] Status: $STATUS"
        if [[ "$STATUS" == "AVAILABLE" ]]; then
          echo "Endpoint is AVAILABLE!"
          exit 0
        elif [[ "$STATUS" == "FAILED" || "$STATUS" == "NOT_FOUND" ]]; then
          echo "ERROR: Endpoint creation failed with status: $STATUS"
          exit 1
        fi
      done
      echo "ERROR: Timeout waiting for endpoint after 15 minutes"
      exit 1
    EOF
    interpreter = ["bash", "-c"]
  }

  provisioner "local-exec" {
    when       = destroy
    on_failure = continue
    command    = <<-EOF
      aws neptune-graph delete-private-graph-endpoint \
        --graph-identifier "${self.triggers.graph_id}" \
        --vpc-id "${self.triggers.vpc_id}" \
        --region "${self.triggers.aws_region}" || true
    EOF
    interpreter = ["bash", "-c"]
  }
}

# -----------------------------------------------------------------------------
# Outputs
# -----------------------------------------------------------------------------

output "neptune_private_graph_endpoint_vpc_id" {
  description = "VPC ID for which the Private Graph Endpoint was created"
  value       = var.vpc_id
  depends_on  = [null_resource.neptune_private_graph_endpoint]
}
