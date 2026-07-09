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

# Data source to get VPC details (CIDR block for SG rules)
data "aws_vpc" "neptune_endpoint_vpc" {
  id = var.vpc_id
}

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

# Inbound rule: Allow Neptune Analytics port (8182) from VPC CIDR (Neptune internal communication)
resource "aws_vpc_security_group_ingress_rule" "neptune_vpce_graph_from_vpc" {
  security_group_id = aws_security_group.neptune_vpc_endpoint.id
  description       = "Allow Neptune internal communication on port 8182 from VPC"
  from_port         = 8182
  to_port           = 8182
  ip_protocol       = "tcp"
  cidr_ipv4         = data.aws_vpc.neptune_endpoint_vpc.cidr_block

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-graph-from-vpc"
  })
}

# Outbound rule: Allow HTTPS (443) - required for AWS service communication
resource "aws_vpc_security_group_egress_rule" "neptune_vpce_https_outbound" {
  security_group_id = aws_security_group.neptune_vpc_endpoint.id
  description       = "Allow HTTPS outbound for AWS service communication"
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
  cidr_ipv4         = "0.0.0.0/0"

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-vpce-https-out"
  })
}

# Outbound rule: Allow Neptune Analytics port (8182) to VPC CIDR
resource "aws_vpc_security_group_egress_rule" "neptune_vpce_graph_outbound" {
  security_group_id = aws_security_group.neptune_vpc_endpoint.id
  description       = "Allow Neptune Analytics Graph port outbound to VPC"
  from_port         = 8182
  to_port           = 8182
  ip_protocol       = "tcp"
  cidr_ipv4         = data.aws_vpc.neptune_endpoint_vpc.cidr_block

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-vpce-graph-out"
  })
}

# Outbound rule: Allow HTTP (80) - required for metadata/health checks
resource "aws_vpc_security_group_egress_rule" "neptune_vpce_http_outbound" {
  security_group_id = aws_security_group.neptune_vpc_endpoint.id
  description       = "Allow HTTP outbound"
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
  cidr_ipv4         = "0.0.0.0/0"

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-vpce-http-out"
  })
}

resource "null_resource" "neptune_private_graph_endpoint" {
  depends_on = [
    aws_neptunegraph_graph.enterprise_memory,
    aws_vpc_security_group_egress_rule.neptune_vpce_https_outbound,
    aws_vpc_security_group_egress_rule.neptune_vpce_graph_outbound,
    aws_vpc_security_group_egress_rule.neptune_vpce_http_outbound,
    aws_vpc_security_group_ingress_rule.neptune_vpce_https_from_eks,
    aws_vpc_security_group_ingress_rule.neptune_vpce_graph_from_eks,
    aws_vpc_security_group_ingress_rule.neptune_vpce_graph_from_vpc,
  ]

  triggers = {
    graph_id         = aws_neptunegraph_graph.enterprise_memory.id
    vpc_id           = var.vpc_id
    security_group   = aws_security_group.neptune_vpc_endpoint.id
    subnet_ids       = join(",", slice(var.private_subnet_ids, 0, min(2, length(var.private_subnet_ids))))
    aws_region       = var.aws_region
    environment_name = var.environment_name
  }

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    environment = {
      GRAPH_ID   = self.triggers.graph_id
      VPC_ID     = self.triggers.vpc_id
      SG_ID      = self.triggers.security_group
      REGION     = self.triggers.aws_region
      SUBNET_IDS = self.triggers.subnet_ids
      ENV_NAME   = self.triggers.environment_name
    }
    command = <<-EOF
      SUBNET_IDS_SPACED=$(echo "$SUBNET_IDS" | tr ',' ' ')

      echo "=== Neptune Private Graph Endpoint ==="
      echo "Graph ID:    $GRAPH_ID"
      echo "VPC ID:      $VPC_ID"
      echo "Region:      $REGION"
      echo "Subnet IDs:  $SUBNET_IDS_SPACED"

      # List ALL existing endpoints for this graph
      echo "--- Listing all existing endpoints ---"
      aws neptune-graph list-private-graph-endpoints \
        --graph-identifier "$GRAPH_ID" \
        --region "$REGION" \
        --output json
      echo "--- End list ---"

      # Check if endpoint already AVAILABLE
      EXISTING_STATUS=$(aws neptune-graph list-private-graph-endpoints \
        --graph-identifier "$GRAPH_ID" \
        --region "$REGION" \
        --query "privateGraphEndpoints[?vpcId=='$VPC_ID'].status" \
        --output text 2>/dev/null || echo "")
      echo "Existing status for this VPC: '$EXISTING_STATUS'"

      if [[ "$EXISTING_STATUS" == "AVAILABLE" ]]; then
        echo "Endpoint already AVAILABLE - nothing to do."
        exit 0
      fi

      # Wait for any in-progress endpoint to finish (max 5 min)
      if [[ -n "$EXISTING_STATUS" && "$EXISTING_STATUS" != "None" && "$EXISTING_STATUS" != "" ]]; then
        echo "Endpoint exists in state '$EXISTING_STATUS', waiting for it to clear..."
        for i in $(seq 1 10); do
          sleep 30
          EXISTING_STATUS=$(aws neptune-graph list-private-graph-endpoints \
            --graph-identifier "$GRAPH_ID" \
            --region "$REGION" \
            --query "privateGraphEndpoints[?vpcId=='$VPC_ID'].status" \
            --output text 2>/dev/null || echo "")
          echo "  [$i/10] Status: '$EXISTING_STATUS'"
          if [[ -z "$EXISTING_STATUS" || "$EXISTING_STATUS" == "None" ]]; then
            echo "Previous endpoint gone, proceeding."
            break
          fi
          if [[ "$EXISTING_STATUS" == "AVAILABLE" ]]; then
            echo "Endpoint became AVAILABLE!"
            exit 0
          fi
        done
      fi

      # Find default SG of the VPC (required alongside custom SG)
      DEFAULT_SG=$(aws ec2 describe-security-groups \
        --filters "Name=vpc-id,Values=$VPC_ID" "Name=group-name,Values=default" \
        --region "$REGION" \
        --query "SecurityGroups[0].GroupId" \
        --output text 2>/dev/null || echo "")
      echo "Default SG: '$DEFAULT_SG'"

      SG_IDS="$SG_ID"
      if [[ -n "$DEFAULT_SG" && "$DEFAULT_SG" != "None" && "$DEFAULT_SG" != "None" ]]; then
        SG_IDS="$SG_ID $DEFAULT_SG"
      fi
      echo "Using SGs: $SG_IDS"

      echo "Creating private graph endpoint..."
      aws neptune-graph create-private-graph-endpoint \
        --graph-identifier "$GRAPH_ID" \
        --vpc-id "$VPC_ID" \
        --subnet-ids $SUBNET_IDS_SPACED \
        --vpc-security-group-ids $SG_IDS \
        --region "$REGION"
      CREATE_EXIT=$?
      echo "Create exit code: $CREATE_EXIT"

      if [ $CREATE_EXIT -ne 0 ]; then
        echo "ERROR: create-private-graph-endpoint failed!"
        exit 1
      fi

      LAST_VPCE_ID=""
      TAGGED_VPCE_ID=""

      # Poll for AVAILABLE status
      echo "Waiting for endpoint to become AVAILABLE..."
      for i in $(seq 1 10); do
        sleep 30
        LIST_OUTPUT=$(aws neptune-graph list-private-graph-endpoints \
          --graph-identifier "$GRAPH_ID" \
          --region "$REGION" \
          --output json 2>&1)
        echo "  [$i/10] $LIST_OUTPUT"

        CURRENT_VPCE_ID=$(echo "$LIST_OUTPUT" | grep -o 'vpce-[0-9a-f]\{17\}' | head -n 1 || true)
        if [[ -n "$CURRENT_VPCE_ID" ]]; then
          LAST_VPCE_ID="$CURRENT_VPCE_ID"

          if [[ "$TAGGED_VPCE_ID" != "$CURRENT_VPCE_ID" ]]; then
            echo "Tagging VPC endpoint $CURRENT_VPCE_ID (best effort)..."
            aws ec2 create-tags \
              --resources "$CURRENT_VPCE_ID" \
              --tags \
                Key=Name,Value="$ENV_NAME-riai-neptune-private-graph-endpoint" \
                Key=Environment,Value="$ENV_NAME" \
                Key=ManagedBy,Value="IAC" \
                Key=Service,Value="NeptuneGraph" \
              --region "$REGION" \
              --output json 2>&1 || true
            TAGGED_VPCE_ID="$CURRENT_VPCE_ID"
          fi
        fi

        if echo "$LIST_OUTPUT" | grep -q '"AVAILABLE"'; then
          echo "Endpoint is AVAILABLE!"
          exit 0
        fi
        if echo "$LIST_OUTPUT" | grep -q '"FAILED"'; then
          echo "ERROR: Endpoint entered FAILED state"
          exit 1
        fi

        if [[ -n "$LAST_VPCE_ID" ]] && echo "$LIST_OUTPUT" | grep -q '"privateGraphEndpoints": \[\]'; then
          echo "ERROR: Endpoint disappeared after creation. Last VPCE ID: $LAST_VPCE_ID"
          echo "--- EC2 VPC endpoint diagnostics ---"
          aws ec2 describe-vpc-endpoints \
            --vpc-endpoint-ids "$LAST_VPCE_ID" \
            --region "$REGION" \
            --output json 2>&1 || true
          echo "--- CloudTrail lookup (best effort) ---"
          aws cloudtrail lookup-events \
            --lookup-attributes AttributeKey=ResourceName,AttributeValue="$LAST_VPCE_ID" \
            --max-results 20 \
            --region "$REGION" \
            --output json 2>&1 || true
          exit 1
        fi
      done
      echo "ERROR: Timeout after 5 minutes"
      exit 1
    EOF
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
